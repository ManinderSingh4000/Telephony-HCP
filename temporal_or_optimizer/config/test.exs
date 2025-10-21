import Config

# Test database
config :my_app, MyApp.Repo,
  username: "postgres",
  password: "root",
  hostname: "localhost",
  database: "my_app_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: 10

# Test endpoint
config :my_app, MyAppWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "test-secret-key-base",
  server: false

# Disable Oban in tests
config :my_app, Oban, testing: :inline

# Mock external services for tests
config :my_app, :external_services,
  hcp_api: %{
    base_url: "http://localhost:4003",  # Test server
    api_key: "test-api-key",
    timeout: 5_000,
    retry_attempts: 1
  },
  mapbox_api: %{
    base_url: "http://localhost:4004",
    access_token: "test-mapbox-token",
    timeout: 5_000
  },
  qdrant_api: %{
    base_url: "http://localhost:4005",
    api_key: nil,
    collection_name: "test_contexts",
    timeout: 5_000
  },
  openai_api: %{
    api_key: "test-openai-key",
    model: "text-embedding-3-large",
    timeout: 5_000
  },
  dspy_service: %{
    base_url: "http://localhost:4006",
    timeout: 5_000,
    models_path: "/tmp/test_models"
  }

# Test ML configuration
config :my_app, :ml_config,
  dspy_confidence_threshold: 0.5,  # Very low for testing
  enable_ml_training: false,       # Disable training in tests
  training_batch_size: 5,
  model_cache_ttl_minutes: 1       # Short cache for tests

# Test logging
config :logger, level: :warning

# Fast hash rounds for tests
config :bcrypt_elixir, :log_rounds, 1
