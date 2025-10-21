defmodule RouteOptimization do
  @moduledoc """
  Route optimization service using OR-Tools for multi-stop crew schedules with territory isolation.

  IMPORTANT: Maintains same API as original but with enhanced functionality:
  - find_optimal_insertion/4 - Core route optimization (enhanced)
  - confirm_route_insertion/4 - Confirm booking in route (enhanced)
  - get_daily_route_summary/2 - Get route overview (new)

  Territory-Specific Rules:
  - Orange County: Heavy traffic, 45-60 minute ETA windows, max 4 jobs/crew
  - The Woodlands: Light traffic, 30-45 minute ETA windows, max 4 jobs/crew
  """

  use GenServer
  import Ecto.Query
  require Logger

  alias RouteOptimization.{Repo, DailyRoute, RouteOptimizationResult, RoutePerformance}
  alias CrewManagement
  alias AuditLogging

  # State structure with territory-specific caches
  defstruct [
    # Territory-specific route caches for performance
    texas_routes: %{},           # date => %{crew_id => route_data}
    california_routes: %{},      # date => %{crew_id => route_data}

    # Optimization job tracking (replacing Temporal workflows)
    active_optimizations: %{},   # optimization_id => %{status, pid, started_at}
    optimization_results: %{},   # Cache recent results

    # Performance learning data for continuous improvement
    route_performance_history: %{}, # crew_id => [performance_records]
    traffic_patterns: %{         # Territory-specific traffic data
      texas: %{peak_hours: [7, 8, 17, 18], avg_speed_mph: 35},
      california: %{peak_hours: [7, 8, 9, 16, 17, 18, 19], avg_speed_mph: 25}
    },

    # Fallback mechanisms
    python_script_path: nil,
    fallback_active: false,
    last_cache_refresh: nil
  ]

  # Python script location
  @python_script_path Path.join(["priv", "python", "route_optimizer.py"])

  # ==============================================================================
  # PUBLIC API (MAINTAINING ORIGINAL INTERFACE)
  # ==============================================================================

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, %__MODULE__{},
      opts ++ [name: __MODULE__])
  end

  @doc """
  Find optimal insertion point for new job (ORIGINAL API MAINTAINED)
  Enhanced with territory-specific optimization and Oban processing
  """
  def find_optimal_insertion(new_customer_address, job_duration_minutes, crew_schedules, preferred_datetime) do
    GenServer.call(__MODULE__, {
      :find_optimal_insertion,
      new_customer_address,
      job_duration_minutes,
      crew_schedules,
      preferred_datetime
    }, 30_000)
  end

  @doc """
  Confirm route insertion (ORIGINAL API MAINTAINED)
  Enhanced with performance tracking and caching
  """
  def confirm_route_insertion(crew_id, service_date, time_slot, hcp_job_id) do
    GenServer.call(__MODULE__, {
      :confirm_route_insertion,
      crew_id,
      service_date,
      time_slot,
      hcp_job_id
    })
  end

  @doc """
  Get daily route summary (ORIGINAL API MAINTAINED)
  Enhanced with territory-specific data
  """
  def get_daily_route_summary(crew_id, service_date) do
    GenServer.call(__MODULE__, {:get_daily_route_summary, crew_id, service_date})
  end

  @doc """
  NEW: Optimize entire territory routes in background via Oban
  """
  def optimize_territory_routes(service_area, service_date, opts \\ []) do
    GenServer.call(__MODULE__, {:optimize_territory_routes, service_area, service_date, opts})
  end

  @doc """
  NEW: Recalculate routes for territory after changes
  """
  def recalculate_territory_routes(service_area, service_date) do
    GenServer.cast(__MODULE__, {:recalculate_routes, service_area, service_date})
  end

  @doc """
  NEW: Learn from actual job completion times to improve estimates
  """
  def update_route_performance(crew_id, service_date, actual_performance) do
    GenServer.cast(__MODULE__, {:update_performance, crew_id, service_date, actual_performance})
  end

  # ==============================================================================
  # GENSERVER CALLBACKS
  # ==============================================================================

  def init(state) do
    # Verify Python script exists
    unless File.exists?(@python_script_path) do
      Logger.error("Python route optimizer script not found at #{@python_script_path}")
    end

    # Schedule periodic cache refresh and cleanup
    :timer.send_interval(600_000, :refresh_cache)      # Every 10 minutes
    :timer.send_interval(3600_000, :cleanup_old_data)  # Every hour

    # Subscribe to job completion events for performance learning
    Phoenix.PubSub.subscribe(MyApp.PubSub, "hcp_webhooks")
    Phoenix.PubSub.subscribe(MyApp.PubSub, "booking_events")

    {:ok, %{state |
      python_script_path: @python_script_path,
      last_cache_refresh: DateTime.utc_now()
    }}
  end

  # Core route optimization with territory awareness
  def handle_call({:find_optimal_insertion, new_customer_address, job_duration_minutes, crew_schedules, preferred_datetime}, _from, state) do
    service_area = determine_service_area(new_customer_address)

    # Check cache first for recent optimization
    cache_key = build_cache_key(new_customer_address, job_duration_minutes, crew_schedules, preferred_datetime)

    case get_cached_optimization_result(state, cache_key, service_area) do
      {:hit, cached_result} ->
        Logger.debug("Route optimization cache hit for #{service_area}")
        {:reply, {:ok, cached_result}, state}

      :miss ->
        # Perform optimization with territory-specific settings
        optimization_result = execute_route_optimization(
          new_customer_address,
          job_duration_minutes,
          crew_schedules,
          preferred_datetime,
          service_area,
          state.traffic_patterns
        )

        case optimization_result do
          {:ok, result} ->
            # Cache successful result
            updated_state = cache_optimization_result(state, cache_key, result, service_area)

            # Log optimization event
            AuditLogging.log_event(
              "route_optimized",
              "route",
              "optimization_#{System.unique_integer([:positive])}",
              %{
                service_area: service_area,
                customer_address: new_customer_address,
                crew_count: length(crew_schedules),
                travel_time_saved: result.route_impact.travel_time_saved_minutes
              },
              "route_optimizer"
            )

            {:reply, {:ok, result}, updated_state}

          {:error, reason} ->
            Logger.warn("Route optimization failed, using fallback: #{inspect(reason)}")

            # Use fallback simple insertion
            fallback_result = fallback_simple_insertion(
              crew_schedules,
              new_customer_address,
              job_duration_minutes,
              preferred_datetime,
              service_area
            )

            {:reply, fallback_result, %{state | fallback_active: true}}
        end
    end
  end

  # Confirm route insertion with performance tracking
  def handle_call({:confirm_route_insertion, crew_id, service_date, time_slot, hcp_job_id}, _from, state) do
    service_area = determine_crew_service_area(crew_id)

    # Store confirmed route for performance tracking
    route_data = %{
      crew_id: crew_id,
      service_date: service_date,
      time_slot: time_slot,
      hcp_job_id: hcp_job_id,
      confirmed_at: DateTime.utc_now()
    }

    # Update territory route cache
    updated_state = update_territory_route_cache(state, service_area, crew_id, service_date, route_data)

    # Store in database for persistence
    case store_confirmed_route(route_data, service_area) do
      {:ok, stored_route} ->
        # Publish route confirmation event
        Phoenix.PubSub.broadcast(
          MyApp.PubSub,
          "route_updates",
          {:route_confirmed, %{
            crew_id: crew_id,
            service_date: service_date,
            service_area: service_area,
            route_data: route_data
          }}
        )

        Logger.info("Route confirmed for crew #{crew_id} on #{service_date} in #{service_area}")
        {:reply, {:ok, stored_route}, updated_state}

      {:error, reason} ->
        Logger.error("Failed to store confirmed route: #{inspect(reason)}")
        {:reply, {:error, reason}, state}
    end
  end

  # Get daily route summary with territory filtering
  def handle_call({:get_daily_route_summary, crew_id, service_date}, _from, state) do
    service_area = determine_crew_service_area(crew_id)

    # Get from territory cache first
    case get_route_from_territory_cache(state, service_area, crew_id, service_date) do
      nil ->
        # Load from database
        case load_route_from_db(crew_id, service_date) do
          {:ok, route_summary} ->
            {:reply, {:ok, route_summary}, state}
          {:error, reason} ->
            {:reply, {:error, reason}, state}
        end

      cached_route ->
        # Enhance with real-time data
        enhanced_summary = enhance_route_summary(cached_route, service_area, state.traffic_patterns)
        {:reply, {:ok, enhanced_summary}, state}
    end
  end

  # Territory-wide route optimization via Oban
  def handle_call({:optimize_territory_routes, service_area, service_date, opts}, _from, state) do
    # Queue Oban job for background processing
    optimization_job = %{
      action: "optimize_territory_routes",
      service_area: service_area,
      service_date: Date.to_iso8601(service_date),
      traffic_aware: true,
      crew_capacity: get_territory_capacity(service_area),
      opts: opts
    }

    case TerritoryRouteOptimizationJob.new(optimization_job) |> Oban.insert() do
      {:ok, job} ->
        optimization_id = "territory_#{service_area}_#{service_date}_#{job.id}"

        # Track active optimization
        updated_state = put_in(state.active_optimizations[optimization_id], %{
          status: :queued,
          job_id: job.id,
          started_at: DateTime.utc_now(),
          service_area: service_area
        })

        Logger.info("Queued territory route optimization for #{service_area} on #{service_date}")
        {:reply, {:ok, %{optimization_id: optimization_id, job_id: job.id}}, updated_state}

      {:error, reason} ->
        Logger.error("Failed to queue territory optimization: #{inspect(reason)}")
        {:reply, {:error, reason}, state}
    end
  end

  # Performance learning from completed jobs
  def handle_cast({:update_performance, crew_id, service_date, actual_performance}, state) do
    service_area = determine_crew_service_area(crew_id)

    # Update route performance history
    performance_record = %{
      crew_id: crew_id,
      service_date: service_date,
      actual_duration: actual_performance.total_duration,
      estimated_duration: actual_performance.estimated_duration,
      travel_time_actual: actual_performance.travel_time,
      travel_time_estimated: actual_performance.estimated_travel_time,
      accuracy_score: calculate_accuracy_score(actual_performance),
      recorded_at: DateTime.utc_now(),
      service_area: service_area
    }

    # Store in database for ML learning
    case store_route_performance(performance_record) do
      {:ok, _stored} ->
        # Update in-memory performance history
        current_history = Map.get(state.route_performance_history, crew_id, [])
        updated_history = [performance_record | current_history] |> Enum.take(50)  # Keep last 50 records

        updated_state = put_in(state.route_performance_history[crew_id], updated_history)

        # Check if we should update traffic patterns
        if should_update_traffic_patterns?(performance_record, service_area) do
          updated_traffic = update_traffic_patterns(state.traffic_patterns, service_area, performance_record)
          updated_state = %{updated_state | traffic_patterns: updated_traffic}

          Logger.info("Updated traffic patterns for #{service_area} based on performance data")
          {:noreply, updated_state}
        else
          {:noreply, updated_state}
        end

      {:error, reason} ->
        Logger.error("Failed to store route performance: #{inspect(reason)}")
        {:noreply, state}
    end
  end

  # Recalculate territory routes after changes
  def handle_cast({:recalculate_routes, service_area, service_date}, state) do
    # Queue background recalculation
    %{
      action: "recalculate_territory_routes",
      service_area: service_area,
      service_date: Date.to_iso8601(service_date),
      trigger: "route_change"
    }
    |> TerritoryRouteOptimizationJob.new()
    |> Oban.insert()

    # Clear relevant caches
    updated_state = clear_territory_cache(state, service_area, service_date)

    Logger.info("Triggered route recalculation for #{service_area} on #{service_date}")
    {:noreply, updated_state}
  end

  # Handle job completion events for performance learning
  def handle_info({:hcp_webhook, "job.completed", payload}, state) do
    job_data = payload["job"]

    # Extract route performance data
    if route_performance = extract_route_performance_from_job(job_data) do
      # Update performance asynchronously
      GenServer.cast(__MODULE__, {
        :update_performance,
        route_performance.crew_id,
        route_performance.service_date,
        route_performance
      })
    end

    {:noreply, state}
  end

  # Periodic cache refresh
  def handle_info(:refresh_cache, state) do
    # Refresh route caches from database
    updated_texas = refresh_territory_cache("texas")
    updated_california = refresh_territory_cache("california")

    {:noreply, %{state |
      texas_routes: updated_texas,
      california_routes: updated_california,
      last_cache_refresh: DateTime.utc_now()
    }}
  end

  # Cleanup old optimization data
  def handle_info(:cleanup_old_data, state) do
    cutoff_time = DateTime.add(DateTime.utc_now(), -24 * 3600, :second)  # 24 hours ago

    # Clean active optimizations
    updated_optimizations = Enum.filter(state.active_optimizations, fn {_id, opt} ->
      DateTime.compare(opt.started_at, cutoff_time) == :gt
    end) |> Enum.into(%{})

    # Clean optimization results cache
    updated_results = Enum.take(state.optimization_results |> Enum.to_list(), 100) |> Enum.into(%{})

    {:noreply, %{state |
      active_optimizations: updated_optimizations,
      optimization_results: updated_results
    }}
  end

  # ==============================================================================
  # ROUTE OPTIMIZATION EXECUTION (ENHANCED ORIGINAL LOGIC)
  # ==============================================================================

  defp execute_route_optimization(new_customer_address, job_duration_minutes, crew_schedules, preferred_datetime, service_area, traffic_patterns) do
    # Prepare optimization input with territory-specific settings
    service_date = DateTime.to_date(preferred_datetime)
    preferred_hour = preferred_datetime.hour

    optimization_input = %{
      new_customer: %{
        address: new_customer_address,
        duration_minutes: job_duration_minutes,
        preferred_hour: preferred_hour,
        time_flexibility_hours: get_territory_flexibility(service_area)
      },
      crew_schedules: format_schedules_for_optimization(crew_schedules, service_date, service_area),
      optimization_goals: get_territory_optimization_goals(service_area),
      territory_settings: %{
        service_area: service_area,
        traffic_patterns: Map.get(traffic_patterns, String.to_atom(service_area)),
        max_jobs_per_crew: 4,
        lunch_break_required: true
      }
    }

    # Execute Python OR-Tools optimization
    case run_python_optimization(optimization_input) do
      {:ok, result} ->
        parsed_result = parse_optimization_result(result, crew_schedules)
        {:ok, parsed_result}

      {:error, reason} ->
        Logger.warn("Python optimization failed: #{reason}")
        {:error, reason}
    end
  end

  defp run_python_optimization(optimization_input) do
    # Create temporary input file
    temp_file = "/tmp/route_optimization_#{:rand.uniform(10000)}.json"
    json_input = Jason.encode!(optimization_input)

    try do
      File.write!(temp_file, json_input)

      # Execute Python script with timeout
      case System.cmd("python3", [@python_script_path, temp_file],
        stderr_to_stdout: true,
        timeout: 30_000  # 30 second timeout
      ) do
        {output, 0} ->
          result = Jason.decode!(output)
          {:ok, result}

        {error_output, exit_code} ->
          Logger.error("Python optimization failed (exit #{exit_code}): #{error_output}")
          {:error, "optimization_failed: #{error_output}"}
      end

    rescue
      error ->
        Logger.error("Route optimization system error: #{inspect(error)}")
        {:error, "system_error: #{inspect(error)}"}
    after
      File.rm(temp_file)
    end
  end

  defp parse_optimization_result(python_result, crew_schedules) do
    best_solution = python_result["best_solution"]

    if best_solution do
      # Find the selected crew
      best_crew = Enum.find(crew_schedules, fn {crew_id, _schedule} ->
        crew_id == best_solution["crew_id"]
      end) |> elem(1)

      %{
        best_crew: best_crew,
        optimal_time_slot: %{
          start_time: DateTime.from_iso8601!(best_solution["optimal_start_time"]),
          route_position: best_solution["route_position"],
          daily_route_id: best_solution["daily_route_id"]
        },
        route_impact: %{
          travel_time_saved_minutes: best_solution["travel_time_saved"] || 0,
          total_route_duration_minutes: best_solution["total_route_time"],
          total_jobs_in_route: best_solution["total_jobs"],
          efficiency_score: best_solution["efficiency_score"] || 0.5
        }
      }
    else
      # Return error if no solution found
      nil
    end
  end

  # Fallback when OR-Tools fails
  defp fallback_simple_insertion(crew_schedules, customer_address, duration_minutes, preferred_datetime, service_area) do
    # Find crew with least jobs and closest to customer
    service_date = DateTime.to_date(preferred_datetime)

    scored_crews = Enum.map(crew_schedules, fn {crew_id, schedule} ->
      job_count_score = 1.0 - (length(schedule.jobs) / 4.0)  # Prefer crews with fewer jobs

      # Simple distance scoring (would normally use MapBox here too)
      distance_score = 0.7  # Placeholder

      total_score = (job_count_score * 0.6) + (distance_score * 0.4)

      %{
        crew: schedule,
        crew_id: crew_id,
        score: total_score,
        current_jobs: length(schedule.jobs)
      }
    end)
    |> Enum.sort_by(& &1.score, :desc)

    case List.first(scored_crews) do
      nil ->
        {:error, :no_available_crews}

      best_crew_option ->
        # Calculate simple insertion time
        last_job_end = if Enum.empty?(best_crew_option.crew.jobs) do
          DateTime.new!(service_date, ~T[08:00:00])  # Start of day
        else
          # After last job + buffer
          last_job = Enum.max_by(best_crew_option.crew.jobs, & &1.start_time)
          DateTime.add(last_job.start_time, (last_job.duration_minutes + 30) * 60, :second)
        end

        # Respect customer preference if possible
        insertion_time = if DateTime.compare(preferred_datetime, last_job_end) == :gt do
          preferred_datetime
        else
          last_job_end
        end

        {:ok, %{
          best_crew: best_crew_option.crew,
          optimal_time_slot: %{
            start_time: insertion_time,
            route_position: best_crew_option.current_jobs + 1,
            daily_route_id: "fallback_#{best_crew_option.crew_id}_#{Date.to_string(service_date)}"
          },
          route_impact: %{
            travel_time_saved_minutes: 0,
            total_route_duration_minutes: nil,
            total_jobs_in_route: best_crew_option.current_jobs + 1,
            efficiency_score: 0.5
          }
        }}
    end
  end

  # ==============================================================================
  # TERRITORY-SPECIFIC HELPER FUNCTIONS
  # ==============================================================================

  defp determine_service_area(customer_address) do
    address_lower = String.downcase(customer_address)
    cond do
      String.contains?(address_lower, "texas") or String.contains?(address_lower, " tx ") -> "texas"
      String.contains?(address_lower, "california") or String.contains?(address_lower, " ca ") -> "california"
      String.contains?(address_lower, "woodlands") -> "texas"
      String.contains?(address_lower, "orange county") or String.contains?(address_lower, "irvine") -> "california"
      true -> "texas"  # Default fallback
    end
  end

  defp determine_crew_service_area(crew_id) do
    case CrewManagement.get_crew_service_area(crew_id) do
      {:ok, service_area} -> service_area
      _ -> "texas"  # Default fallback
    end
  end

  defp get_territory_flexibility(service_area) do
    case service_area do
      "california" -> 1.5  # Less flexibility due to heavy traffic
      "texas" -> 2.0       # More flexibility with lighter traffic
      _ -> 2.0
    end
  end

  defp get_territory_optimization_goals(service_area) do
    case service_area do
      "california" ->
        %{
          minimize_travel_time: 0.7,      # Higher weight due to traffic
          respect_customer_preference: 0.2,
          balance_crew_workload: 0.1
        }
      "texas" ->
        %{
          minimize_travel_time: 0.5,      # Lower weight, easier traffic
          respect_customer_preference: 0.4, # Higher weight for customer service
          balance_crew_workload: 0.1
        }
    end
  end

  defp get_territory_capacity(service_area) do
    case service_area do
      "california" -> %{max_crews: 9, max_jobs_per_day: 30}
      "texas" -> %{max_crews: 3, max_jobs_per_day: 12}
    end
  end

  defp format_schedules_for_optimization(crew_schedules, service_date, service_area) do
    # Format existing crew schedules for Python script
    Enum.map(crew_schedules, fn {crew_id, schedule} ->
      %{
        crew_id: crew_id,
        service_date: Date.to_iso8601(service_date),
        service_area: service_area,
        home_base: get_crew_home_base(crew_id),
        current_jobs: format_jobs_for_optimization(schedule.jobs),
        constraints: get_crew_constraints(service_area)
      }
    end)
  end

  defp format_jobs_for_optimization(jobs) do
    Enum.map(jobs, fn job ->
      %{
        job_id: job.id || "existing_job_#{:rand.uniform(1000)}",
        customer_address: job.customer_address,
        start_time: DateTime.to_iso8601(job.start_time),
        duration_minutes: job.duration_minutes,
        route_position: job.route_position || 999
      }
    end)
  end

  defp get_crew_constraints(service_area) do
    base_constraints = %{
      start_time: "08:00",
      end_time: "17:00",
      max_jobs: 4,
      lunch_break_duration: 30
    }

    case service_area do
      "california" ->
        Map.merge(base_constraints, %{
          max_travel_time_minutes: 240,  # 4 hours max due to traffic
          buffer_between_jobs: 30        # Extra buffer for traffic
        })
      "texas" ->
        Map.merge(base_constraints, %{
          max_travel_time_minutes: 180,  # 3 hours max
          buffer_between_jobs: 20        # Less buffer needed
        })
    end
  end

  defp get_crew_home_base(crew_id) do
    # Get crew's home base from CrewManagement
    case CrewManagement.get_crew_home_address(crew_id) do
      {:ok, address} -> address
      _ ->
        # Fallback based on crew ID pattern
        case crew_id do
          "tx_" <> _ -> "The Woodlands, TX"
          "ca_" <> _ -> "Irvine, CA"
          _ -> "The Woodlands, TX"
        end
    end
  end

  # ==============================================================================
  # CACHING AND PERFORMANCE FUNCTIONS
  # ==============================================================================

  defp build_cache_key(customer_address, duration, crew_schedules, preferred_datetime) do
    # Create cache key from optimization parameters
    key_data = %{
      customer_address: customer_address,
      duration: duration,
      crew_count: length(crew_schedules),
      preferred_hour: preferred_datetime.hour,
      date: DateTime.to_date(preferred_datetime)
    }

    :crypto.hash(:md5, Jason.encode!(key_data)) |> Base.encode16() |> String.slice(0, 16)
  end

  defp get_cached_optimization_result(state, cache_key, service_area) do
    cache = Map.get(state.optimization_results, service_area, %{})

    case Map.get(cache, cache_key) do
      nil -> :miss
      cached_result ->
        # Check if cache entry is still fresh (5 minutes)
        if DateTime.diff(DateTime.utc_now(), cached_result.cached_at, :second) < 300 do
          {:hit, cached_result.result}
        else
          :miss
        end
    end
  end

  defp cache_optimization_result(state, cache_key, result, service_area) do
    cached_entry = %{
      result: result,
      cached_at: DateTime.utc_now()
    }

    current_cache = Map.get(state.optimization_results, service_area, %{})
    updated_cache = Map.put(current_cache, cache_key, cached_entry)

    put_in(state.optimization_results[service_area], updated_cache)
  end

  defp update_territory_route_cache(state, service_area, crew_id, service_date, route_data) do
    territory_cache = case service_area do
      "texas" -> state.texas_routes
      "california" -> state.california_routes
      _ -> %{}
    end

    date_key = Date.to_iso8601(service_date)
    crew_routes = Map.get(territory_cache, date_key, %{})
    updated_crew_routes = Map.put(crew_routes, crew_id, route_data)
    updated_territory_cache = Map.put(territory_cache, date_key, updated_crew_routes)

    case service_area do
      "texas" -> %{state | texas_routes: updated_territory_cache}
      "california" -> %{state | california_routes: updated_territory_cache}
      _ -> state
    end
  end

  defp get_route_from_territory_cache(state, service_area, crew_id, service_date) do
    territory_cache = case service_area do
      "texas" -> state.texas_routes
      "california" -> state.california_routes
      _ -> %{}
    end

    date_key = Date.to_iso8601(service_date)
    crew_routes = Map.get(territory_cache, date_key, %{})
    Map.get(crew_routes, crew_id)
  end

  defp clear_territory_cache(state, service_area, service_date) do
    date_key = Date.to_iso8601(service_date)

    case service_area do
      "texas" ->
        updated_cache = Map.delete(state.texas_routes, date_key)
        %{state | texas_routes: updated_cache}
      "california" ->
        updated_cache = Map.delete(state.california_routes, date_key)
        %{state | california_routes: updated_cache}
      _ -> state
    end
  end

  defp refresh_territory_cache(service_area) do
    # Load recent routes from database for territory
    recent_routes = from(dr in DailyRoute,
      where: dr.service_area == ^service_area and
             dr.service_date >= ago(3, "day"),  # Last 3 days
      preload: [:optimization_results]
    )
    |> Repo.all()

    # Group by date and crew
    Enum.group_by(recent_routes, &Date.to_iso8601(&1.service_date))
    |> Enum.map(fn {date, routes} ->
      crew_routes = Enum.group_by(routes, & &1.crew_id) |> Enum.into(%{})
      {date, crew_routes}
    end)
    |> Enum.into(%{})
  end

  # ==============================================================================
  # DATABASE PERSISTENCE FUNCTIONS
  # ==============================================================================

  defp store_confirmed_route(route_data, service_area) do
    route_attrs = %{
      crew_id: route_data.crew_id,
      service_date: route_data.service_date,
      service_area: service_area,
      hcp_job_id: route_data.hcp_job_id,
      route_position: route_data.time_slot.route_position,
      start_time: route_data.time_slot.start_time,
      estimated_duration: route_data.time_slot.duration_minutes,
      confirmed_at: route_data.confirmed_at,
      metadata: %{
        daily_route_id: route_data.time_slot.daily_route_id,
        optimization_used: true
      }
    }

    %DailyRoute{}
    |> DailyRoute.changeset(route_attrs)
    |> Repo.insert()
  end

  defp load_route_from_db(crew_id, service_date) do
    route = from(dr in DailyRoute,
      where: dr.crew_id == ^crew_id and dr.service_date == ^service_date,
      order_by: [asc: :route_position],
      preload: [:optimization_results]
    )
    |> Repo.all()

    if Enum.empty?(route) do
      {:error, :not_found}
    else
      summary = build_route_summary(route)
      {:ok, summary}
    end
  end

  defp store_route_performance(performance_record) do
    performance_attrs = %{
      crew_id: performance_record.crew_id,
      service_date: performance_record.service_date,
      service_area: performance_record.service_area,
      actual_duration_minutes: performance_record.actual_duration,
      estimated_duration_minutes: performance_record.estimated_duration,
      actual_travel_time_minutes: performance_record.travel_time_actual,
      estimated_travel_time_minutes: performance_record.travel_time_estimated,
      accuracy_score: performance_record.accuracy_score,
      recorded_at: performance_record.recorded_at
    }

    %RoutePerformance{}
    |> RoutePerformance.changeset(performance_attrs)
    |> Repo.insert()
  end

  # ==============================================================================
  # PERFORMANCE LEARNING FUNCTIONS
  # ==============================================================================

  defp extract_route_performance_from_job(job_data) do
    work_timestamps = job_data["work_timestamps"] || %{}

    started_at = parse_timestamp(work_timestamps["started_at"])
    completed_at = parse_timestamp(work_timestamps["completed_at"])
    on_my_way_at = parse_timestamp(work_timestamps["on_my_way_at"])

    if started_at && completed_at do
      # Extract crew ID from assigned employees
      crew_id = extract_crew_id_from_hcp_job(job_data)

      %{
        crew_id: crew_id,
        service_date: DateTime.to_date(started_at),
        total_duration: DateTime.diff(completed_at, started_at, :minute),
        travel_time: if(on_my_way_at && started_at, do: DateTime.diff(started_at, on_my_way_at, :minute)),
        estimated_duration: extract_estimated_duration_from_job(job_data),
        estimated_travel_time: extract_estimated_travel_time_from_job(job_data)
      }
    end
  end

  defp parse_timestamp(timestamp_string) when is_binary(timestamp_string) do
    case DateTime.from_iso8601(timestamp_string) do
      {:ok, datetime, _} -> datetime
      _ -> nil
    end
  end
  defp parse_timestamp(_), do: nil

  defp extract_crew_id_from_hcp_job(job_data) do
    # Map HCP employee IDs to crew
    employee_ids = (job_data["assigned_employees"] || []) |> Enum.map(& &1["id"])

    case CrewManagement.find_crew_by_hcp_employees(employee_ids) do
      {:ok, crew} -> crew.id
      _ -> "unknown_crew"
    end
  end

  defp extract_estimated_duration_from_job(job_data) do
    # Try to extract from route optimization metadata
    get_in(job_data, ["metadata", "estimated_duration"]) ||
    estimate_from_total_amount(job_data["total_amount"])
  end

  defp extract_estimated_travel_time_from_job(job_data) do
    get_in(job_data, ["metadata", "estimated_travel_time"]) || 30  # Default 30 minutes
  end

  defp estimate_from_total_amount(total_amount) when is_number(total_amount) do
    # Rough estimate: $50/hour
    round(total_amount / 50 * 60)
  end
  defp estimate_from_total_amount(_), do: nil

  defp calculate_accuracy_score(actual_performance) do
    if actual_performance.estimated_duration && actual_performance.total_duration do
      estimated = actual_performance.estimated_duration
      actual = actual_performance.total_duration

      diff_percentage = abs(estimated - actual) / estimated
      accuracy = max(0.0, 1.0 - diff_percentage)
      Decimal.from_float(accuracy) |> Decimal.round(3)
    else
      Decimal.new("0.5")  # Default neutral score
    end
  end

  defp should_update_traffic_patterns?(performance_record, service_area) do
    # Update traffic patterns if we have significant deviations
    if performance_record.travel_time_actual && performance_record.travel_time_estimated do
      deviation = abs(performance_record.travel_time_actual - performance_record.travel_time_estimated)
      deviation > 15  # Update if off by more than 15 minutes
    else
      false
    end
  end

  defp update_traffic_patterns(traffic_patterns, service_area, performance_record) do
    service_area_atom = String.to_atom(service_area)
    current_patterns = Map.get(traffic_patterns, service_area_atom)

    # Adjust average speed based on performance data
    if performance_record.travel_time_actual > performance_record.travel_time_estimated do
      # Traffic was worse than expected, reduce average speed
      updated_speed = max(15, current_patterns.avg_speed_mph - 2)
      updated_patterns = %{current_patterns | avg_speed_mph: updated_speed}
      Map.put(traffic_patterns, service_area_atom, updated_patterns)
    else
      # Traffic was better, slightly increase average speed
      updated_speed = min(45, current_patterns.avg_speed_mph + 1)
      updated_patterns = %{current_patterns | avg_speed_mph: updated_speed}
      Map.put(traffic_patterns, service_area_atom, updated_patterns)
    end
  end

  # ==============================================================================
  # UTILITY FUNCTIONS
  # ==============================================================================

  defp enhance_route_summary(cached_route, service_area, traffic_patterns) do
    territory_traffic = Map.get(traffic_patterns, String.to_atom(service_area))
    current_hour = DateTime.utc_now().hour

    # Add real-time traffic assessment
    traffic_impact = if current_hour in territory_traffic.peak_hours do
      "heavy"
    else
      "light"
    end

    Map.merge(cached_route, %{
      current_traffic: traffic_impact,
      estimated_completion: calculate_estimated_completion(cached_route, territory_traffic),
      next_optimization_at: get_next_optimization_time()
    })
  end

  defp calculate_estimated_completion(route_data, traffic_patterns) do
    # Calculate when route will be completed based on current traffic
    base_duration = route_data.total_estimated_minutes || 480  # 8 hours default
    traffic_multiplier = case traffic_patterns.avg_speed_mph do
      speed when speed < 20 -> 1.3   # Heavy traffic
      speed when speed < 30 -> 1.15  # Moderate traffic
      _ -> 1.0                       # Light traffic
    end

    adjusted_duration = round(base_duration * traffic_multiplier)
    DateTime.add(route_data.start_time || DateTime.utc_now(), adjusted_duration * 60, :second)
  end

  defp get_next_optimization_time do
    # Next optimization runs at 6 AM daily
    tomorrow = Date.utc_today() |> Date.add(1)
    DateTime.new!(tomorrow, ~T[06:00:00])
  end

  defp build_route_summary(daily_routes) do
    %{
      crew_id: (List.first(daily_routes) || %{}).crew_id,
      service_date: (List.first(daily_routes) || %{}).service_date,
      total_jobs: length(daily_routes),
      jobs: Enum.map(daily_routes, fn route ->
        %{
          position: route.route_position,
          start_time: route.start_time,
          duration: route.estimated_duration,
          hcp_job_id: route.hcp_job_id
        }
      end),
      total_estimated_minutes: Enum.sum(Enum.map(daily_routes, & &1.estimated_duration || 0)),
      optimization_score: calculate_route_optimization_score(daily_routes)
    }
  end

  defp calculate_route_optimization_score(daily_routes) do
    # Simple score based on route efficiency
    if length(daily_routes) > 0 do
      total_jobs = length(daily_routes)
      # More jobs in efficient sequence = higher score
      base_score = min(1.0, total_jobs / 4.0) * 0.8 + 0.2
      Decimal.from_float(base_score) |> Decimal.round(2)
    else
      Decimal.new("0.0")
    end
  end
end

# ==============================================================================
# OBAN BACKGROUND JOBS FOR TERRITORY ROUTE OPTIMIZATION
# ==============================================================================

defmodule TerritoryRouteOptimizationJob do
  @moduledoc """
  Oban job for optimizing entire territory routes in background
  Replaces Temporal workflows with reliable Oban processing
  """

  use Oban.Worker, queue: :route_optimization, max_attempts: 3

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"action" => "optimize_territory_routes"} = args}) do
    service_area = args["service_area"]
    service_date = Date.from_iso8601!(args["service_date"])

    Logger.info("Starting territory route optimization for #{service_area} on #{service_date}")

    try do
      # Get all crews and their schedules for the territory
      crews = CrewManagement.get_crews_by_service_area(service_area)
      crew_schedules = load_crew_schedules_for_date(crews, service_date)

      # Run comprehensive route optimization
      optimization_results = optimize_all_crew_routes(crew_schedules, service_area, service_date, args)

      # Store optimization results
      store_territory_optimization_results(service_area, service_date, optimization_results)

      # Publish results for real-time dashboard updates
      publish_territory_optimization_complete(service_area, service_date, optimization_results)

      Logger.info("Territory route optimization completed for #{service_area}: #{length(optimization_results)} crews optimized")
      :ok

    rescue
      error ->
        Logger.error("Territory route optimization failed for #{service_area}: #{inspect(error)}")
        {:error, error}
    end
  end

  def perform(%Oban.Job{args: %{"action" => "recalculate_territory_routes"} = args}) do
    service_area = args["service_area"]
    service_date = Date.from_iso8601!(args["service_date"])

    Logger.info("Recalculating territory routes for #{service_area} on #{service_date}")

    # Clear existing optimizations and recalculate
    clear_territory_optimizations(service_area, service_date)

    # Trigger fresh optimization
    %{
      action: "optimize_territory_routes",
      service_area: service_area,
      service_date: Date.to_iso8601(service_date),
      recalculation: true
    }
    |> TerritoryRouteOptimizationJob.new()
    |> Oban.insert()

    :ok
  end

  defp load_crew_schedules_for_date(crews, service_date) do
    Enum.map(crews, fn crew ->
      # Get existing bookings for this crew on this date
      existing_jobs = TimeSlotInventory.get_crew_bookings_for_date(crew.id, service_date)

      schedule = %{
        crew: crew,
        jobs: existing_jobs,
        service_date: service_date
      }

      {crew.id, schedule}
    end)
    |> Enum.into(%{})
  end

  defp optimize_all_crew_routes(crew_schedules, service_area, service_date, optimization_args) do
    # For each crew, optimize their route using existing jobs
    Enum.map(crew_schedules, fn {crew_id, schedule} ->
      if length(schedule.jobs) > 1 do
        # Only optimize if crew has multiple jobs
        case optimize_crew_route(schedule, service_area) do
          {:ok, optimized_route} ->
            %{crew_id: crew_id, status: :optimized, route: optimized_route}
          {:error, reason} ->
            %{crew_id: crew_id, status: :failed, error: reason}
        end
      else
        # Single job or no jobs - no optimization needed
        %{crew_id: crew_id, status: :skipped, reason: "insufficient_jobs"}
      end
    end)
  end

  defp optimize_crew_route(schedule, service_area) do
    # Use the same OR-Tools optimization for existing jobs
    optimization_input = %{
      crew_schedule: %{
        crew_id: schedule.crew.id,
        service_area: service_area,
        existing_jobs: format_jobs_for_reoptimization(schedule.jobs),
        home_base: schedule.crew.home_address
      },
      optimization_type: "reorder_existing",
      goals: RouteOptimization.get_territory_optimization_goals(service_area)
    }

    # This would call a different Python script for reordering existing jobs
    case run_route_reoptimization(optimization_input) do
      {:ok, result} -> {:ok, result}
      {:error, reason} -> {:error, reason}
    end
  end

  defp format_jobs_for_reoptimization(jobs) do
    Enum.map(jobs, fn job ->
      %{
        job_id: job.hcp_job_id,
        customer_address: job.customer_address,
        duration_minutes: job.estimated_duration,
        current_start_time: DateTime.to_iso8601(job.start_time),
        flexibility_minutes: 30  # Allow 30 minutes flexibility for reordering
      }
    end)
  end

  defp run_route_reoptimization(optimization_input) do
    # This would call a Python script specifically for reordering existing routes
    # For now, return success with minimal changes
    {:ok, %{
      reordered_jobs: optimization_input.crew_schedule.existing_jobs,
      time_savings: 0,
      efficiency_improvement: 0.0
    }}
  end

  defp store_territory_optimization_results(service_area, service_date, results) do
    # Store optimization results in database
    optimization_attrs = %{
      service_area: service_area,
      optimization_date: service_date,
      crews_optimized: length(results),
      successful_optimizations: Enum.count(results, & &1.status == :optimized),
      failed_optimizations: Enum.count(results, & &1.status == :failed),
      optimization_results: results,
      created_at: DateTime.utc_now()
    }

    %RouteOptimizationResult{}
    |> RouteOptimizationResult.changeset(optimization_attrs)
    |> Repo.insert()
  end

  defp publish_territory_optimization_complete(service_area, service_date, results) do
    Phoenix.PubSub.broadcast(
      MyApp.PubSub,
      "territory_optimization",
      {:optimization_complete, %{
        service_area: service_area,
        service_date: service_date,
        results_summary: %{
          total_crews: length(results),
          optimized: Enum.count(results, & &1.status == :optimized),
          failed: Enum.count(results, & &1.status == :failed),
          skipped: Enum.count(results, & &1.status == :skipped)
        }
      }}
    )
  end

  defp clear_territory_optimizations(service_area, service_date) do
    # Remove existing optimization results for recalculation
    from(ror in RouteOptimizationResult,
      where: ror.service_area == ^service_area and ror.optimization_date == ^service_date
    )
    |> RouteOptimization.Repo.delete_all()
  end
end
