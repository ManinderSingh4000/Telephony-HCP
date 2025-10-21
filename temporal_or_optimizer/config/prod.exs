import Config

# Production database configuration
config :my_app, MyApp.Repo,
  url: System.get_env("DATABASE_URL"),
  pool_size: String.to_integer(System.get_env("POOL_SIZE") || "15"),
  ssl: true,
  ssl_opts: [
    verify: :verify_peer,
    cacerts: :public_key.cacert_get(),
    server_name_indication: String.to_charlist(System.get_env("DB_HOSTNAME")),
    customize_hostname_check: [
      match_fun: :public_key.pkix_verify_hostname_match_fun(:https)
    ]
  ]

# Production endpoint configuration
config :my_app, MyAppWeb.Endpoint,
  server: true,
  url: [host: System.get_env("PHX_HOST"), port: 80],
  http: [
    ip: {0, 0, 0, 0},
    port: String.to_integer(System.get_env("PORT") || "4000"),
    transport_options: [socket_opts: [:inet6]]
  ],
  secret_key_base: System.get_env("SECRET_KEY_BASE"),
  check_origin: [
    System.get_env("PHX_HOST"),
    "https://#{System.get_env("PHX_HOST")}",
    "https://app.#{System.get_env("PHX_HOST")}"
  ]

# Production external services
config :my_app, :external_services,
  hcp_api: %{
    base_url: "https://api.housecallpro.com/v1",
    api_key: System.get_env("HCP_API_KEY"),
    timeout: 45_000,           # Longer timeout for production
    retry_attempts: 3,
    rate_limit: %{
      requests_per_minute: 100,
      burst_limit: 20
    }
  },
  mapbox_api: %{
    base_url: "https://api.mapbox.com",
    access_token: System.get_env("MAPBOX_ACCESS_TOKEN"),
    timeout: 15_000,
    rate_limit: %{
      requests_per_minute: 600,
      burst_limit: 50
    }
  },
  qdrant_api: %{
    base_url: System.get_env("QDRANT_URL"),
    api_key: System.get_env("QDRANT_API_KEY"),
    collection_name: "booking_contexts_prod",
    timeout: 20_000,
    connection_pool: %{
      size: 10,
      max_overflow: 5
    }
  },
  openai_api: %{
    api_key: System.get_env("OPENAI_API_KEY"),
    model: "text-embedding-3-large",
    timeout: 30_000,
    rate_limit: %{
      requests_per_minute: 3000,
      tokens_per_minute: 1_000_000
    }
  },
  dspy_service: %{
    base_url: System.get_env("DSPY_SERVICE_URL"),
    timeout: 60_000,           # Longer timeout for ML operations
    models_path: "/app/ml_models",
    connection_pool: %{
      size: 5,
      max_overflow: 2
    }
  }

# Production ML configuration
config :my_app, :ml_config,
  dspy_confidence_threshold: 0.75,
  enable_ml_training: true,
  training_batch_size: 50,
  model_cache_ttl_minutes: 60,
  auto_retrain_threshold: 20,    # Retrain after 20 new completions
  model_validation_threshold: %{
    crew_accuracy: 0.75,
    duration_accuracy: 0.70
  }

# Production Oban configuration
config :my_app, Oban,
  queues: [
    booking_retries: 10,        # High priority for booking failures
    webhooks: 15,               # High capacity for webhook processing
    route_optimization: 5,      # Medium capacity for route optimization
    ml_training: 3,             # Lower capacity (resource intensive)
    reconciliation: 2,          # Low priority background sync
    analytics: 3,               # Metrics calculation
    cleanup: 1                  # Maintenance tasks
  ],
  plugins: [
    {Oban.Plugins.Pruner, max_age: 60 * 60 * 24 * 7}, # Keep jobs for 7 days
    {Oban.Plugins.Cron, crontab: [
      # Production cron schedule
      {"0 2 * * *", MyApp.Jobs.HCPReconciliationJob, args: %{service_area: "all"}},
      {"0 6 * * MON-FRI", MyApp.Jobs.RouteOptimizationJob, args: %{service_area: "texas", date: "today"}},
      {"5 6 * * MON-FRI", MyApp.Jobs.RouteOptimizationJob, args: %{service_area: "california", date: "today"}},
      {"0 */2 8-18 * * MON-FRI", MyApp.Jobs.PerformanceMetricsJob, args: %{metric_type: "crew_performance", service_area: "texas", time_period: "hourly"}},
      {"15 */2 8-18 * * MON-FRI", MyApp.Jobs.PerformanceMetricsJob, args: %{metric_type: "crew_performance", service_area: "california", time_period: "hourly"}},
      {"0 1 * * *", MyApp.Jobs.CleanupJob, args: %{cleanup_type: "daily"}},
      {"0 3 * * SUN", MyApp.Jobs.CleanupJob, args: %{cleanup_type: "weekly"}},
      {"0 10,16 * * MON-FRI", MyApp.Jobs.DSPyRetrainingJob, args: %{action: "validate_model_performance", service_area: "texas"}},
      {"5 10,16 * * MON-FRI", MyApp.Jobs.DSPyRetrainingJob, args: %{action: "validate_model_performance", service_area: "california"}}
    ]},
    {Oban.Plugins.Lifeline, rescue_after: :timer.minutes(30)},
    {Oban.Plugins.Stager, interval: :timer.seconds(5)}
  ],
  dispatch_cooldown: 100

# Production logging
config :logger,
  level: :info,
  backends: [:console, {LoggerFileBackend, :info}]

config :logger, :console,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id, :user_id, :service_area, :crew_id]

config :logger, :info,
  path: "/app/logs/info.log",
  level: :info,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id, :user_id, :service_area]

# Disable GraphQL playground in production
config :my_app, MyAppWeb.GraphQL.Schema,
  enable_playground: false

# Production SSL configuration
config :my_app, MyAppWeb.Endpoint,
  force_ssl: [rewrite_on: [:x_forwarded_proto]],
  url: [scheme: "https", port: 443]
