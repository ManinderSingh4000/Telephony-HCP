defmodule MyAppWeb.GraphQL.Resolvers.RouteResolver do
  @moduledoc """
  GraphQL resolvers for route optimization and management.
  """

  require Logger
  alias RouteOptimization
  alias TimeSlotInventory.InventoryService
  alias AuditLogging

  # ==============================================================================
  # QUERY RESOLVERS
  # ==============================================================================

  def get_optimized_route(_parent, args, %{context: %{current_user: user}}) do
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
          case RouteOptimization.get_optimized_route(crew_id, date) do
            {:ok, route_data} ->
              formatted_route = format_optimized_route(route_data)
              {:ok, formatted_route}

            {:error, reason} ->
              Logger.error("Failed to get optimized route: #{inspect(reason)}")
              {:error, "Unable to retrieve optimized route"}
          end
        else
          {:error, "Access denied"}
        end
    end
  end

  def get_route_performance(_parent, args, %{context: %{current_user: user}}) do
    %{
      crew_id: crew_id,
      date_range: date_range
    } = args

    # Verify user can access this crew
    case CrewManagement.get_crew(crew_id) do
      nil ->
        {:error, "Crew not found"}

      crew ->
        if user_can_access_territory?(user, crew.service_area) do
          case RouteOptimization.get_route_performance(crew_id, date_range) do
            {:ok, performance_data} ->
              formatted_performance = format_route_performance(performance_data)
              {:ok, formatted_performance}

            {:error, reason} ->
              Logger.error("Failed to get route performance: #{inspect(reason)}")
              {:error, "Unable to retrieve route performance"}
          end
        else
          {:error, "Access denied"}
        end
    end
  end

  def get_route_analytics(_parent, args, %{context: %{current_user: user}}) do
    %{
      territory: territory,
      date_range: date_range
    } = args

    territory_string = to_string(territory)

    if user_can_access_territory?(user, territory_string) do
      case RouteOptimization.get_territory_route_analytics(territory_string, date_range) do
        {:ok, analytics} ->
          formatted_analytics = format_territory_analytics(analytics)
          {:ok, formatted_analytics}

        {:error, reason} ->
          Logger.error("Failed to get route analytics: #{inspect(reason)}")
          {:error, "Unable to retrieve route analytics"}
      end
    else
      {:error, "Access denied for territory"}
    end
  end

  def get_traffic_aware_eta(_parent, args, %{context: %{current_user: user}}) do
    %{
      crew_id: crew_id,
      customer_address: customer_address,
      appointment_time: appointment_time
    } = args

    # Verify user can access this crew
    case CrewManagement.get_crew(crew_id) do
      nil ->
        {:error, "Crew not found"}

      crew ->
        if user_can_access_territory?(user, crew.service_area) do
          case RouteOptimization.calculate_traffic_aware_eta(
            crew_id,
            customer_address,
            appointment_time
          ) do
            {:ok, eta_result} ->
              formatted_eta = format_traffic_eta(eta_result)
              {:ok, formatted_eta}

            {:error, reason} ->
              Logger.error("Failed to calculate traffic-aware ETA: #{inspect(reason)}")
              {:error, "Unable to calculate ETA"}
          end
        else
          {:error, "Access denied"}
        end
    end
  end

  def get_route_efficiency(_parent, args, %{context: %{current_user: user}}) do
    %{
      territory: territory,
      date: date
    } = args

    territory_string = to_string(territory)

    if user_can_access_territory?(user, territory_string) do
      case RouteOptimization.calculate_route_efficiency(date, territory_string) do
        {:ok, efficiency_data} ->
          formatted_efficiency = format_route_efficiency(efficiency_data)
          {:ok, formatted_efficiency}

        {:error, reason} ->
          Logger.error("Failed to calculate route efficiency: #{inspect(reason)}")
          {:error, "Unable to calculate route efficiency"}
      end
    else
      {:error, "Access denied for territory"}
    end
  end

  def get_optimization_alternatives(_parent, args, %{context: %{current_user: user}}) do
    %{
      crew_id: crew_id,
      date: date,
      current_route: current_route
    } = args

    # Verify user can access this crew
    case CrewManagement.get_crew(crew_id) do
      nil ->
        {:error, "Crew not found"}

      crew ->
        if user_can_access_territory?(user, crew.service_area) do
          case RouteOptimization.get_optimization_alternatives(
            crew_id,
            date,
            current_route
          ) do
            {:ok, alternatives} ->
              formatted_alternatives = format_optimization_alternatives(alternatives)
              {:ok, formatted_alternatives}

            {:error, reason} ->
              Logger.error("Failed to get optimization alternatives: #{inspect(reason)}")
              {:error, "Unable to retrieve optimization alternatives"}
          end
        else
          {:error, "Access denied"}
        end
    end
  end

  # ==============================================================================
  # MUTATION RESOLVERS
  # ==============================================================================

  def optimize_route(_parent, args, %{context: %{current_user: user}}) do
    %{
      crew_id: crew_id,
      date: date,
      optimization_criteria: optimization_criteria
    } = args

    # Verify user can access this crew
    case CrewManagement.get_crew(crew_id) do
      nil ->
        {:error, "Crew not found"}

      crew ->
        if user_can_access_territory?(user, crew.service_area) do
          Logger.info("Optimizing route for crew #{crew_id} on #{date}")

          case RouteOptimization.optimize_route(
            crew_id,
            date,
            optimization_criteria
          ) do
            {:ok, optimization_result} ->
              AuditLogging.log_event(
                "route_optimized",
                "route",
                "crew_#{crew_id}_#{date}",
                %{
                  crew_id: crew_id,
                  date: date,
                  optimization_criteria: optimization_criteria,
                  improvements: optimization_result.improvements,
                  old_distance: optimization_result.old_distance,
                  new_distance: optimization_result.new_distance
                },
                user.id
              )

              publish_route_optimized(optimization_result, crew.service_area)

              {:ok, %{
                success: true,
                route: format_optimized_route(optimization_result),
                errors: []
              }}

            {:error, reason} ->
              Logger.error("Route optimization failed: #{inspect(reason)}")

              {:ok, %{
                success: false,
                route: nil,
                errors: [format_optimization_error(reason)]
              }}
          end
        else
          {:error, "Access denied"}
        end
    end
  end

  def update_route_sequence(_parent, args, %{context: %{current_user: user}}) do
    %{
      crew_id: crew_id,
      date: date,
      new_sequence: new_sequence
    } = args

    # Verify user can access this crew
    case CrewManagement.get_crew(crew_id) do
      nil ->
        {:error, "Crew not found"}

      crew ->
        if user_can_access_territory?(user, crew.service_area) do
          case RouteOptimization.update_route_sequence(
            crew_id,
            date,
            new_sequence
          ) do
            {:ok, update_result} ->
              AuditLogging.log_event(
                "route_sequence_updated",
                "route",
                "crew_#{crew_id}_#{date}",
                %{
                  crew_id: crew_id,
                  date: date,
                  sequence_changes: length(new_sequence),
                  updated_by: user.id
                },
                user.id
              )

              publish_route_updated(update_result, crew.service_area)

              {:ok, %{
                success: true,
                route: format_updated_route(update_result),
                errors: []
              }}

            {:error, reason} ->
              {:ok, %{
                success: false,
                route: nil,
                errors: [format_update_error(reason)]
              }}
          end
        else
          {:error, "Access denied"}
        end
    end
  end

  def recalculate_eta(_parent, args, %{context: %{current_user: user}}) do
    %{
      crew_id: crew_id,
      date: date,
      job_id: job_id
    } = args

    # Verify user can access this crew
    case CrewManagement.get_crew(crew_id) do
      nil ->
        {:error, "Crew not found"}

      crew ->
        if user_can_access_territory?(user, crew.service_area) do
          case RouteOptimization.recalculate_job_eta(
            crew_id,
            date,
            job_id
          ) do
            {:ok, eta_result} ->
              AuditLogging.log_event(
                "eta_recalculated",
                "job",
                job_id,
                %{
                  crew_id: crew_id,
                  date: date,
                  new_eta: eta_result.new_eta,
                  reason: "manual_recalculation"
                },
                user.id
              )

              publish_eta_updated(eta_result, crew.service_area)

              {:ok, %{
                success: true,
                eta: format_updated_eta(eta_result),
                errors: []
              }}

            {:error, reason} ->
              {:ok, %{
                success: false,
                eta: nil,
                errors: [format_eta_error(reason)]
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

  defp format_optimized_route(route_data) do
    %{
      crew_id: route_data.crew_id,
      date: route_data.date,
      route_sequence: route_data.route_sequence,
      total_distance: route_data.total_distance,
      estimated_drive_time: route_data.estimated_drive_time,
      efficiency_score: route_data.efficiency_score,
      optimization_improvements: route_data.optimization_improvements,
      traffic_aware: route_data.traffic_aware,
      last_updated: route_data.last_updated
    }
  end

  defp format_route_performance(performance_data) do
    %{
      crew_id: performance_data.crew_id,
      date_range: performance_data.date_range,
      average_efficiency: performance_data.average_efficiency,
      total_distance: performance_data.total_distance,
      total_drive_time: performance_data.total_drive_time,
      number_of_routes: performance_data.number_of_routes,
      best_route: performance_data.best_route,
      worst_route: performance_data.worst_route,
      improvement_trend: performance_data.improvement_trend
    }
  end

  defp format_territory_analytics(analytics) do
    %{
      territory: analytics.territory,
      date_range: analytics.date_range,
      average_route_efficiency: analytics.average_route_efficiency,
      total_distance_saved: analytics.total_distance_saved,
      time_saved_minutes: analytics.time_saved_minutes,
      fuel_cost_savings: analytics.fuel_cost_savings,
      carbon_footprint_reduction: analytics.carbon_footprint_reduction,
      optimization_success_rate: analytics.optimization_success_rate,
      top_performing_crews: analytics.top_performing_crews
    }
  end

  defp format_traffic_eta(eta_result) do
    %{
      crew_id: eta_result.crew_id,
      customer_address: eta_result.customer_address,
      appointment_time: eta_result.appointment_time,
      estimated_arrival: eta_result.estimated_arrival,
      arrival_window: eta_result.arrival_window,
      traffic_conditions: eta_result.traffic_conditions,
      route_alternatives: eta_result.route_alternatives,
      confidence_score: eta_result.confidence_score
    }
  end

  defp format_route_efficiency(efficiency_data) do
    %{
      territory: efficiency_data.territory,
      date: efficiency_data.date,
      overall_efficiency: efficiency_data.overall_efficiency,
      crew_efficiencies: efficiency_data.crew_efficiencies,
      optimization_impact: efficiency_data.optimization_impact,
      traffic_impact: efficiency_data.traffic_impact,
      recommendations: efficiency_data.recommendations
    }
  end

  defp format_optimization_alternatives(alternatives) do
    Enum.map(alternatives, fn alternative ->
      %{
        alternative_id: alternative.alternative_id,
        description: alternative.description,
        estimated_improvement: alternative.estimated_improvement,
        route_changes: alternative.route_changes,
        complexity: alternative.complexity,
        confidence_score: alternative.confidence_score
      }
    end)
  end

  defp format_updated_route(update_result) do
    %{
      crew_id: update_result.crew_id,
      date: update_result.date,
      updated_sequence: update_result.updated_sequence,
      efficiency_change: update_result.efficiency_change,
      distance_change: update_result.distance_change,
      time_change: update_result.time_change
    }
  end

  defp format_updated_eta(eta_result) do
    %{
      job_id: eta_result.job_id,
      new_eta: eta_result.new_eta,
      eta_window: eta_result.eta_window,
      confidence_score: eta_result.confidence_score,
      recalculation_reason: eta_result.recalculation_reason
    }
  end

  defp format_optimization_error(reason) do
    %{
      field: nil,
      message: format_error_message(reason),
      code: to_string(reason)
    }
  end

  defp format_update_error(reason) do
    %{
      field: nil,
      message: format_error_message(reason),
      code: to_string(reason)
    }
  end

  defp format_eta_error(reason) do
    %{
      field: nil,
      message: format_error_message(reason),
      code: to_string(reason)
    }
  end

  defp format_error_message(:no_route_data), do: "No route data available"
  defp format_error_message(:optimization_failed), do: "Route optimization failed"
  defp format_error_message(:invalid_sequence), do: "Invalid route sequence"
  defp format_error_message(:traffic_data_unavailable), do: "Traffic data unavailable"
  defp format_error_message(:crew_not_found), do: "Crew not found"
  defp format_error_message(_), do: "An error occurred processing the request"

  defp publish_route_optimized(optimization_result, territory) do
    Absinthe.Subscription.publish(
      MyAppWeb.Endpoint,
      optimization_result,
      territory_updates: territory
    )
  end

  defp publish_route_updated(update_result, territory) do
    Absinthe.Subscription.publish(
      MyAppWeb.Endpoint,
      update_result,
      territory_updates: territory
    )
  end

  defp publish_eta_updated(eta_result, territory) do
    Absinthe.Subscription.publish(
      MyAppWeb.Endpoint,
      eta_result,
      territory_updates: territory
    )
  end

  defp user_can_access_territory?(user, territory) do
    territory in (user.service_areas || [])
  end
end
