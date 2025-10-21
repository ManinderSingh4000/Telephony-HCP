import Config

# Runtime configuration for environment variables
if System.get_env("PHX_SERVER") do
  config :my_app, MyAppWeb.Endpoint, server: true
end

if config_env() == :prod do
  # Validate required environment variables
  required_env_vars = [
    "DATABASE_URL",
    "SECRET_KEY_BASE",
    "HCP_API_KEY",
    "MAPBOX_ACCESS_TOKEN",
    "QDRANT_URL",
    "OPENAI_API_KEY",
    "DSPY_SERVICE_URL"
  ]

  missing_vars = Enum.filter(required_env_vars, &is_nil(System.get_env(&1)))

  unless Enum.empty?(missing_vars) do
    raise """
    Missing required environment variables: #{Enum.join(missing_vars, ", ")}
    Please set all required environment variables for production.
    """
  end

  # Dynamic configuration based on environment
  config :my_app, MyApp.Repo,
    ssl: true,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "15")

  config :my_app, MyAppWeb.Endpoint,
    secret_key_base: System.get_env("SECRET_KEY_BASE"),
    url: [host: System.get_env("PHX_HOST"), port: 443, scheme: "https"]

  # Configure external services from environment
  config :my_app, :external_services,
    hcp_api: %{
      base_url: System.get_env("HCP_API_BASE_URL", "https://api.housecallpro.com/v1"),
      api_key: System.get_env("HCP_API_KEY"),
      timeout: String.to_integer(System.get_env("HCP_TIMEOUT", "45000"))
    },
    qdrant_api: %{
      base_url: System.get_env("QDRANT_URL"),
      api_key: System.get_env("QDRANT_API_KEY"),
      collection_name: System.get_env("QDRANT_COLLECTION", "booking_contexts_prod")
    },
    dspy_service: %{
      base_url: System.get_env("DSPY_SERVICE_URL"),
      timeout: String.to_integer(System.get_env("DSPY_TIMEOUT", "60000"))
    }

  # Configure ML settings
  config :my_app, :ml_config,
    dspy_confidence_threshold: String.to_float(System.get_env("DSPY_CONFIDENCE_THRESHOLD", "0.75")),
    enable_ml_training: System.get_env("ENABLE_ML_TRAINING", "true") == "true",
    model_cache_ttl_minutes: String.to_integer(System.get_env("MODEL_CACHE_TTL", "60"))
end
