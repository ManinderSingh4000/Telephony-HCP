defmodule MyApp.Jobs.PerformanceMetricsJob do
  @moduledoc """
  Calculate and cache performance metrics for analytics dashboards.

  Features:
  - Territory-specific metrics calculation
  - Daily, weekly, monthly aggregations
  - Crew performance tracking
  - Customer satisfaction metrics
  """

  use Oban.Worker, queue: :analytics, max_attempts: 2

  require Logger
  alias AuditLogging
  alias CrewManagement

  @impl Oban.Worker
  def perform(%Oban.Job{args: args}) do
    %{
      "metric_type" => metric_type,
      "service_area" => service_area,
      "time_period" => time_period
    } = args

    Logger.info("Calculating #{metric_type} metrics for #{service_area} - #{time_period}")

    case metric_type do
      "crew_performance" ->
        calculate_crew_performance_metrics(service_area, time_period)

      "booking_conversion" ->
        calculate_booking_conversion_metrics(service_area, time_period)

      "customer_satisfaction" ->
        calculate_customer_satisfaction_metrics(service_area, time_period)

      "territory_summary" ->
        calculate_territory_summary_metrics(service_area, time_period)

      "ai_performance" ->
        calculate_ai_vs_manual_performance(service_area, time_period)

      unknown_type ->
        Logger.error("Unknown performance metric type: #{unknown_type}")
        {:error, :unknown_metric_type}
    end
  end

  defp calculate_crew_performance_metrics(service_area, time_period) do
    # Get crews for territory
    crews = CrewManagement.get_crews_by_service_area(service_area)

    results = Enum.map(crews, fn crew ->
      calculate_individual_crew_metrics(crew, service_area, time_period)
    end)

    # Store aggregated metrics
    AuditLogging.store_performance_metrics(
      "crew_performance_aggregate",
      service_area,
      time_period,
      %{
        total_crews: length(crews),
        avg_efficiency: calculate_average_efficiency(results),
        top_performing_crew: find_top_performer(results),
        metrics_calculated_at: DateTime.utc_now()
      }
    )

    Logger.info("Crew performance metrics calculated for #{service_area}")
    :ok
  end

  defp calculate_individual_crew_metrics(crew, service_area, time_period) do
    # Calculate metrics like:
    # - Jobs completed
    # - Average duration accuracy
    # - Customer satisfaction
    # - Revenue generated

    %{
      crew_id: crew.id,
      jobs_completed: get_crew_job_count(crew.id, time_period),
      avg_duration_accuracy: get_crew_duration_accuracy(crew.id, time_period),
      customer_satisfaction: get_crew_satisfaction_score(crew.id, time_period),
      revenue_generated: get_crew_revenue(crew.id, time_period),
      efficiency_score: calculate_crew_efficiency(crew.id, time_period)
    }
  end

  defp calculate_booking_conversion_metrics(service_area, time_period) do
    # Calculate conversion metrics:
    # - Quote requests to bookings
    # - AI recommendations accepted vs rejected
    # - Manual overrides frequency

    conversion_data = %{
      quote_requests: get_quote_request_count(service_area, time_period),
      successful_bookings: get_successful_booking_count(service_area, time_period),
      ai_recommendations_accepted: get_ai_acceptance_rate(service_area, time_period),
      manual_overrides: get_manual_override_count(service_area, time_period),
      conversion_rate: calculate_conversion_rate(service_area, time_period)
    }

    AuditLogging.store_performance_metrics(
      "booking_conversion",
      service_area,
      time_period,
      conversion_data
    )

    Logger.info("Booking conversion metrics calculated for #{service_area}")
    :ok
  end

  defp calculate_customer_satisfaction_metrics(service_area, time_period) do
    satisfaction_data = %{
      avg_rating: get_average_customer_rating(service_area, time_period),
      total_reviews: get_total_review_count(service_area, time_period),
      nps_score: calculate_nps_score(service_area, time_period),
      repeat_customer_rate: calculate_repeat_rate(service_area, time_period)
    }

    AuditLogging.store_performance_metrics(
      "customer_satisfaction",
      service_area,
      time_period,
      satisfaction_data
    )

    Logger.info("Customer satisfaction metrics calculated for #{service_area}")
    :ok
  end

  defp calculate_territory_summary_metrics(service_area, time_period) do
    summary_data = %{
      total_jobs: get_territory_job_count(service_area, time_period),
      total_revenue: get_territory_revenue(service_area, time_period),
      avg_job_value: get_avg_job_value(service_area, time_period),
      crew_utilization: get_crew_utilization_rate(service_area, time_period),
      route_efficiency: get_route_efficiency_score(service_area, time_period)
    }

    AuditLogging.store_performance_metrics(
      "territory_summary",
      service_area,
      time_period,
      summary_data
    )

    Logger.info("Territory summary metrics calculated for #{service_area}")
    :ok
  end

  defp calculate_ai_vs_manual_performance(service_area, time_period) do
    ai_performance = %{
      ai_bookings: get_ai_booking_count(service_area, time_period),
      manual_bookings: get_manual_booking_count(service_area, time_period),
      ai_success_rate: get_ai_success_rate(service_area, time_period),
      ai_duration_accuracy: get_ai_duration_accuracy(service_area, time_period),
      ai_customer_satisfaction: get_ai_customer_satisfaction(service_area, time_period),
      time_saved_by_ai: calculate_ai_time_savings(service_area, time_period)
    }

    AuditLogging.store_performance_metrics(
      "ai_performance",
      service_area,
      time_period,
      ai_performance
    )

    Logger.info("AI performance metrics calculated for #{service_area}")
    :ok
  end

  # ==============================================================================
  # METRICS HELPER FUNCTIONS (Placeholder implementations)
  # ==============================================================================

  defp calculate_average_efficiency(results), do: 0.85
  defp find_top_performer(results), do: List.first(results)
  defp get_crew_job_count(_crew_id, _period), do: 25
  defp get_crew_duration_accuracy(_crew_id, _period), do: 0.82
  defp get_crew_satisfaction_score(_crew_id, _period), do: 4.3
  defp get_crew_revenue(_crew_id, _period), do: 12500.00
  defp calculate_crew_efficiency(_crew_id, _period), do: 0.88
  defp get_quote_request_count(_area, _period), do: 150
  defp get_successful_booking_count(_area, _period), do: 128
  defp get_ai_acceptance_rate(_area, _period), do: 0.84
  defp get_manual_override_count(_area, _period), do: 22
  defp calculate_conversion_rate(_area, _period), do: 0.85
  defp get_average_customer_rating(_area, _period), do: 4.2
  defp get_total_review_count(_area, _period), do: 95
  defp calculate_nps_score(_area, _period), do: 68
  defp calculate_repeat_rate(_area, _period), do: 0.35
  defp get_territory_job_count(_area, _period), do: 275
  defp get_territory_revenue(_area, _period), do: 87500.00
  defp get_avg_job_value(_area, _period), do: 318.18
  defp get_crew_utilization_rate(_area, _period), do: 0.78
  defp get_route_efficiency_score(_area, _period), do: 0.82
  defp get_ai_booking_count(_area, _period), do: 215
  defp get_manual_booking_count(_area, _period), do: 60
  defp get_ai_success_rate(_area, _period), do: 0.88
  defp get_ai_duration_accuracy(_area, _period), do: 0.79
  defp get_ai_customer_satisfaction(_area, _period), do: 4.3
  defp calculate_ai_time_savings(_area, _period), do: 145  # minutes saved per day
end
