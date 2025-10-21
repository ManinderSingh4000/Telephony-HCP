defmodule MyAppWeb.GraphQL.Resolvers.CrewResolver do
  @moduledoc """
  GraphQL resolvers for crew management with territory isolation and performance tracking.
  """

  require Logger
  alias CrewManagement
  alias TimeSlotInventory.InventoryService
  alias AuditLogging

  # ==============================================================================
  # QUERY RESOLVERS
  # ==============================================================================

  def list_crews(_parent, args, %{context: %{current_user: user}}) do
    service_area = get_user_service_area(user, args[:service_area])
    active_only = args[:active_only] || true
    with_availability = args[:with_availability] || false

    filters = %{
      service_area: service_area,
      active: active_only
    }

    case CrewManagement.list_crews(filters) do
      {:ok, crews} ->
        if with_availability do
          crews_with_availability = add_availability_data(crews)
          {:ok, crews_with_availability}
        else
          {:ok, crews}
        end

      {:error, reason} ->
        Logger.error("Failed to list crews: #{inspect(reason)}")
        {:error, "Unable to retrieve crews"}
    end
  end

  def get_crew(_parent, args, %{context: %{current_user: user}}) do
    %{id: crew_id} = args
    include_schedule = args[:include_schedule] || false
    schedule_date = args[:schedule_date]

    case CrewManagement.get_crew(crew_id) do
      nil ->
        {:error, "Crew not found"}

      crew ->
        if user_can_access_territory?(user, crew.service_area) do
          if include_schedule do
            date = schedule_date || Date.utc_today()

            case get_crew_schedule_data(crew_id, date) do
              {:ok, schedule} ->
                {:ok, Map.put(crew, :current_schedule, schedule)}

              {:error, _reason} ->
                # Return crew without schedule if schedule fetch fails
                {:ok, Map.put(crew, :current_schedule, nil)}
            end
          else
            {:ok, crew}
          end
        else
          {:error, "Access denied"}
        end
    end
  end

  def get_schedule(_parent, %{crew_id: crew_id, date: date}, %{context: %{current_user: user}}) do
    # Verify user can access this crew's territory
    case CrewManagement.get_crew(crew_id) do
      nil ->
        {:error, "Crew not found"}

      crew ->
        if user_can_access_territory?(user, crew.service_area) do
          get_crew_schedule_data(crew_id, date)
        else
          {:error, "Access denied"}
        end
    end
  end

  def get_performance_metrics(_parent, args, %{context: %{current_user: user}}) do
    %{crew_id: crew_id, date_range: date_range} = args
    include_comparisons = args[:include_comparisons] || false

    # Verify access
    case CrewManagement.get_crew(crew_id) do
      nil ->
        {:error, "Crew not found"}

      crew ->
        if user_can_access_territory?(user, crew.service_area) do
          case AuditLogging.get_crew_performance_metrics(crew_id, date_range) do
            {:ok, metrics} ->
              if include_comparisons do
                territory_avg = get_territory_average_metrics(crew.service_area, date_range)
                metrics_with_comparisons = Map.put(metrics, :territory_comparison, territory_avg)
                {:ok, metrics_with_comparisons}
              else
                {:ok, metrics}
              end

            {:error, reason} ->
              Logger.error("Failed to get crew metrics: #{inspect(reason)}")
              {:error, "Unable to retrieve performance metrics"}
          end
        else
          {:error, "Access denied"}
        end
    end
  end

  def get_current_schedule(_parent, args, %{context: %{current_user: user}}) do
    %{crew_id: crew_id} = args
    date = args[:date] || Date.utc_today()

    # Verify user can access this crew's territory
    case CrewManagement.get_crew(crew_id) do
      nil ->
        {:error, "Crew not found"}

      crew ->
        if user_can_access_territory?(user, crew.service_area) do
          get_crew_schedule_data(crew_id, date)
        else
          {:error, "Access denied"}
        end
    end
  end

  # ==============================================================================
  # MUTATION RESOLVERS
  # ==============================================================================

  def create_crew_pair(_parent, %{input: crew_input}, %{context: %{current_user: user}}) do
    if user_can_access_territory?(user, to_string(crew_input.service_area)) do
      case CrewManagement.create_crew_pair(
        crew_input.lead_employee_hcp_id,
        crew_input.assistant_employee_hcp_id,
        crew_input.name,
        crew_input.home_address,
        to_string(crew_input.service_area)
      ) do
        {:ok, crew} ->
          AuditLogging.log_event(
            "crew_created",
            "crew",
            crew.id,
            %{
              service_area: crew.service_area,
              crew_name: crew.name,
              lead_employee: crew_input.lead_employee_hcp_id,
              assistant_employee: crew_input.assistant_employee_hcp_id
            },
            user.id
          )

          {:ok, crew}

        {:error, changeset} ->
          {:error, format_changeset_errors(changeset)}
      end
    else
      {:error, "Access denied for territory"}
    end
  end

  def update_crew(_parent, args, %{context: %{current_user: user}}) do
    %{crew_id: crew_id, updates: updates} = args

    case CrewManagement.get_crew(crew_id) do
      nil ->
        {:error, "Crew not found"}

      crew ->
        if user_can_access_territory?(user, crew.service_area) do
          case CrewManagement.update_crew(crew, updates) do
            {:ok, updated_crew} ->
              AuditLogging.log_event(
                "crew_updated",
                "crew",
                crew_id,
                updates,
                user.id
              )

              {:ok, %{success: true, crew: updated_crew, errors: []}}

            {:error, changeset} ->
              {:ok, %{
                success: false,
                crew: nil,
                errors: format_changeset_errors(changeset)
              }}
          end
        else
          {:error, "Access denied"}
        end
    end
  end

  def set_time_off(_parent, %{input: time_off_input}, %{context: %{current_user: user}}) do
    crew_id = time_off_input.crew_id

    case CrewManagement.get_crew(crew_id) do
      nil ->
        {:error, "Crew not found"}

      crew ->
        if user_can_access_territory?(user, crew.service_area) do
          case CrewManagement.set_crew_time_off(
            crew_id,
            time_off_input.start_date,
            time_off_input.end_date,
            time_off_input.reason || "Time off",
            user.id
          ) do
            {:ok, time_off_event} ->
              AuditLogging.log_event(
                "crew_time_off_set",
                "crew",
                crew_id,
                %{
                  start_date: time_off_input.start_date,
                  end_date: time_off_input.end_date,
                  reason: time_off_input.reason
                },
                user.id
              )

              {:ok, %{success: true, time_off_event: time_off_event, errors: []}}

            {:error, reason} ->
              {:ok, %{
                success: false,
                time_off_event: nil,
                errors: [%{field: nil, message: format_error_message(reason)}]
              }}
          end
        else
          {:error, "Access denied"}
        end
    end
  end

  def update_home_address(_parent, args, %{context: %{current_user: user}}) do
    %{crew_id: crew_id, new_address: new_address} = args

    case CrewManagement.get_crew(crew_id) do
      nil ->
        {:error, "Crew not found"}

      crew ->
        if user_can_access_territory?(user, crew.service_area) do
          case CrewManagement.update_crew_home_address(crew_id, new_address) do
            {:ok, updated_crew} ->
              AuditLogging.log_event(
                "crew_address_updated",
                "crew",
                crew_id,
                %{old_address: crew.home_address, new_address: new_address},
                user.id
              )

              {:ok, %{success: true, crew: updated_crew, errors: []}}

            {:error, reason} ->
              {:ok, %{
                success: false,
                crew: nil,
                errors: [%{field: "home_address", message: format_error_message(reason)}]
              }}
          end
        else
          {:error, "Access denied"}
        end
    end
  end

  # ==============================================================================
  # HELPER FUNCTIONS
  # ==============================================================================

  defp add_availability_data(crews) do
    Enum.map(crews, fn crew ->
      case get_crew_availability_summary(crew.id) do
        {:ok, availability} -> Map.put(crew, :availability_summary, availability)
        _ -> Map.put(crew, :availability_summary, nil)
      end
    end)
  end

  defp get_crew_schedule_data(crew_id, date) do
    case InventoryService.get_crew_schedule(crew_id, date) do
      {:ok, schedule_data} ->
        formatted_schedule = %{
          crew_id: crew_id,
          date: date,
          jobs: format_scheduled_jobs(schedule_data.jobs),
          time_off: schedule_data.time_off_events,
          utilization_percentage: calculate_utilization(schedule_data),
          route_optimization: schedule_data.route_summary
        }
        {:ok, formatted_schedule}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp format_scheduled_jobs(jobs) do
    Enum.map(jobs, fn job ->
      %{
        hcp_job_id: job.hcp_job_id,
        customer_name: job.customer_name,
        customer_address: job.customer_address,
        start_time: job.start_time,
        end_time: job.end_time,
        duration_minutes: job.duration_minutes,
        route_position: job.route_position,
        service_type: job.service_type,
        status: job.status
      }
    end)
  end

  defp calculate_utilization(schedule_data) do
    total_work_minutes = 8 * 60  # 8 hour work day
    scheduled_minutes = Enum.sum(Enum.map(schedule_data.jobs, & &1.duration_minutes))

    if total_work_minutes > 0 do
      Float.round(scheduled_minutes / total_work_minutes * 100, 1)
    else
      0.0
    end
  end

  defp get_crew_availability_summary(crew_id) do
    today = Date.utc_today()

    # Get next 7 days of availability
    availability_data = Enum.map(0..6, fn days_ahead ->
      check_date = Date.add(today, days_ahead)

      case InventoryService.check_crew_availability(crew_id, check_date) do
        {:ok, availability} -> {check_date, availability}
        _ -> {check_date, %{available_slots: [], utilization: 0}}
      end
    end)

    {:ok, %{
      next_7_days: availability_data,
      next_available_datetime: find_next_available_slot(availability_data)
    }}
  end

  defp find_next_available_slot(availability_data) do
    Enum.find_value(availability_data, fn {_date, availability} ->
      case availability.available_slots do
        [first_slot | _] -> first_slot.start_time
        [] -> nil
      end
    end)
  end

  defp get_territory_average_metrics(service_area, date_range) do
    case AuditLogging.get_territory_analytics(service_area, date_range) do
      {:ok, territory_data} -> territory_data.crew_averages
      _ -> %{}
    end
  end

  defp format_changeset_errors(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {msg, opts} ->
      Enum.reduce(opts, msg, fn {key, value}, acc ->
        String.replace(acc, "%{#{key}}", to_string(value))
      end)
    end)
    |> Enum.map(fn {field, messages} ->
      %{field: to_string(field), message: List.first(messages)}
    end)
  end

  defp format_error_message(:invalid_date_range), do: "Invalid date range"
  defp format_error_message(:crew_unavailable), do: "Crew is not available during this time"
  defp format_error_message(:address_geocoding_failed), do: "Unable to process address"
  defp format_error_message(_), do: "An error occurred"

  defp user_can_access_territory?(user, territory) do
    territory in (user.service_areas || [])
  end

  defp get_user_service_area(user, requested_area) do
    case requested_area do
      area when area in [:texas, :california] ->
        area_string = to_string(area)
        if user_can_access_territory?(user, area_string), do: area_string, else: nil
      _ ->
        nil
    end
  end
end
