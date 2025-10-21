defmodule MyAppWeb.GraphQL.Resolvers.ScheduleResolver do
  @moduledoc """
  GraphQL resolvers for schedule management and optimization.
  """

  require Logger
  alias TimeSlotInventory.InventoryService
  alias RouteOptimization
  alias AuditLogging

  # ==============================================================================
  # QUERY RESOLVERS
  # ==============================================================================

  def get_daily_schedule(_parent, args, %{context: %{current_user: user}}) do
    %{
      date: date,
      territory: territory
    } = args

    territory_string = to_string(territory)

    if user_can_access_territory?(user, territory_string) do
      case InventoryService.get_daily_schedule(date, territory_string) do
        {:ok, schedule_data} ->
          formatted_schedule = format_daily_schedule(schedule_data, territory_string)
          {:ok, formatted_schedule}

        {:error, reason} ->
          Logger.error("Failed to get daily schedule: #{inspect(reason)}")
          {:error, "Unable to retrieve daily schedule"}
      end
    else
      {:error, "Access denied for territory"}
    end
  end

  def get_crew_schedule(_parent, args, %{context: %{current_user: user}}) do
    %{
      crew_id: crew_id,
      date: date
    } = args

    # Verify user can access this crew
    case CrewManagement.get_crew(crew_id) do
      nil ->
        {:error, "Crew not found"}

      crew ->
        if user_can_access_territory?(user, crew.service_area) do
          case InventoryService.get_crew_schedule(crew_id, date) do
            {:ok, schedule_data} ->
              formatted_schedule = format_crew_schedule(schedule_data, crew)
              {:ok, formatted_schedule}

            {:error, reason} ->
              Logger.error("Failed to get crew schedule: #{inspect(reason)}")
              {:error, "Unable to retrieve crew schedule"}
          end
        else
          {:error, "Access denied"}
        end
    end
  end

  def get_available_slots(_parent, args, %{context: %{current_user: user}}) do
    %{
      territory: territory,
      date: date,
      duration_minutes: duration_minutes
    } = args

    territory_string = to_string(territory)

    if user_can_access_territory?(user, territory_string) do
      case InventoryService.get_available_slots(date, duration_minutes, territory_string) do
        {:ok, available_slots} ->
          formatted_slots = format_available_slots(available_slots)
          {:ok, formatted_slots}

        {:error, reason} ->
          Logger.error("Failed to get available slots: #{inspect(reason)}")
          {:error, "Unable to retrieve available slots"}
      end
    else
      {:error, "Access denied for territory"}
    end
  end

  def get_schedule_conflicts(_parent, args, %{context: %{current_user: user}}) do
    %{
      crew_id: crew_id,
      date: date
    } = args

    # Verify user can access this crew
    case CrewManagement.get_crew(crew_id) do
      nil ->
        {:error, "Crew not found"}

      crew ->
        if user_can_access_territory?(user, crew.service_area) do
          case InventoryService.detect_schedule_conflicts(crew_id, date) do
            {:ok, conflicts} ->
              formatted_conflicts = format_schedule_conflicts(conflicts)
              {:ok, formatted_conflicts}

            {:error, reason} ->
              Logger.error("Failed to get schedule conflicts: #{inspect(reason)}")
              {:error, "Unable to retrieve schedule conflicts"}
          end
        else
          {:error, "Access denied"}
        end
    end
  end

  def get_optimization_suggestions(_parent, args, %{context: %{current_user: user}}) do
    %{
      territory: territory,
      date: date
    } = args

    territory_string = to_string(territory)

    if user_can_access_territory?(user, territory_string) do
      case RouteOptimization.get_optimization_suggestions(date, territory_string) do
        {:ok, suggestions} ->
          formatted_suggestions = format_optimization_suggestions(suggestions)
          {:ok, formatted_suggestions}

        {:error, reason} ->
          Logger.error("Failed to get optimization suggestions: #{inspect(reason)}")
          {:error, "Unable to retrieve optimization suggestions"}
      end
    else
      {:error, "Access denied for territory"}
    end
  end

  def get_schedule_analytics(_parent, args, %{context: %{current_user: user}}) do
    %{
      territory: territory,
      date_range: date_range
    } = args

    territory_string = to_string(territory)

    if user_can_access_territory?(user, territory_string) do
      case AuditLogging.get_schedule_analytics(territory_string, date_range) do
        {:ok, analytics} ->
          formatted_analytics = format_schedule_analytics(analytics)
          {:ok, formatted_analytics}

        {:error, reason} ->
          Logger.error("Failed to get schedule analytics: #{inspect(reason)}")
          {:error, "Unable to retrieve schedule analytics"}
      end
    else
      {:error, "Access denied for territory"}
    end
  end

  # ==============================================================================
  # MUTATION RESOLVERS
  # ==============================================================================

  def optimize_schedule(_parent, args, %{context: %{current_user: user}}) do
    %{
      territory: territory,
      date: date,
      optimization_type: optimization_type
    } = args

    territory_string = to_string(territory)

    if user_can_access_territory?(user, territory_string) do
      Logger.info("Running #{optimization_type} optimization for #{territory_string} on #{date}")

      case RouteOptimization.optimize_schedule(date, territory_string, optimization_type) do
        {:ok, optimization_result} ->
          AuditLogging.log_event(
            "schedule_optimized",
            "schedule",
            "territory_#{territory_string}_#{date}",
            %{
              optimization_type: optimization_type,
              territory: territory_string,
              date: date,
              improvements: optimization_result.improvements,
              affected_crews: length(optimization_result.affected_crews)
            },
            user.id
          )

          publish_schedule_optimized(optimization_result, territory_string)

          {:ok, %{
            success: true,
            optimization: format_optimization_result(optimization_result),
            errors: []
          }}

        {:error, reason} ->
          Logger.error("Schedule optimization failed: #{inspect(reason)}")

          {:ok, %{
            success: false,
            optimization: nil,
            errors: [format_optimization_error(reason)]
          }}
      end
    else
      {:error, "Access denied for territory"}
    end
  end

  def reschedule_job(_parent, args, %{context: %{current_user: user}}) do
    %{
      job_id: job_id,
      new_datetime: new_datetime,
      reason: reason
    } = args

    notify_customer = args[:notify_customer] || true

    # Get job details to verify territory access
    case InventoryService.get_job_details(job_id) do
      nil ->
        {:error, "Job not found"}

      job ->
        if user_can_access_territory?(user, job.service_area) do
          case InventoryService.reschedule_job(
            job_id,
            new_datetime,
            reason,
            notify_customer,
            user.id
          ) do
            {:ok, reschedule_result} ->
              AuditLogging.log_event(
                "job_rescheduled",
                "job",
                job_id,
                %{
                  old_datetime: reschedule_result.old_datetime,
                  new_datetime: new_datetime,
                  reason: reason,
                  notify_customer: notify_customer
                },
                user.id
              )

              publish_job_rescheduled(reschedule_result, job.service_area)

              {:ok, %{
                success: true,
                job: reschedule_result.updated_job,
                errors: []
              }}

            {:error, reschedule_reason} ->
              {:ok, %{
                success: false,
                job: nil,
                errors: [format_reschedule_error(reschedule_reason)]
              }}
          end
        else
          {:error, "Access denied"}
        end
    end
  end

  def block_time_slot(_parent, args, %{context: %{current_user: user}}) do
    %{
      crew_id: crew_id,
      start_time: start_time,
      end_time: end_time,
      reason: reason
    } = args

    # Verify user can access this crew
    case CrewManagement.get_crew(crew_id) do
      nil ->
        {:error, "Crew not found"}

      crew ->
        if user_can_access_territory?(user, crew.service_area) do
          case InventoryService.block_time_slot(
            crew_id,
            start_time,
            end_time,
            reason,
            user.id
          ) do
            {:ok, blocked_slot} ->
              AuditLogging.log_event(
                "time_slot_blocked",
                "time_slot",
                blocked_slot.id,
                %{
                  crew_id: crew_id,
                  start_time: start_time,
                  end_time: end_time,
                  reason: reason
                },
                user.id
              )

              publish_time_slot_blocked(blocked_slot, crew.service_area)

              {:ok, %{
                success: true,
                time_slot: blocked_slot,
                errors: []
              }}

            {:error, block_reason} ->
              {:ok, %{
                success: false,
                time_slot: nil,
                errors: [format_block_error(block_reason)]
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

  defp format_daily_schedule(schedule_data, territory) do
    %{
      date: schedule_data.date,
      territory: territory,
      total_crews: length(schedule_data.crews),
      active_crews: length(Enum.filter(schedule_data.crews, & &1.active)),
      total_jobs: length(schedule_data.jobs),
      completed_jobs: length(Enum.filter(schedule_data.jobs, & &1.status == "completed")),
      utilization_percentage: calculate_territory_utilization(schedule_data),
      crews: schedule_data.crews,
      jobs: schedule_data.jobs,
      conflicts: format_schedule_conflicts(schedule_data.conflicts),
      optimization_score: schedule_data.optimization_score
    }
  end

  defp format_crew_schedule(schedule_data, crew) do
    %{
      crew_id: crew.id,
      crew_name: crew.name,
      date: schedule_data.date,
      jobs: format_scheduled_jobs(schedule_data.jobs),
      time_off: schedule_data.time_off_events,
      utilization_percentage: calculate_crew_utilization(schedule_data),
      route_summary: format_route_summary(schedule_data.route_summary),
      conflicts: format_schedule_conflicts(schedule_data.conflicts),
      next_available_slot: schedule_data.next_available_slot
    }
  end

  defp format_available_slots(available_slots) do
    Enum.map(available_slots, fn slot ->
      %{
        start_time: slot.start_time,
        end_time: slot.end_time,
        duration_minutes: slot.duration_minutes,
        crew_id: slot.crew_id,
        crew_name: slot.crew_name,
        service_area: slot.service_area,
        confidence_score: slot.confidence_score
      }
    end)
  end

  defp format_scheduled_jobs(jobs) do
    Enum.map(jobs, fn job ->
      %{
        job_id: job.id,
        hcp_job_id: job.hcp_job_id,
        customer_name: job.customer_name,
        customer_address: job.customer_address,
        start_time: job.start_time,
        end_time: job.end_time,
        duration_minutes: job.duration_minutes,
        service_type: job.service_type,
        status: job.status,
        route_position: job.route_position,
        crew_id: job.crew_id
      }
    end)
  end

  defp format_schedule_conflicts(conflicts) do
    Enum.map(conflicts, fn conflict ->
      %{
        type: conflict.type,
        severity: conflict.severity,
        description: conflict.description,
        affected_crews: conflict.affected_crews,
        affected_jobs: conflict.affected_jobs,
        suggested_resolution: conflict.suggested_resolution
      }
    end)
  end

  defp format_optimization_suggestions(suggestions) do
    Enum.map(suggestions, fn suggestion ->
      %{
        type: suggestion.type,
        description: suggestion.description,
        estimated_improvement: suggestion.estimated_improvement,
        affected_crews: suggestion.affected_crews,
        complexity: suggestion.complexity,
        confidence_score: suggestion.confidence_score
      }
    end)
  end

  defp format_optimization_result(optimization_result) do
    %{
      optimization_type: optimization_result.optimization_type,
      territory: optimization_result.territory,
      date: optimization_result.date,
      improvements: optimization_result.improvements,
      affected_crews: optimization_result.affected_crews,
      execution_time: optimization_result.execution_time,
      success_rate: optimization_result.success_rate,
      recommendations: optimization_result.recommendations
    }
  end

  defp format_schedule_analytics(analytics) do
    %{
      territory: analytics.territory,
      date_range: analytics.date_range,
      total_bookings: analytics.total_bookings,
      average_utilization: analytics.average_utilization,
      optimization_impact: analytics.optimization_impact,
      conflict_rate: analytics.conflict_rate,
      crew_performance: analytics.crew_performance,
      trends: analytics.trends
    }
  end

  defp calculate_territory_utilization(schedule_data) do
    total_crew_minutes = length(schedule_data.crews) * 8 * 60  # 8 hours per crew
    scheduled_minutes = Enum.sum(Enum.map(schedule_data.jobs, & &1.duration_minutes))

    if total_crew_minutes > 0 do
      Float.round(scheduled_minutes / total_crew_minutes * 100, 1)
    else
      0.0
    end
  end

  defp calculate_crew_utilization(schedule_data) do
    total_work_minutes = 8 * 60  # 8 hour work day
    scheduled_minutes = Enum.sum(Enum.map(schedule_data.jobs, & &1.duration_minutes))

    if total_work_minutes > 0 do
      Float.round(scheduled_minutes / total_work_minutes * 100, 1)
    else
      0.0
    end
  end

  defp format_route_summary(route_summary) do
    %{
      total_distance: route_summary.total_distance,
      estimated_drive_time: route_summary.estimated_drive_time,
      number_of_stops: route_summary.number_of_stops,
      efficiency_score: route_summary.efficiency_score,
      route_sequence: route_summary.route_sequence
    }
  end

  defp format_optimization_error(reason) do
    %{
      field: nil,
      message: format_error_message(reason),
      code: to_string(reason)
    }
  end

  defp format_reschedule_error(reason) do
    %{
      field: nil,
      message: format_error_message(reason),
      code: to_string(reason)
    }
  end

  defp format_block_error(reason) do
    %{
      field: nil,
      message: format_error_message(reason),
      code: to_string(reason)
    }
  end

  defp format_error_message(:no_available_slots), do: "No available time slots"
  defp format_error_message(:scheduling_conflict), do: "Scheduling conflict detected"
  defp format_error_message(:crew_unavailable), do: "Crew is not available"
  defp format_error_message(:invalid_time_range), do: "Invalid time range"
  defp format_error_message(:optimization_failed), do: "Schedule optimization failed"
  defp format_error_message(_), do: "An error occurred processing the request"

  defp publish_schedule_optimized(optimization_result, territory) do
    Absinthe.Subscription.publish(
      MyAppWeb.Endpoint,
      optimization_result,
      territory_updates: territory
    )
  end

  defp publish_job_rescheduled(reschedule_result, territory) do
    Absinthe.Subscription.publish(
      MyAppWeb.Endpoint,
      reschedule_result,
      territory_updates: territory
    )
  end

  defp publish_time_slot_blocked(blocked_slot, territory) do
    Absinthe.Subscription.publish(
      MyAppWeb.Endpoint,
      blocked_slot,
      territory_updates: territory
    )
  end

  defp user_can_access_territory?(user, territory) do
    territory in (user.service_areas || [])
  end
end
