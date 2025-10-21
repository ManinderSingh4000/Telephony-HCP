import Config

# Development database
config :my_app, MyApp.Repo,
  username: "postgres",
  password: "root",
  hostname: "localhost",
  database: "my_app_dev",
  stacktrace: true,
  show_sensitive_data_on_connection_error: true,
  pool_size: 10

# Development endpoint
config :my_app, MyAppWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4000],
  check_origin: false,
  code_reloader: true,
  debug_errors: true,
  secret_key_base: "dev-secret-key-base-replace-in-production",
  watchers: [
    esbuild: {Esbuild, :install_and_run, [:my_app, ~w(--sourcemap=inline --watch)]},
    tailwind: {Tailwind, :install_and_run, [:my_app, ~w(--watch)]}
  ]

# Development external services (using test/local endpoints)
config :my_app, :external_services,
  hcp_api: %{
    base_url: "https://api.housecallpro.com/v1",
    api_key: System.get_env("HCP_API_KEY_DEV") || "dev-api-key",
    timeout: 30_000,
    retry_attempts: 2
  },
  mapbox_api: %{
    base_url: "https://api.mapbox.com",
    access_token: System.get_env("MAPBOX_TOKEN_DEV") || "pk.dev-token",
    timeout: 10_000
  },
  qdrant_api: %{
    base_url: System.get_env("QDRANT_URL") || "http://localhost:6333",
    api_key: System.get_env("QDRANT_API_KEY") || nil,
    collection_name: "booking_contexts_dev",
    timeout: 15_000
  },
  openai_api: %{
    api_key: System.get_env("OPENAI_API_KEY") || "dev-openai-key",
    model: "text-embedding-3-large",
    timeout: 20_000
  },
  dspy_service: %{
    base_url: System.get_env("DSPY_URL") || "http://localhost:8080",
    timeout: 30_000,
    models_path: "/tmp/dspy_models"
  }

# Development DSPy and ML configuration
config :my_app, :ml_config,
  dspy_confidence_threshold: 0.70,  # Lower threshold for dev
  enable_ml_training: true,
  training_batch_size: 10,          # Smaller batches for dev
  model_cache_ttl_minutes: 15       # Shorter cache for dev

# Development logging
config :logger, :console,
  level: :debug,
  format: "[$level] $time $metadata $message\n",
  metadata: [:request_id, :user_id, :service_area, :function]

# Enable GraphQL playground in development
config :my_app, MyAppWeb.GraphQL.Schema,
  enable_playground: true,
  playground_path: "/graphql"

# Enable live dashboard
config :my_app, MyAppWeb.Endpoint,
  live_dashboard: [
    metrics: MyAppWeb.Telemetry,
    additional_pages: [
      oban: {Oban.Web, node: node()}
    ]
  ]

# Development Oban configuration (fewer workers)
config :my_app, Oban,
  queues: [
    booking_retries: 2,
    webhooks: 3,
    route_optimization: 1,
    ml_training: 1,
    reconciliation: 1,
    analytics: 1,
    cleanup: 1
  ],
  plugins: [
    {Oban.Plugins.Pruner, max_age: 60 * 60 * 24},  # Keep jobs for 1 day
    {Oban.Plugins.Cron, crontab: [
      # Simplified cron for development
      {"*/30 * * * *", MyApp.Jobs.CleanupJob, args: %{cleanup_type: "expired_reservations"}}
    ]}
  ]
