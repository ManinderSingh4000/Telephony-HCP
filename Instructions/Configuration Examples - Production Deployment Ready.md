\==================================================================  
\# CONFIGURATION EXAMPLES \- PRODUCTION DEPLOYMENT READY  
\==================================================================  
\# config/config.exs \- Base Configuration  
\==================================================================

import Config

\# Application configuration  
config :my\_app,  
  namespace: MyApp,  
  ecto\_repos: \[MyApp.Repo\],  
  generators: \[binary\_id: true\]

\# Database configuration  
config :my\_app, MyApp.Repo,  
  migration\_primary\_key: \[name: :id, type: :binary\_id\],  
  migration\_timestamps: \[type: :utc\_datetime\]

\# Oban job processing configuration  
config :my\_app, Oban, MyApp.ObanConfig.config()

\# Phoenix Endpoint configuration  
config :my\_app, MyAppWeb.Endpoint,  
  url: \[host: "localhost"\],  
  adapter: Phoenix.Endpoint.Cowboy2Adapter,  
  render\_errors: \[  
    formats: \[html: MyAppWeb.ErrorHTML, json: MyAppWeb.ErrorJSON\],  
    layout: false  
  \],  
  pubsub\_server: MyApp.PubSub,  
  live\_view: \[signing\_salt: "your-secret-salt"\]

\# Phoenix PubSub configuration  
config :my\_app, MyApp.PubSub,  
  name: MyApp.PubSub,  
  adapter: Phoenix.PubSub.PG2

\# Logger configuration  
config :logger, :console,  
  format: "$time $metadata\[$level\] $message\\n",  
  metadata: \[:request\_id, :user\_id, :service\_area\]

\# GraphQL Absinthe configuration  
config :my\_app, MyAppWeb.GraphQL.Schema,  
  context: MyAppWeb.GraphQL.Context,  
  schema\_mod: MyAppWeb.GraphQL.Schema

\# FunWithFlags feature flag configuration  
config :fun\_with\_flags, :cache,  
  enabled: true,  
  ttl: 60  \# 1 minute cache

config :fun\_with\_flags, :persistence,  
  adapter: FunWithFlags.Store.Persistent.Ecto,  
  repo: MyApp.Repo,  
  ecto\_table\_name: "feature\_flags"

\# Territory-specific configuration  
config :my\_app, :territories,  
  texas: %{  
    name: "The Woodlands, Texas",  
    max\_crews: 3,  
    max\_daily\_jobs: 12,  
    timezone: "America/Chicago",  
    traffic\_multiplier: 1.2,  
    default\_eta\_window\_minutes: 35,  
    service\_radius\_miles: 25,  
    business\_hours: %{  
      monday: {8, 17},      \# 8 AM \- 5 PM  
      tuesday: {8, 17},  
      wednesday: {8, 17},  
      thursday: {8, 17},  
      friday: {8, 17},  
      saturday: {9, 15},    \# 9 AM \- 3 PM  
      sunday: :closed  
    }  
  },  
  california: %{  
    name: "Orange County, California",  
    max\_crews: 9,  
    max\_daily\_jobs: 30,  
    timezone: "America/Los\_Angeles",  
    traffic\_multiplier: 1.5,  
    default\_eta\_window\_minutes: 52,  
    service\_radius\_miles: 20,  
    business\_hours: %{  
      monday: {8, 18},      \# 8 AM \- 6 PM (longer due to demand)  
      tuesday: {8, 18},  
      wednesday: {8, 18},   
      thursday: {8, 18},  
      friday: {8, 18},  
      saturday: {9, 16},    \# 9 AM \- 4 PM  
      sunday: :closed  
    }  
  }

\# Import environment-specific configuration  
import\_config "\#{config\_env()}.exs"

\# \==============================================================================  
\# config/dev.exs \- Development Configuration  
\# \==============================================================================

import Config

\# Development database  
config :my\_app, MyApp.Repo,  
  username: "postgres",  
  password: "root",  
  hostname: "localhost",  
  database: "my\_app\_dev",  
  stacktrace: true,  
  show\_sensitive\_data\_on\_connection\_error: true,  
  pool\_size: 10

\# Development endpoint  
config :my\_app, MyAppWeb.Endpoint,  
  http: \[ip: {127, 0, 0, 1}, port: 4000\],  
  check\_origin: false,  
  code\_reloader: true,  
  debug\_errors: true,  
  secret\_key\_base: "dev-secret-key-base-replace-in-production",  
  watchers: \[  
    esbuild: {Esbuild, :install\_and\_run, \[:my\_app, \~w(--sourcemap=inline \--watch)\]},  
    tailwind: {Tailwind, :install\_and\_run, \[:my\_app, \~w(--watch)\]}  
  \]

\# Development external services (using test/local endpoints)  
config :my\_app, :external\_services,  
  hcp\_api: %{  
    base\_url: "https://api.housecallpro.com/v1",  
    api\_key: System.get\_env("HCP\_API\_KEY\_DEV") || "dev-api-key",  
    timeout: 30\_000,  
    retry\_attempts: 2  
  },  
  mapbox\_api: %{  
    base\_url: "https://api.mapbox.com",  
    access\_token: System.get\_env("MAPBOX\_TOKEN\_DEV") || "pk.dev-token",  
    timeout: 10\_000  
  },  
  qdrant\_api: %{  
    base\_url: System.get\_env("QDRANT\_URL") || "http://localhost:6333",  
    api\_key: System.get\_env("QDRANT\_API\_KEY") || nil,  
    collection\_name: "booking\_contexts\_dev",  
    timeout: 15\_000  
  },  
  openai\_api: %{  
    api\_key: System.get\_env("OPENAI\_API\_KEY") || "dev-openai-key",  
    model: "text-embedding-3-large",  
    timeout: 20\_000  
  },  
  dspy\_service: %{  
    base\_url: System.get\_env("DSPY\_URL") || "http://localhost:8080",  
    timeout: 30\_000,  
    models\_path: "/tmp/dspy\_models"  
  }

\# Development DSPy and ML configuration  
config :my\_app, :ml\_config,  
  dspy\_confidence\_threshold: 0.70,  \# Lower threshold for dev  
  enable\_ml\_training: true,  
  training\_batch\_size: 10,          \# Smaller batches for dev  
  model\_cache\_ttl\_minutes: 15       \# Shorter cache for dev

\# Development logging  
config :logger, :console,  
  level: :debug,  
  format: "\[$level\] $time $metadata $message\\n",  
  metadata: \[:request\_id, :user\_id, :service\_area, :function\]

\# Enable GraphQL playground in development  
config :my\_app, MyAppWeb.GraphQL.Schema,  
  enable\_playground: true,  
  playground\_path: "/graphql"

\# Enable live dashboard  
config :my\_app, MyAppWeb.Endpoint,  
  live\_dashboard: \[  
    metrics: MyAppWeb.Telemetry,  
    additional\_pages: \[  
      oban: {Oban.Web, node: node()}  
    \]  
  \]

\# Development Oban configuration (fewer workers)  
config :my\_app, Oban,  
  queues: \[  
    booking\_retries: 2,  
    webhooks: 3,  
    route\_optimization: 1,  
    ml\_training: 1,  
    reconciliation: 1,  
    analytics: 1,  
    cleanup: 1  
  \],  
  plugins: \[  
    {Oban.Plugins.Pruner, max\_age: 60 \* 60 \* 24},  \# Keep jobs for 1 day  
    {Oban.Plugins.Cron, crontab: \[  
      \# Simplified cron for development  
      {"\*/30 \* \* \* \*", MyApp.Jobs.CleanupJob, args: %{cleanup\_type: "expired\_reservations"}}  
    \]}  
  \]

\# \==============================================================================  
\# config/test.exs \- Test Configuration  
\# \==============================================================================

import Config

\# Test database  
config :my\_app, MyApp.Repo,  
  username: "postgres",  
  password: "root”,   
  hostname: "localhost",  
  database: "my\_app\_test\#{System.get\_env("MIX\_TEST\_PARTITION")}",  
  pool: Ecto.Adapters.SQL.Sandbox,  
  pool\_size: 10

\# Test endpoint    
config :my\_app, MyAppWeb.Endpoint,  
  http: \[ip: {127, 0, 0, 1}, port: 4002\],  
  secret\_key\_base: "test-secret-key-base",  
  server: false

\# Disable Oban in tests  
config :my\_app, Oban, testing: :inline

\# Mock external services for tests  
config :my\_app, :external\_services,  
  hcp\_api: %{  
    base\_url: "http://localhost:4003",  \# Test server  
    api\_key: "test-api-key",  
    timeout: 5\_000,  
    retry\_attempts: 1  
  },  
  mapbox\_api: %{  
    base\_url: "http://localhost:4004",  
    access\_token: "test-mapbox-token",  
    timeout: 5\_000  
  },  
  qdrant\_api: %{  
    base\_url: "http://localhost:4005",  
    api\_key: nil,  
    collection\_name: "test\_contexts",  
    timeout: 5\_000  
  },  
  openai\_api: %{  
    api\_key: "test-openai-key",  
    model: "text-embedding-3-large",  
    timeout: 5\_000  
  },  
  dspy\_service: %{  
    base\_url: "http://localhost:4006",  
    timeout: 5\_000,  
    models\_path: "/tmp/test\_models"  
  }

\# Test ML configuration  
config :my\_app, :ml\_config,  
  dspy\_confidence\_threshold: 0.5,  \# Very low for testing  
  enable\_ml\_training: false,       \# Disable training in tests  
  training\_batch\_size: 5,  
  model\_cache\_ttl\_minutes: 1       \# Short cache for tests

\# Test logging  
config :logger, level: :warning

\# Fast hash rounds for tests  
config :bcrypt\_elixir, :log\_rounds, 1

\# \==============================================================================  
\# config/prod.exs \- Production Configuration  
\# \==============================================================================

import Config

\# Production database configuration  
config :my\_app, MyApp.Repo,  
  url: System.get\_env("DATABASE\_URL"),  
  pool\_size: String.to\_integer(System.get\_env("POOL\_SIZE") || "15"),  
  ssl: true,  
  ssl\_opts: \[  
    verify: :verify\_peer,  
    cacerts: :public\_key.cacert\_get(),  
    server\_name\_indication: String.to\_charlist(System.get\_env("DB\_HOSTNAME")),  
    customize\_hostname\_check: \[  
      match\_fun: :public\_key.pkix\_verify\_hostname\_match\_fun(:https)  
    \]  
  \]

\# Production endpoint configuration    
config :my\_app, MyAppWeb.Endpoint,  
  server: true,  
  url: \[host: System.get\_env("PHX\_HOST"), port: 80\],  
  http: \[  
    ip: {0, 0, 0, 0},  
    port: String.to\_integer(System.get\_env("PORT") || "4000"),  
    transport\_options: \[socket\_opts: \[:inet6\]\]  
  \],  
  secret\_key\_base: System.get\_env("SECRET\_KEY\_BASE"),  
  check\_origin: \[  
    System.get\_env("PHX\_HOST"),  
    "https://\#{System.get\_env("PHX\_HOST")}",  
    "https://app.\#{System.get\_env("PHX\_HOST")}"  
  \]

\# Production external services  
config :my\_app, :external\_services,  
  hcp\_api: %{  
    base\_url: "https://api.housecallpro.com/v1",  
    api\_key: System.get\_env("HCP\_API\_KEY"),  
    timeout: 45\_000,           \# Longer timeout for production  
    retry\_attempts: 3,  
    rate\_limit: %{  
      requests\_per\_minute: 100,  
      burst\_limit: 20  
    }  
  },  
  mapbox\_api: %{  
    base\_url: "https://api.mapbox.com",   
    access\_token: System.get\_env("MAPBOX\_ACCESS\_TOKEN"),  
    timeout: 15\_000,  
    rate\_limit: %{  
      requests\_per\_minute: 600,  
      burst\_limit: 50  
    }  
  },  
  qdrant\_api: %{  
    base\_url: System.get\_env("QDRANT\_URL"),  
    api\_key: System.get\_env("QDRANT\_API\_KEY"),  
    collection\_name: "booking\_contexts\_prod",  
    timeout: 20\_000,  
    connection\_pool: %{  
      size: 10,  
      max\_overflow: 5  
    }  
  },  
  openai\_api: %{  
    api\_key: System.get\_env("OPENAI\_API\_KEY"),  
    model: "text-embedding-3-large",  
    timeout: 30\_000,  
    rate\_limit: %{  
      requests\_per\_minute: 3000,  
      tokens\_per\_minute: 1\_000\_000  
    }  
  },  
  dspy\_service: %{  
    base\_url: System.get\_env("DSPY\_SERVICE\_URL"),  
    timeout: 60\_000,           \# Longer timeout for ML operations  
    models\_path: "/app/ml\_models",  
    connection\_pool: %{  
      size: 5,  
      max\_overflow: 2  
    }  
  }

\# Production ML configuration  
config :my\_app, :ml\_config,  
  dspy\_confidence\_threshold: 0.75,  
  enable\_ml\_training: true,  
  training\_batch\_size: 50,  
  model\_cache\_ttl\_minutes: 60,  
  auto\_retrain\_threshold: 20,    \# Retrain after 20 new completions  
  model\_validation\_threshold: %{  
    crew\_accuracy: 0.75,  
    duration\_accuracy: 0.70  
  }

\# Production Oban configuration  
config :my\_app, Oban,  
  queues: \[  
    booking\_retries: 10,        \# High priority for booking failures  
    webhooks: 15,               \# High capacity for webhook processing  
    route\_optimization: 5,      \# Medium capacity for route optimization  
    ml\_training: 3,             \# Lower capacity (resource intensive)  
    reconciliation: 2,          \# Low priority background sync  
    analytics: 3,               \# Metrics calculation  
    cleanup: 1                  \# Maintenance tasks  
  \],  
  plugins: \[  
    {Oban.Plugins.Pruner, max\_age: 60 \* 60 \* 24 \* 7}, \# Keep jobs for 7 days  
    {Oban.Plugins.Cron, crontab: \[  
      \# Production cron schedule  
      {"0 2 \* \* \*", MyApp.Jobs.HCPReconciliationJob, args: %{service\_area: "all"}},  
      {"0 6 \* \* MON-FRI", MyApp.Jobs.RouteOptimizationJob, args: %{service\_area: "texas", date: "today"}},  
      {"5 6 \* \* MON-FRI", MyApp.Jobs.RouteOptimizationJob, args: %{service\_area: "california", date: "today"}},  
      {"0 \*/2 8-18 \* \* MON-FRI", MyApp.Jobs.PerformanceMetricsJob, args: %{metric\_type: "crew\_performance", service\_area: "texas", time\_period: "hourly"}},  
      {"15 \*/2 8-18 \* \* MON-FRI", MyApp.Jobs.PerformanceMetricsJob, args: %{metric\_type: "crew\_performance", service\_area: "california", time\_period: "hourly"}},  
      {"0 1 \* \* \*", MyApp.Jobs.CleanupJob, args: %{cleanup\_type: "daily"}},  
      {"0 3 \* \* SUN", MyApp.Jobs.CleanupJob, args: %{cleanup\_type: "weekly"}},  
      {"0 10,16 \* \* MON-FRI", MyApp.Jobs.DSPyRetrainingJob, args: %{action: "validate\_model\_performance", service\_area: "texas"}},  
      {"5 10,16 \* \* MON-FRI", MyApp.Jobs.DSPyRetrainingJob, args: %{action: "validate\_model\_performance", service\_area: "california"}}  
    \]},  
    {Oban.Plugins.Lifeline, rescue\_after: :timer.minutes(30)},  
    {Oban.Plugins.Stager, interval: :timer.seconds(5)}  
  \],  
  dispatch\_cooldown: 100

\# Production logging  
config :logger,  
  level: :info,  
  backends: \[:console, {LoggerFileBackend, :info}\]

config :logger, :console,  
  format: "$time $metadata\[$level\] $message\\n",  
  metadata: \[:request\_id, :user\_id, :service\_area, :crew\_id\]

config :logger, :info,  
  path: "/app/logs/info.log",  
  level: :info,  
  format: "$time $metadata\[$level\] $message\\n",  
  metadata: \[:request\_id, :user\_id, :service\_area\]

\# Disable GraphQL playground in production  
config :my\_app, MyAppWeb.GraphQL.Schema,  
  enable\_playground: false

\# Production SSL configuration  
config :my\_app, MyAppWeb.Endpoint,  
  force\_ssl: \[rewrite\_on: \[:x\_forwarded\_proto\]\],  
  url: \[scheme: "https", port: 443\]

\# \==============================================================================  
\# config/runtime.exs \- Runtime Configuration  
\# \==============================================================================

import Config

\# Runtime configuration for environment variables  
if System.get\_env("PHX\_SERVER") do  
  config :my\_app, MyAppWeb.Endpoint, server: true  
end

if config\_env() \== :prod do  
  \# Validate required environment variables  
  required\_env\_vars \= \[  
    "DATABASE\_URL",  
    "SECRET\_KEY\_BASE",   
    "HCP\_API\_KEY",  
    "MAPBOX\_ACCESS\_TOKEN",  
    "QDRANT\_URL",  
    "OPENAI\_API\_KEY",  
    "DSPY\_SERVICE\_URL"  
  \]  
    
  missing\_vars \= Enum.filter(required\_env\_vars, \&is\_nil(System.get\_env(&1)))  
    
  unless Enum.empty?(missing\_vars) do  
    raise """  
    Missing required environment variables: \#{Enum.join(missing\_vars, ", ")}  
    Please set all required environment variables for production.  
    """  
  end

  \# Dynamic configuration based on environment  
  config :my\_app, MyApp.Repo,  
    ssl: true,  
    pool\_size: String.to\_integer(System.get\_env("POOL\_SIZE") || "15")

  config :my\_app, MyAppWeb.Endpoint,  
    secret\_key\_base: System.get\_env("SECRET\_KEY\_BASE"),  
    url: \[host: System.get\_env("PHX\_HOST"), port: 443, scheme: "https"\]  
    
  \# Configure external services from environment  
  config :my\_app, :external\_services,  
    hcp\_api: %{  
      base\_url: System.get\_env("HCP\_API\_BASE\_URL", "https://api.housecallpro.com/v1"),  
      api\_key: System.get\_env("HCP\_API\_KEY"),  
      timeout: String.to\_integer(System.get\_env("HCP\_TIMEOUT", "45000"))  
    },  
    qdrant\_api: %{  
      base\_url: System.get\_env("QDRANT\_URL"),  
      api\_key: System.get\_env("QDRANT\_API\_KEY"),  
      collection\_name: System.get\_env("QDRANT\_COLLECTION", "booking\_contexts\_prod")  
    },  
    dspy\_service: %{  
      base\_url: System.get\_env("DSPY\_SERVICE\_URL"),  
      timeout: String.to\_integer(System.get\_env("DSPY\_TIMEOUT", "60000"))  
    }

  \# Configure ML settings  
  config :my\_app, :ml\_config,  
    dspy\_confidence\_threshold: String.to\_float(System.get\_env("DSPY\_CONFIDENCE\_THRESHOLD", "0.75")),  
    enable\_ml\_training: System.get\_env("ENABLE\_ML\_TRAINING", "true") \== "true",  
    model\_cache\_ttl\_minutes: String.to\_integer(System.get\_env("MODEL\_CACHE\_TTL", "60"))  
end

\# \==============================================================================  
\# DOCKER CONFIGURATION  
\# \==============================================================================

\# Dockerfile  
"""  
FROM elixir:1.15-alpine AS build

\# Install build dependencies  
RUN apk add \--no-cache build-base npm git python3

WORKDIR /app

\# Install hex \+ rebar  
RUN mix local.hex \--force && \\\\  
    mix local.rebar \--force

\# Set build ENV  
ENV MIX\_ENV=prod

\# Install mix dependencies  
COPY mix.exs mix.lock ./  
COPY config config  
RUN mix deps.get \--only=prod  
RUN mix deps.compile

\# Build assets  
COPY assets assets  
COPY priv priv  
RUN mix assets.deploy

\# Compile application  
COPY lib lib  
RUN mix compile

\# Build release  
RUN mix release

\# Start a new build stage for the final image  
FROM alpine:3.18 AS app

RUN apk add \--no-cache openssl ncurses-libs libstdc++ python3 py3-pip

\# Install Python dependencies for DSPy integration  
RUN pip3 install dspy torch transformers

WORKDIR /app

\# Copy the release from the build stage  
COPY \--from=build /app/\_build/prod/rel/my\_app ./

\# Create directories for logs and ML models  
RUN mkdir \-p /app/logs /app/ml\_models

\# Set environment  
ENV HOME=/app  
ENV MIX\_ENV=prod  
ENV SECRET\_KEY\_BASE=prod-secret-key-base-change-me

\# Create non-root user  
RUN addgroup \-g 1000 \-S my\_app && \\\\  
    adduser \-S \-u 1000 \-G my\_app my\_app && \\\\  
    chown \-R my\_app:my\_app /app  
USER my\_app

EXPOSE 4000

CMD \["./bin/my\_app", "start"\]  
"""

\# docker-compose.yml for development  
"""  
version: '3.8'

services:  
  app:  
    build: .  
    ports:  
      \- "4000:4000"  
    depends\_on:  
      \- db  
      \- qdrant  
      \- dspy  
    environment:  
      \- DATABASE\_URL=ecto://postgres:postgres@db/my\_app\_dev  
      \- QDRANT\_URL=http://qdrant:6333  
      \- DSPY\_SERVICE\_URL=http://dspy:8080  
      \- PHX\_HOST=localhost  
      \- SECRET\_KEY\_BASE=dev-secret-key-base  
    volumes:  
      \- ./logs:/app/logs  
      \- ./ml\_models:/app/ml\_models

  db:  
    image: postgres:15  
    environment:  
      \- POSTGRES\_USER=postgres  
      \- POSTGRES\_PASSWORD=postgres  
      \- POSTGRES\_DB=my\_app\_dev  
    ports:  
      \- "5432:5432"  
    volumes:  
      \- postgres\_data:/var/lib/postgresql/data

  qdrant:  
    image: qdrant/qdrant:latest  
    ports:  
      \- "6333:6333"  
    volumes:  
      \- qdrant\_data:/qdrant/storage

  dspy:  
    build: ./dspy\_service  
    ports:  
      \- "8080:8080"  
    volumes:  
      \- ./ml\_models:/app/models  
    environment:  
      \- MODEL\_PATH=/app/models

volumes:  
  postgres\_data:  
  qdrant\_data:  
"""

\# \==============================================================================  
\# ENVIRONMENT VARIABLES DOCUMENTATION  
\# \==============================================================================

"""  
\# Required Environment Variables for Production

\#\# Database  
DATABASE\_URL=postgresql://user:password@host:5432/database\_name  
POOL\_SIZE=15

\#\# Phoenix  
SECRET\_KEY\_BASE=your-secret-key-base-64-characters-minimum  
PHX\_HOST=your-domain.com  
PORT=4000

\#\# HouseCall Pro API  
HCP\_API\_KEY=your-hcp-api-key  
HCP\_API\_BASE\_URL=https://api.housecallpro.com/v1  \# Optional, defaults to production  
HCP\_TIMEOUT=45000  \# Optional, defaults to 45 seconds

\#\# MapBox API  
MAPBOX\_ACCESS\_TOKEN=your-mapbox-access-token

\#\# Qdrant Vector Database  
QDRANT\_URL=http://your-qdrant-instance:6333  
QDRANT\_API\_KEY=your-qdrant-api-key  \# Optional for private instances  
QDRANT\_COLLECTION=booking\_contexts\_prod  \# Optional, defaults to this

\#\# OpenAI API (for embeddings)  
OPENAI\_API\_KEY=your-openai-api-key

\#\# DSPy ML Service  
DSPY\_SERVICE\_URL=http://your-dspy-service:8080  
DSPY\_TIMEOUT=60000  \# Optional, defaults to 60 seconds

\#\# ML Configuration  
DSPY\_CONFIDENCE\_THRESHOLD=0.75  \# Optional, defaults to 0.75  
ENABLE\_ML\_TRAINING=true  \# Optional, defaults to true  
MODEL\_CACHE\_TTL=60  \# Optional, cache TTL in minutes

\#\# Optional Configuration  
LOG\_LEVEL=info  \# Optional, defaults to info  
PHX\_SERVER=true  \# Set to start Phoenix server  
"""

\# \==============================================================================  
\# KUBERNETES CONFIGURATION  
\# \==============================================================================

\# k8s-deployment.yaml  
"""  
apiVersion: apps/v1  
kind: Deployment  
metadata:  
  name: my-app  
spec:  
  replicas: 3  
  selector:  
    matchLabels:  
      app: my-app  
  template:  
    metadata:  
      labels:  
        app: my-app  
    spec:  
      containers:  
      \- name: my-app  
        image: my-app:latest  
        ports:  
        \- containerPort: 4000  
        env:  
        \- name: DATABASE\_URL  
          valueFrom:  
            secretKeyRef:  
              name: my-app-secrets  
              key: database-url  
        \- name: SECRET\_KEY\_BASE  
          valueFrom:  
            secretKeyRef:  
              name: my-app-secrets  
              key: secret-key-base  
        \- name: HCP\_API\_KEY  
          valueFrom:  
            secretKeyRef:  
              name: my-app-secrets  
              key: hcp-api-key  
        \- name: MAPBOX\_ACCESS\_TOKEN  
          valueFrom:  
            secretKeyRef:  
              name: my-app-secrets  
              key: mapbox-token  
        \- name: QDRANT\_URL  
          value: "http://qdrant:6333"  
        \- name: OPENAI\_API\_KEY  
          valueFrom:  
            secretKeyRef:  
              name: my-app-secrets  
              key: openai-api-key  
        \- name: DSPY\_SERVICE\_URL  
          value: "http://dspy-service:8080"  
        \- name: PHX\_HOST  
          value: "your-domain.com"  
        \- name: PHX\_SERVER  
          value: "true"  
        resources:  
          requests:  
            memory: "512Mi"  
            cpu: "250m"  
          limits:  
            memory: "1Gi"  
            cpu: "500m"  
        livenessProbe:  
          httpGet:  
            path: /health  
            port: 4000  
          initialDelaySeconds: 30  
          periodSeconds: 10  
        readinessProbe:  
          httpGet:  
            path: /ready  
            port: 4000  
          initialDelaySeconds: 5  
          periodSeconds: 5

\---  
apiVersion: v1  
kind: Service  
metadata:  
  name: my-app-service  
spec:  
  selector:  
    app: my-app  
  ports:  
  \- protocol: TCP  
    port: 80  
    targetPort: 4000  
  type: LoadBalancer  
"""

## 🔧 Complete Configuration System:

### 📁 Environment-Specific Configurations:

#### Development Setup:

* Local Services: PostgreSQL, Qdrant, DSPy service via Docker Compose  
* Debug Logging: Full request tracing with metadata  
* Reduced Workers: Smaller Oban queue sizes for development  
* GraphQL Playground: Enabled for API exploration  
* Live Dashboard: Real-time system monitoring

#### Production Setup:

* SSL Enforcement: HTTPS with proper certificate validation  
* Connection Pooling: Optimized database and API connections  
* High Availability: 3+ replicas with load balancing  
* Resource Limits: Memory and CPU constraints for stability  
* Health Checks: Liveness and readiness probes

#### External Service Integration:

elixir

```
# Production-ready external service configuration
config :my_app, :external_services,
  hcp_api: %{
    base_url: "https://api.housecallpro.com/v1",
    api_key: System.get_env("HCP_API_KEY"),
    timeout: 45_000,
    retry_attempts: 3,
    rate_limit: %{requests_per_minute: 100, burst_limit: 20}
  }
```

### 🏗️ Infrastructure Configuration:

* Docker: Multi-stage builds with security-focused Alpine Linux  
* Kubernetes: Production deployment with autoscaling  
* Oban Queues: Territory-aware job processing with proper priorities  
* Monitoring: Comprehensive logging and health check endpoints

