defmodule MyApp.ObanConfig do
  @moduledoc """
  Oban configuration module for background job processing.
  Handles queue configuration, plugins, and job processing settings.
  """

  @doc """
  Returns the base Oban configuration for the application.
  """
  def config do
    [
      repo: MyApp.Repo,
      plugins: plugins(),
      queues: queues(),
      dispatch_cooldown: dispatch_cooldown(),
      shutdown_grace_period: shutdown_grace_period(),
      telemetry: telemetry()
    ]
  end

  @doc """
  Returns the plugin configuration based on environment.
  """
  def plugins do
    base_plugins = [
      {Oban.Plugins.Pruner, max_age: pruner_max_age()},
      {Oban.Plugins.Stager, interval: stager_interval()},
      {Oban.Plugins.Lifeline, rescue_after: lifeline_rescue_after()}
    ]

    # Add cron plugin only in production
    if Mix.env() == :prod do
      base_plugins ++ [{Oban.Plugins.Cron, crontab: cron_schedule()}]
    else
      base_plugins
    end
  end

  @doc """
  Returns the queue configuration based on environment.
  """
  def queues do
    case Mix.env() do
      :test -> [inline: 1]  # Inline processing for tests
      :dev -> development_queues()
      :prod -> production_queues()
      _ -> development_queues()
    end
  end

  @doc """
  Returns the dispatch cooldown period in milliseconds.
  """
  def dispatch_cooldown do
    case Mix.env() do
      :prod -> 100    # 100ms for production
      :dev -> 50      # 50ms for development
      :test -> 10     # 10ms for tests
      _ -> 50
    end
  end

  @doc """
  Returns the shutdown grace period in milliseconds.
  """
  def shutdown_grace_period do
    case Mix.env() do
      :prod -> 30_000   # 30 seconds for production
      :dev -> 10_000    # 10 seconds for development
      :test -> 1_000    # 1 second for tests
      _ -> 10_000
    end
  end

  @doc """
  Returns telemetry configuration for monitoring.
  """
  def telemetry do
    [
      events: [:job, :circuit_breaker],
      handler: &MyApp.Telemetry.handle_event/4
    ]
  end

  # Private functions

  defp development_queues do
    [
      booking_retries: 2,
      webhooks: 3,
      route_optimization: 1,
      ml_training: 1,
      reconciliation: 1,
      analytics: 1,
      cleanup: 1
    ]
  end

  defp production_queues do
    [
      booking_retries: 10,        # High priority for booking failures
      webhooks: 15,               # High capacity for webhook processing
      route_optimization: 5,      # Medium capacity for route optimization
      ml_training: 3,             # Lower capacity (resource intensive)
      reconciliation: 2,          # Low priority background sync
      analytics: 3,               # Metrics calculation
      cleanup: 1                  # Maintenance tasks
    ]
  end

  defp pruner_max_age do
    case Mix.env() do
      :prod -> 60 * 60 * 24 * 7    # 7 days for production
      :dev -> 60 * 60 * 24        # 1 day for development
      :test -> 60 * 60            # 1 hour for tests
      _ -> 60 * 60 * 24
    end
  end

  defp stager_interval do
    case Mix.env() do
      :prod -> :timer.seconds(5)   # 5 seconds for production
      :dev -> :timer.seconds(10) # 10 seconds for development
      :test -> :timer.seconds(1) # 1 second for tests
      _ -> :timer.seconds(10)
    end
  end

  defp lifeline_rescue_after do
    case Mix.env() do
      :prod -> :timer.minutes(30)  # 30 minutes for production
      :dev -> :timer.minutes(10)   # 10 minutes for development
      :test -> :timer.minutes(1)   # 1 minute for tests
      _ -> :timer.minutes(10)
    end
  end

  defp cron_schedule do
    [
      # Daily HCP reconciliation at 2 AM
      {"0 2 * * *", MyApp.Jobs.HCPReconciliationJob, args: %{service_area: "all"}},

      # Route optimization for Texas at 6 AM (earlier due to fewer crews)
      {"0 6 * * MON-FRI", MyApp.Jobs.RouteOptimizationJob, args: %{service_area: "texas", date: "today"}},

      # Route optimization for California at 6:05 AM (5 minutes after Texas)
      {"5 6 * * MON-FRI", MyApp.Jobs.RouteOptimizationJob, args: %{service_area: "california", date: "today"}},

      # Performance metrics every 2 hours during business hours
      {"0 */2 8-18 * * MON-FRI", MyApp.Jobs.PerformanceMetricsJob, args: %{metric_type: "crew_performance", service_area: "texas", time_period: "hourly"}},
      {"15 */2 8-18 * * MON-FRI", MyApp.Jobs.PerformanceMetricsJob, args: %{metric_type: "crew_performance", service_area: "california", time_period: "hourly"}},

      # Daily cleanup at 1 AM
      {"0 1 * * *", MyApp.Jobs.CleanupJob, args: %{cleanup_type: "daily"}},

      # Weekly cleanup on Sunday at 3 AM
      {"0 3 * * SUN", MyApp.Jobs.CleanupJob, args: %{cleanup_type: "weekly"}},

      # DSPy model validation twice daily during business hours
      {"0 10,16 * * MON-FRI", MyApp.Jobs.DSPyRetrainingJob, args: %{action: "validate_model_performance", service_area: "texas"}},
      {"5 10,16 * * MON-FRI", MyApp.Jobs.DSPyRetrainingJob, args: %{action: "validate_model_performance", service_area: "california"}}
    ]
  end
end
