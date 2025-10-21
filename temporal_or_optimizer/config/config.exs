import Config

# Application configuration
config :my_app,
  namespace: MyApp,
  ecto_repos: [MyApp.Repo],
  generators: [binary_id: true]

# Database configuration
config :my_app, MyApp.Repo,
  migration_primary_key: [name: :id, type: :binary_id],
  migration_timestamps: [type: :utc_datetime]

# Oban job processing configuration
config :my_app, Oban,
  repo: MyApp.Repo,
  plugins: [
    {Oban.Plugins.Cron,
     crontab: [
       {"0 2 * * *", MyApp.Jobs.DSPyRetrainingJob},
       {"0 3 * * *", MyApp.Jobs.PerformanceMetricsJob},
       {"0 4 * * *", MyApp.Jobs.HCPReconciliationJob}
     ]},
    Oban.Plugins.Pruner,
    Oban.Plugins.Lifeline
  ],
  queues: [
    default: 10,
    bookings: 20,
    webhooks: 15,
    ml_processing: 5,
    route_optimization: 3
  ],
  testing: :inline

# Phoenix Endpoint configuration
config :my_app, MyAppWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Phoenix.Endpoint.Cowboy2Adapter,
  render_errors: [
    formats: [html: MyAppWeb.ErrorHTML, json: MyAppWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: MyApp.PubSub,
  live_view: [signing_salt: "your-secret-salt"]

# Phoenix PubSub configuration
config :my_app, MyApp.PubSub,
  name: MyApp.PubSub,
  adapter: Phoenix.PubSub.PG2

# Logger configuration
config :logger, :console,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id, :user_id, :service_area]

# GraphQL Absinthe configuration
config :my_app, MyAppWeb.GraphQL.Schema,
  context: MyAppWeb.GraphQL.Context,
  schema_mod: MyAppWeb.GraphQL.Schema

# FunWithFlags feature flag configuration
config :fun_with_flags, :cache,
  enabled: true,
  ttl: 60  # 1 minute cache

config :fun_with_flags, :persistence,
  adapter: FunWithFlags.Store.Persistent.Ecto,
  repo: MyApp.Repo,
  ecto_table_name: "feature_flags"

# Territory-specific configuration
config :my_app, :territories,
  texas: %{
    name: "The Woodlands, Texas",
    max_crews: 3,
    max_daily_jobs: 12,
    timezone: "America/Chicago",
    traffic_multiplier: 1.2,
    default_eta_window_minutes: 35,
    service_radius_miles: 25,
    business_hours: %{
      monday: {8, 17},      # 8 AM - 5 PM
      tuesday: {8, 17},
      wednesday: {8, 17},
      thursday: {8, 17},
      friday: {8, 17},
      saturday: {9, 15},    # 9 AM - 3 PM
      sunday: :closed
    }
  },
  california: %{
    name: "Orange County, California",
    max_crews: 9,
    max_daily_jobs: 30,
    timezone: "America/Los_Angeles",
    traffic_multiplier: 1.5,
    default_eta_window_minutes: 52,
    service_radius_miles: 20,
    business_hours: %{
      monday: {8, 18},      # 8 AM - 6 PM (longer due to demand)
      tuesday: {8, 18},
      wednesday: {8, 18},
      thursday: {8, 18},
      friday: {8, 18},
      saturday: {9, 16},    # 9 AM - 4 PM
      sunday: :closed
    }
  }

# Import environment-specific configuration
import_config "#{config_env()}.exs"
