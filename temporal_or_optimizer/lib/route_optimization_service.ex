defmodule BookingOrchestrator.RouteOptimizationService do
  @moduledoc """
  Route optimization using OR-Tools for multi-stop crew schedules
  Handles 3-4 jobs per crew per day with travel time minimization
  """
  require Logger
  @python_script_path Path.join([Application.app_dir(:temporal_or_optimizer), "priv", "python", "route_optimizer.py"])

  def find_optimal_insertion(new_customer_address, job_duration_minutes, crew_schedules, preferred_datetime) do
    service_date = DateTime.to_date(preferred_datetime)
    preferred_hour = preferred_datetime.hour

    # Find best crew and time slot using OR-Tools optimization
    optimization_input = %{
      new_customer: %{
        address: new_customer_address,
        duration_minutes: job_duration_minutes,
        preferred_hour: preferred_hour,
        time_flexibility_hours: 2  # Allow +/- 2 hours from preferred
      },
      crew_schedules: format_schedules_for_optimization(crew_schedules, service_date),
      optimization_goals: %{
        minimize_travel_time: 0.6,      # 60% weight
        respect_customer_preference: 0.3, # 30% weight
        balance_crew_workload: 0.1       # 10% weight
      }
    }

    case run_python_optimization(optimization_input) do
      {:ok, result} ->
        {:ok, parse_optimization_result(result, crew_schedules)}
      {:error, reason} ->
        Logger.warn("Route optimization failed: #{reason}, falling back to simple insertion")
        fallback_to_simple_insertion(crew_schedules, new_customer_address, job_duration_minutes, preferred_datetime)
    end
  end

  def confirm_route_insertion(crew_id, service_date, time_slot, hcp_job_id) do
    # Update the crew's daily route cache with confirmed booking
    route_key = "daily_route_#{crew_id}_#{Date.to_string(service_date)}"
    GenServer.call(__MODULE__, {:confirm_insertion, route_key, time_slot, hcp_job_id})
  end

  def get_daily_route_summary(crew_id, service_date) do
    # Get optimized route summary for crew dashboard
    route_key = "daily_route_#{crew_id}_#{Date.to_string(service_date)}"
    GenServer.call(__MODULE__, {:get_route_summary, route_key})
  end

  defp format_schedules_for_optimization(crew_schedules, service_date) do
    Enum.map(crew_schedules, fn {crew_id, schedule} ->
      %{
        crew_id: crew_id,
        service_date: Date.to_string(service_date),
        home_base: schedule.home_base_address,
        current_jobs: Enum.map(schedule.jobs, fn job ->
          %{
            job_id: job.id,
            customer_address: job.customer_address,
            start_time: DateTime.to_iso8601(job.start_time),
            duration_minutes: job.duration_minutes,
            route_position: job.route_position || 999  # Unoptimized jobs at end
          }
        end),
        constraints: %{
          start_time: "08:00",
          end_time: "17:00",
          max_jobs: 4,
          max_travel_time_minutes: 180,  # 3 hours max travel per day
          lunch_break_duration: 30
        }
      }
    end)
  end

  defp run_python_optimization(optimization_input) do
    # Call Python OR-Tools script
    json_input = Jason.encode!(optimization_input)
    temp_file = "/tmp/route_optimization_#{:rand.uniform(10000)}.json"
    try do
      File.write!(temp_file, json_input)
      case System.cmd("python3", [@python_script_path, temp_file], stderr_to_stdout: true) do
        {output, 0} ->
          result = Jason.decode!(output)
          {:ok, result}
        {error_output, _exit_code} ->
          Logger.error("Python optimization failed: #{error_output}")
          {:error, error_output}
      end
    after
      File.rm(temp_file)
    end
  end

  defp parse_optimization_result(result, crew_schedules) do
    best_solution = result["best_solution"]
    crew = Enum.find(crew_schedules, fn {crew_id, _} ->
      crew_id == best_solution["crew_id"]
    end) |> elem(1)
    %{
      best_crew: crew,
      optimal_time_slot: %{
        start_time: DateTime.from_iso8601!(best_solution["optimal_start_time"]),
        route_position: best_solution["route_position"],
        daily_route_id: best_solution["daily_route_id"]
      },
      route_impact: %{
        travel_time_saved_minutes: best_solution["travel_time_saved"],
        total_route_duration_minutes: best_solution["total_route_time"],
        total_jobs_in_route: best_solution["total_jobs"],
        efficiency_score: best_solution["efficiency_score"]
      }
    }
  end

  defp fallback_to_simple_insertion(crew_schedules, customer_address, duration, preferred_datetime) do
    # Simple fallback when OR-Tools fails - find crew with least jobs
    {crew_id, crew_schedule} = Enum.min_by(crew_schedules, fn {_, schedule} ->
      length(schedule.jobs)
    end)
    # Find next available slot after preferred time
    next_slot = find_next_available_slot(crew_schedule.jobs, preferred_datetime, duration)
    %{
      best_crew: crew_schedule,
      optimal_time_slot: %{
        start_time: next_slot,
        route_position: length(crew_schedule.jobs) + 1,
        daily_route_id: "fallback_#{crew_id}_#{Date.to_string(DateTime.to_date(preferred_datetime))}"
      },
      route_impact: %{
        travel_time_saved_minutes: 0,
        total_route_duration_minutes: nil,
        total_jobs_in_route: length(crew_schedule.jobs) + 1,
        efficiency_score: 0.5
      }
    }
  end

  defp find_next_available_slot(existing_jobs, preferred_datetime, duration_minutes) do
    # Simple slot finding logic
    sorted_jobs = Enum.sort_by(existing_jobs, & &1.start_time)
    # Try to insert after each existing job
    Enum.reduce_while(sorted_jobs, preferred_datetime, fn job, acc_time ->
      job_end = DateTime.add(job.start_time, job.duration_minutes * 60 + 30 * 60, :second)  # +30 min travel buffer
      if DateTime.compare(job_end, acc_time) == :gt do
        {:cont, job_end}
      else
        {:halt, acc_time}
      end
    end)
  end
end
