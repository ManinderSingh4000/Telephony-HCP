# Environment Variables Documentation

This document describes all environment variables used in the AI-First Booking System, organized by category and environment.

## 🔐 Required Environment Variables

### Database Configuration
| Variable | Description | Example | Required |
|----------|-------------|---------|----------|
| `DATABASE_URL` | PostgreSQL connection string | `ecto://user:password@host:5432/db_name` | ✅ |
| `POOL_SIZE` | Database connection pool size | `15` | ✅ |
| `DB_HOSTNAME` | Database hostname for health checks | `your-db-hostname` | ✅ |

### Security Configuration
| Variable | Description | Example | Required |
|----------|-------------|---------|----------|
| `SECRET_KEY_BASE` | Phoenix secret key (64+ characters) | `your-secret-key-base-64-characters-minimum` | ✅ |

### External API Keys
| Variable | Description | Example | Required |
|----------|-------------|---------|----------|
| `HCP_API_KEY` | HouseCall Pro API key | `your-hcp-api-key` | ✅ |
| `MAPBOX_ACCESS_TOKEN` | MapBox API access token | `pk.your-mapbox-token` | ✅ |
| `OPENAI_API_KEY` | OpenAI API key for embeddings | `sk-your-openai-key` | ✅ |
| `QDRANT_API_KEY` | Qdrant vector database API key | `your-qdrant-api-key` | ✅ |

### Service URLs
| Variable | Description | Example | Required |
|----------|-------------|---------|----------|
| `QDRANT_URL` | Qdrant vector database URL | `https://your-qdrant-instance:6333` | ✅ |
| `DSPY_SERVICE_URL` | DSPy ML service URL | `https://your-dspy-service:8080` | ✅ |
| `PHX_HOST` | Phoenix application host | `your-domain.com` | ✅ |

## ⚙️ Optional Configuration Variables

### Application Settings
| Variable | Description | Default | Environment |
|----------|-------------|---------|-------------|
| `MIX_ENV` | Elixir environment | `dev` | All |
| `PHX_SERVER` | Enable Phoenix server | `false` | All |
| `PORT` | Application port | `4000` | All |
| `REDIS_URL` | Redis connection string | `redis://localhost:6379` | All |

### External Service Configuration
| Variable | Description | Default | Environment |
|----------|-------------|---------|-------------|
| `HCP_API_BASE_URL` | HCP API base URL | `https://api.housecallpro.com/v1` | All |
| `HCP_TIMEOUT` | HCP API timeout (ms) | `45000` | All |
| `QDRANT_COLLECTION` | Qdrant collection name | `booking_contexts_prod` | All |
| `DSPY_TIMEOUT` | DSPy service timeout (ms) | `60000` | All |

### ML Configuration
| Variable | Description | Default | Environment |
|----------|-------------|---------|-------------|
| `DSPY_CONFIDENCE_THRESHOLD` | ML confidence threshold | `0.75` | All |
| `ENABLE_ML_TRAINING` | Enable ML training | `true` | All |
| `MODEL_CACHE_TTL` | Model cache TTL (minutes) | `60` | All |

### Territory-Specific Settings
| Variable | Description | Default | Environment |
|----------|-------------|---------|-------------|
| `TEXAS_MAX_CREWS` | Maximum crews in Texas | `3` | All |
| `TEXAS_MAX_DAILY_JOBS` | Maximum daily jobs in Texas | `12` | All |
| `CALIFORNIA_MAX_CREWS` | Maximum crews in California | `9` | All |
| `CALIFORNIA_MAX_DAILY_JOBS` | Maximum daily jobs in California | `30` | All |

## 🌍 Environment-Specific Configuration

### Development Environment (.env.dev)
```bash
# Database
DATABASE_URL=ecto://postgres:postgres@localhost/my_app_dev
POOL_SIZE=10

# Security
SECRET_KEY_BASE=dev-secret-key-base-64-characters-minimum

# External Services
HCP_API_KEY=dev-hcp-api-key
MAPBOX_ACCESS_TOKEN=pk.dev-mapbox-token
QDRANT_URL=http://localhost:6333
OPENAI_API_KEY=dev-openai-key
DSPY_SERVICE_URL=http://localhost:8080

# Application
PHX_HOST=localhost
REDIS_URL=redis://localhost:6379
```

### Production Environment (.env.prod)
```bash
# Database
DATABASE_URL=postgresql://user:password@host:5432/database_name
POOL_SIZE=15

# Security
SECRET_KEY_BASE=production-secret-key-base-64-characters-minimum

# External Services
HCP_API_KEY=production-hcp-api-key
MAPBOX_ACCESS_TOKEN=production-mapbox-token
QDRANT_URL=https://your-qdrant-instance:6333
QDRANT_API_KEY=your-qdrant-api-key
OPENAI_API_KEY=production-openai-key
DSPY_SERVICE_URL=https://your-dspy-service:8080

# Application
PHX_HOST=your-domain.com
PHX_SERVER=true
```

### Test Environment (.env.test)
```bash
# Database
DATABASE_URL=ecto://postgres:postgres@localhost/my_app_test
POOL_SIZE=5

# Security
SECRET_KEY_BASE=test-secret-key-base-64-characters-minimum

# External Services
HCP_API_KEY=test-hcp-api-key
MAPBOX_ACCESS_TOKEN=pk.test-mapbox-token
QDRANT_URL=http://localhost:6333
OPENAI_API_KEY=test-openai-key
DSPY_SERVICE_URL=http://localhost:8080

# Application
PHX_HOST=localhost
```

## 🐳 Docker Environment Variables

### Development Docker Compose
```yaml
environment:
  - MIX_ENV=dev
  - DATABASE_URL=ecto://postgres:root@postgres/my_app_dev
  - SECRET_KEY_BASE=dev-secret-key-base-replace-in-production
  - HCP_API_KEY=dev-hcp-api-key
  - MAPBOX_ACCESS_TOKEN=pk.dev-mapbox-token
  - QDRANT_URL=http://qdrant:6333
  - OPENAI_API_KEY=dev-openai-key
  - DSPY_SERVICE_URL=http://dspy_service:8080
  - PHX_HOST=localhost
  - REDIS_URL=redis://redis:6379
```

### Production Kubernetes
```yaml
env:
- name: DATABASE_URL
  valueFrom:
    secretKeyRef:
      name: my-app-secrets
      key: database-url
- name: SECRET_KEY_BASE
  valueFrom:
    secretKeyRef:
      name: my-app-secrets
      key: secret-key-base
```

## 🔧 Feature Flag Environment Variables

| Variable | Description | Default | Territory Support |
|----------|-------------|---------|-----------------|
| `DSPY_CREW_SELECTION` | Enable ML crew selection | `true` | ✅ |
| `AI_DURATION_ESTIMATION` | Enable AI duration estimation | `true` | ✅ |
| `ADVANCED_ROUTING` | Enable OR-Tools route optimization | `true` | ✅ |
| `REALTIME_WEBHOOKS` | Enable real-time webhook processing | `true` | ✅ |
| `PREDICTIVE_CREW_ASSIGNMENT` | Enable predictive crew assignment | `false` | ✅ |
| `DYNAMIC_PRICING` | Enable demand-based pricing | `false` | ✅ |
| `PROACTIVE_RESCHEDULING` | Enable traffic-aware rescheduling | `false` | ✅ |

## 📊 Monitoring Environment Variables

| Variable | Description | Default | Environment |
|----------|-------------|---------|-------------|
| `LOG_LEVEL` | Application log level | `info` | All |
| `METRICS_ENABLED` | Enable metrics collection | `true` | All |
| `HEALTH_CHECK_INTERVAL` | Health check interval (seconds) | `30` | All |
| `TELEMETRY_ENABLED` | Enable telemetry | `true` | All |

## 🚨 Security Best Practices

### 1. Secret Management
- Use Kubernetes secrets for production
- Use environment-specific secret files
- Never commit secrets to version control
- Rotate secrets regularly

### 2. Environment Variable Validation
```elixir
# Runtime validation in config/runtime.exs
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
```

### 3. Production Security Checklist
- [ ] All secrets stored in Kubernetes secrets
- [ ] No hardcoded values in configuration files
- [ ] Environment variables validated at startup
- [ ] Sensitive data encrypted in transit and at rest
- [ ] Regular secret rotation schedule
- [ ] Access logging enabled

## 🐛 Troubleshooting Environment Variables

### Common Issues

1. **Database Connection Failed**
   ```bash
   # Check DATABASE_URL format
   echo $DATABASE_URL | grep -E "^ecto://[^:]+:[^@]+@[^:]+:[0-9]+/.+"
   ```

2. **Secret Key Base Too Short**
   ```bash
   # Generate proper secret key base
   openssl rand -base64 64
   ```

3. **External API Connection Issues**
   ```bash
   # Test HCP API connectivity
   curl -H "Authorization: Bearer $HCP_API_KEY" https://api.housecallpro.com/v1/health
   
   # Test MapBox API
   curl "https://api.mapbox.com/geocoding/v5/mapbox.places/test.json?access_token=$MAPBOX_ACCESS_TOKEN"
   ```

4. **Qdrant Connection Issues**
   ```bash
   # Test Qdrant health
   curl $QDRANT_URL/health
   ```

## 📚 Additional Resources

- [Phoenix Configuration Guide](https://hexdocs.pm/phoenix/deployment.html)
- [Kubernetes Secrets Documentation](https://kubernetes.io/docs/concepts/configuration/secret/)
- [Docker Environment Variables](https://docs.docker.com/compose/environment-variables/)
- [Elixir Configuration Best Practices](https://elixir-lang.org/getting-started/mix-otp/config-and-releases.html)

---

**Last Updated:** September 26, 2025  
**Version:** 1.0.0  
**Maintainer:** Development Team
