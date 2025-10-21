defmodule MyApp.Jobs.RouteOptimizationJob do
  @moduledoc """
  Background route optimization for territory-specific crew scheduling.

  Features:
  - Territory isolation (TX vs CA separate optimization)
  - Traffic-aware scheduling
  - OR-Tools integration with fallback
  - Performance learning integration
  """

  use Oban.Worker, queue: :route_optimization, max_attempts: 2

  require Logger
  alias RouteOptimization
  alias CrewManagement
  alias AuditLogging

  @impl Oban.Worker
  def perform(%Oban.Job{args: args}) do
    %{
      "service_area" => service_area,
      "date" => date_string,
      "force_recalculation" => force_recalc
    } = args

    service_date = Date.from_iso8601!(date_string)

    Logger.info("Starting route optimization for #{service_area} on #{service_date}")

    case RouteOptimization.optimize_territory_routes(service_area, service_date, force: force_recalc) do
      {:ok, optimization_result} ->
        # Store results and notify stakeholders
        store_optimization_results(service_area, service_date, optimization_result)
        notify_optimization_complete(service_area, service_date, optimization_result)

        Logger.info("Route optimization completed successfully for #{service_area}")
        :ok

      {:error, reason} ->
        Logger.error("Route optimization failed for #{service_area}: #{inspect(reason)}")

        # Store failure for analysis
        AuditLogging.log_event(
          "route_optimization_failed",
          "route",
          "#{service_area}_#{service_date}",
          %{error: reason, date: service_date},
          "route_optimization_job"
        )

        {:error, reason}
    end
  end

  defp store_optimization_results(service_area, service_date, results) do
    AuditLogging.log_event(
      "route_optimization_completed",
      "route",
      "#{service_area}_#{service_date}",
      %{
        crews_optimized: length(results.crew_routes),
        total_travel_time: results.total_travel_time_minutes,
        efficiency_improvement: results.efficiency_improvement_percent,
        optimization_method: results.method
      },
      "route_optimization_job"
    )
  end

  defp notify_optimization_complete(service_area, service_date, results) do
    Phoenix.PubSub.broadcast(
      MyApp.PubSub,
      "route_optimization",
      {:optimization_complete, %{
        service_area: service_area,
        date: service_date,
        results: results
      }}
    )
  end
end
