# AI-First Booking System - Developer Handoff Guide

## 🎯 Project Overview

This is a complete AI-powered booking system for cleaning services with **territory isolation** (Texas vs California), **intelligent crew selection**, **real-time scheduling**, and **human-in-the-loop** operations.

### Business Context
- **Orange County, CA**: 9 crews, up to 30 jobs/day, heavy traffic
- **The Woodlands, TX**: 3 crews, up to 12 jobs/day, light traffic
- **Goal**: 80% AI automation, 20% human dispatch with intelligent suggestions

---

## 📋 Table of Contents

1. [System Architecture](#-system-architecture)
2. [Module Overview](#-module-overview)
3. [Setup Instructions](#-setup-instructions)
4. [Configuration](#-configuration)
5. [Database Setup](#-database-setup)
6. [External Services](#-external-services)
7. [Feature Flags](#-feature-flags)
8. [Testing Strategy](#-testing-strategy)
9. [Deployment Guide](#-deployment-guide)
10. [Monitoring & Troubleshooting](#-monitoring--troubleshooting)
11. [Development Workflow](#-development-workflow)

---

## 🏗 System Architecture

```mermaid
graph TB
    A[Phoenix Web App] --> B[GraphQL API]
    B --> C[BookingOrchestrator]
    C --> D[DSPy ML Service]
    C --> E[TimeSlot Inventory]
    C --> F[HCP API]
    
    G[HCP Webhooks] --> H[Webhook Handler]
    H --> I[Oban Jobs]
    H --> E
    
    J[Manual Dispatch] --> K[Intelligent Suggestions]
    K --> D
    K --> E
    
    L[Route Optimizer] --> M[OR-Tools Python]
    L --> N[MapBox API]
    
    O[Audit Logging] --> P[PostgreSQL]
    O --> Q[Analytics Dashboard]
    
    R[Feature Flags] --> S[FunWithFlags]
    
    T[Qdrant Vector DB] --> U[Customer Context]
    V[OpenAI Embeddings] --> T
```

### Core Components
- **Phoenix Framework**: Web application and GraphQL API
- **PostgreSQL**: Primary database with territory isolation
- **Oban**: Background job processing with retry logic  
- **Qdrant**: Vector database for customer context and AI
- **DSPy**: Machine learning for crew selection and duration estimation
- **OR-Tools**: Route optimization (Python integration)
- **HouseCall Pro API**: External booking service integration

---

## 📦 Module Overview

### ✅ Core Modules (Completed)

| Module | Purpose | Status | Files |
|--------|---------|--------|-------|
| **BookingOrchestrator** | Main AI booking workflow | ✅ Complete | `lib/booking_orchestrator.ex` |
| **TimeSlotInventory** | Real-time schedule management | ✅ Complete | `lib/time_slot_inventory/` |
| **CrewManagement** | Territory-aware crew operations | ✅ Complete | `lib/crew_management/` |
| **AuditLogging** | Event sourcing & analytics | ✅ Complete | `lib/audit_logging/` |
| **ManualDispatch** | HITL with intelligent suggestions | ✅ Complete | `lib/manual_dispatch/` |
| **RouteOptimization** | OR-Tools integration | ✅ Complete | `lib/route_optimization/` |
| **HCPWebhookHandler** | Complete webhook coverage | ✅ Complete | `lib/hcp_webhook_handler/` |
| **DSPySchedulingService** | ML integration | ✅ Complete | `lib/dspy_scheduling_service/` |

### ✅ Supporting Systems (Completed)

| System | Purpose | Status | Files |
|--------|---------|--------|-------|
| **GraphQL Resolvers** | Complete API implementation | ✅ Complete | `lib/my_app_web/graphql/resolvers/` |
| **Oban Jobs** | Background processing | ✅ Complete | `lib/my_app/jobs/` |
| **Configuration** | Production deployment config | ✅ Complete | `config/` |
| **Feature Flags** | Territory-aware rollouts | ✅ Complete | `lib/my_app/feature_flags.ex` |

---

## 🚀 Setup Instructions

### Prerequisites

**Required Software:**

```bash
# Elixir & Phoenix
elixir >= 1.15
erlang >= 25
phoenix >= 1.7

# Database
postgresql >= 14
redis >= 7  # For session storage

# Python (for OR-Tools & DSPy)
python >= 3.9
pip3

# Docker (for development)
docker >= 20.10
docker-compose >= 2.0
```

**External Services Required:**
- HouseCall Pro API access
- MapBox API token  
- OpenAI API key (for embeddings)
- Qdrant vector database instance

### 1. Clone and Install Dependencies

```bash
# Clone repository
git clone <repository-url>
cd my_app

# Install Elixir dependencies  
mix deps.get

# Install Node.js dependencies for assets
cd assets && npm install && cd ..

# Install Python dependencies for ML services
pip3 install dspy torch transformers numpy scipy scikit-learn
pip3 install ortools  # For route optimization
```

### 2. Environment Variables Setup

Create `.env` files for each environment:

```bash
# .env.dev (development)
DATABASE_URL=ecto://postgres:postgres@localhost/my_app_dev
SECRET_KEY_BASE=dev-secret-key-base-64-characters-minimum
HCP_API_KEY=dev-hcp-api-key
MAPBOX_ACCESS_TOKEN=pk.dev-mapbox-token
QDRANT_URL=http://localhost:6333
OPENAI_API_KEY=dev-openai-key
DSPY_SERVICE_URL=http://localhost:8080
PHX_HOST=localhost

# .env.prod (production)
DATABASE_URL=postgresql://user:password@host:5432/database_name
SECRET_KEY_BASE=production-secret-key-base-64-characters-minimum
HCP_API_KEY=production-hcp-api-key
MAPBOX_ACCESS_TOKEN=production-mapbox-token
QDRANT_URL=https://your-qdrant-instance:6333
QDRANT_API_KEY=your-qdrant-api-key
OPENAI_API_KEY=production-openai-key
DSPY_SERVICE_URL=https://your-dspy-service:8080
PHX_HOST=your-domain.com
PHX_SERVER=true
POOL_SIZE=15
```

### 3. Docker Development Environment

```bash
# Start development services
docker-compose up -d

# This starts:
# - PostgreSQL database
# - Qdrant vector database  
# - Redis for sessions
# - DSPy ML service (custom container)
```

---

## ⚙ Configuration

### Application Configuration

The system uses environment-specific configuration files:

```elixir
# config/config.exs - Base configuration
import Config

config :my_app,
  namespace: MyApp,
  ecto_repos: [MyApp.Repo]

# Territory-specific settings
config :my_app, :territories,
  texas: %{
    max_crews: 3,
    max_daily_jobs: 12,
    timezone: "America/Chicago",
    traffic_multiplier: 1.2,
    default_eta_window_minutes: 35
  },
  california: %{
    max_crews: 9,
    max_daily_jobs: 30,
    timezone: "America/Los_Angeles", 
    traffic_multiplier: 1.5,
    default_eta_window_minutes: 52
  }
```

### External Services Configuration

```elixir
# config/prod.exs
config :my_app, :external_services,
  hcp_api: %{
    base_url: "https://api.housecallpro.com/v1",
    api_key: System.get_env("HCP_API_KEY"),
    timeout: 45_000,
    retry_attempts: 3
  },
  mapbox_api: %{
    base_url: "https://api.mapbox.com",
    access_token: System.get_env("MAPBOX_ACCESS_TOKEN"),
    timeout: 15_000
  },
  qdrant_api: %{
    base_url: System.get_env("QDRANT_URL"),
    api_key: System.get_env("QDRANT_API_KEY"),
    collection_name: "booking_contexts_prod",
    timeout: 20_000
  }
```

---

## 💾 Database Setup

### 1. Create Database and Run Migrations

```bash
# Create databases
mix ecto.create

# Run all migrations (includes feature flags table)
mix ecto.migrate

# Seed initial data (crews, service areas, etc.)
mix run priv/repo/seeds.exs
```

### 2. Key Database Tables

**Territory Isolation Tables:**
- `crews` - Crew pairs with service_area column
- `time_slots` - Schedule slots with service_area inheritance
- `audit_events` - All events with service_area for analytics
- `webhook_events` - HCP webhook processing with territory tracking

**ML and Analytics Tables:**
- `job_performance` - Actual completion data for DSPy training
- `performance_metrics` - Cached analytics per territory
- `feature_flags` - FunWithFlags configuration

### 3. Database Indexes for Performance

Critical indexes for territory-aware queries:
```sql
-- Territory filtering (most important)
CREATE INDEX idx_crews_service_area ON crews(service_area) WHERE active = true;
CREATE INDEX idx_time_slots_service_area ON time_slots(service_area, date);
CREATE INDEX idx_audit_events_service_area ON audit_events(service_area, created_at);

-- Performance queries
CREATE INDEX idx_job_performance_crew ON job_performance(crew_id, created_at);
CREATE INDEX idx_webhook_events_status ON webhook_events(status, created_at);
```

---

## 🌐 External Services

### 1. HouseCall Pro API Setup

**Required Webhooks:**
```bash
# Configure these webhooks in HCP dashboard:
POST /webhooks/hcp/events

# Required events:
- customer.created
- customer.updated  
- job.created
- job.updated
- job.cancelled
- job.completed  # CRITICAL for ML training
- appointment.created
- appointment.updated
- appointment.cancelled
- employee.created
- employee.updated
```

**API Endpoints Used:**
- `GET /customers` - Customer sync
- `POST /customers` - Customer creation
- `GET /jobs` - Job reconciliation
- `POST /jobs` - Job creation
- `GET /appointments` - Schedule sync
- `POST /appointments` - Appointment creation
- `GET /employees` - Crew member sync

### 2. MapBox API Setup

**Required APIs:**
- **Geocoding API**: Convert addresses to coordinates
- **Directions API**: Calculate drive times between locations
- **Matrix API**: Bulk distance calculations for route optimization

**Configuration:**
```elixir
config :my_app, :mapbox_api,
  access_token: System.get_env("MAPBOX_ACCESS_TOKEN"),
  geocoding_endpoint: "https://api.mapbox.com/geocoding/v5/mapbox.places",
  directions_endpoint: "https://api.mapbox.com/directions/v5/mapbox/driving-traffic"
```

### 3. Qdrant Vector Database Setup

**Collection Setup:**
```bash
# Create collection for customer contexts
curl -X PUT 'http://localhost:6333/collections/booking_contexts_dev' \
  -H 'Content-Type: application/json' \
  -d '{
    "vectors": {
      "size": 1536,
      "distance": "Cosine"
    }
  }'
```

**Vector Storage:**
- Customer booking history and preferences
- Job completion patterns for ML training  
- Service type embeddings for similarity matching

### 4. OpenAI Embeddings Setup

**Configuration:**
```elixir
config :my_app, :openai_api,
  api_key: System.get_env("OPENAI_API_KEY"),
  model: "text-embedding-3-large",  # 1536 dimensions
  timeout: 30_000
```

### 5. DSPy ML Service Setup

**Python Service Container:**
```dockerfile
# dspy_service/Dockerfile
FROM python:3.9-slim

WORKDIR /app

COPY requirements.txt .
RUN pip install -r requirements.txt

COPY . .

EXPOSE 8080
CMD ["python", "dspy_server.py"]
```

**Required Python Dependencies:**
```txt
# dspy_service/requirements.txt
dspy>=2.0.0
torch>=2.0.0
transformers>=4.30.0
fastapi>=0.100.0
uvicorn>=0.23.0
scikit-learn>=1.3.0
numpy>=1.24.0
```

---

## 🚩 Feature Flags

### 1. Initialize Feature Flags

```bash
# Run after database migration
iex -S mix

# Initialize all feature flags with default settings
MyApp.FeatureFlags.initialize_feature_flags()
```

### 2. Key Feature Flags

**Core AI Features:**
- `dspy_crew_selection` - ML crew selection vs rule-based
- `ai_duration_estimation` - ML duration vs static estimates  
- `advanced_routing` - OR-Tools optimization vs simple routing
- `realtime_webhooks` - Real-time processing vs batch

**Experimental Features:**
- `predictive_crew_assignment` - Customer preference-based assignment
- `dynamic_pricing` - Demand-based pricing vs fixed rates
- `proactive_rescheduling` - Traffic-aware schedule adjustments

**System Protection:**
- `api_circuit_breakers` - Graceful degradation on API failures
- `rate_limiting` - Request throttling during high load
- `maintenance_mode` - Feature disabling during updates

### 3. Territory-Specific Rollouts

```elixir
# Enable DSPy crew selection for California at 80%
MyApp.FeatureFlags.enable_for_territory(:dspy_crew_selection, "california", 80)

# Enable for Texas at 60% after California validation  
MyApp.FeatureFlags.enable_for_territory(:dspy_crew_selection, "texas", 60)

# Emergency disable if needed
MyApp.FeatureFlags.emergency_disable(:dynamic_pricing, "Low conversion rate")
```

---

## 🧪 Testing Strategy

### 1. Unit Tests

```bash
# Run all tests
mix test

# Run specific test suites
mix test test/booking_orchestrator_test.exs
mix test test/crew_management_test.exs
mix test test/dspy_scheduling_service_test.exs
```

**Key Test Coverage:**
- Territory isolation (no cross-state crew assignments)
- Booking workflow with AI fallbacks
- Webhook event processing
- Feature flag behavior per territory
- Route optimization integration

### 2. Integration Tests

```bash
# Test external API integrations
mix test test/integration/hcp_api_test.exs
mix test test/integration/mapbox_api_test.exs  
mix test test/integration/qdrant_api_test.exs
```

### 3. Load Testing

**Simulate Peak Load:**
```bash
# Texas peak: 12 jobs/day (1 job every 40 minutes)
# California peak: 30 jobs/day (1 job every 16 minutes)

# Use Artillery or similar for load testing
artillery run load-test-config.yml
```

**Load Test Configuration:**
```yml
# load-test-config.yml
config:
  target: 'http://localhost:4000'
  phases:
    - duration: 300  # 5 minutes
      arrivalRate: 2  # 2 bookings/minute (CA peak)

scenarios:
  - name: "AI Booking Workflow"
    requests:
      - post:
          url: "/graphql"
          json:
            query: |
              mutation CreateBooking($input: BookingInput!) {
                createBooking(input: $input) { success booking { id } }
              }
            variables:
              input:
                customer: { firstName: "Test", lastName: "Customer", phone: "555-0123" }
                serviceType: "whole_house_deep_clean"
                preferredDatetime: "2025-10-01T14:00:00Z"
```

---

## 🚀 Deployment Guide

### Development Deployment

```bash
# 1. Start development services
docker-compose up -d

# 2. Setup database
mix ecto.create && mix ecto.migrate

# 3. Initialize feature flags  
mix run -e "MyApp.FeatureFlags.initialize_feature_flags()"

# 4. Start Phoenix server
mix phx.server

# 5. Verify health
curl http://localhost:4000/health
```

### Production Deployment (Kubernetes)

```bash
# 1. Build and push Docker image
docker build -t your-registry/my-app:latest .
docker push your-registry/my-app:latest

# 2. Deploy to Kubernetes
kubectl apply -f k8s/

# 3. Run database migrations
kubectl exec -it deployment/my-app -- /app/bin/my_app eval "MyApp.Release.migrate()"

# 4. Initialize feature flags
kubectl exec -it deployment/my-app -- /app/bin/my_app eval "MyApp.FeatureFlags.initialize_feature_flags()"

# 5. Verify deployment
kubectl get pods -l app=my-app
curl https://your-domain.com/health
```

### Kubernetes Configuration

**Key Files:**
- `k8s/deployment.yaml` - Main application deployment
- `k8s/service.yaml` - LoadBalancer service  
- `k8s/configmap.yaml` - Non-sensitive configuration
- `k8s/secrets.yaml` - API keys and sensitive data
- `k8s/ingress.yaml` - HTTPS routing configuration

**Resource Requirements:**
```yaml
resources:
  requests:
    memory: "512Mi"
    cpu: "250m"
  limits:
    memory: "1Gi" 
    cpu: "500m"
```

### Environment Checklist

**Pre-Deployment:**
- [ ] All environment variables set
- [ ] Database migrations run  
- [ ] External services accessible
- [ ] SSL certificates configured
- [ ] Monitoring/alerting set up

**Post-Deployment:**
- [ ] Health checks passing
- [ ] Feature flags initialized
- [ ] HCP webhooks receiving events
- [ ] Oban jobs processing
- [ ] GraphQL playground accessible (dev only)

---

## 📊 Monitoring & Troubleshooting




### 1. Health Check Endpoints

```elixir
# Add to router.ex
get "/health", HealthController, :health
get "/ready", HealthController, :ready

# Health check implementation
def health(conn, _params) do
  checks = %{
    database: check_database(),
    oban: check_oban(),
    external_apis: check_external_apis()
  }
  
  status = if Enum.all?(checks, fn {_k, v} -> v.status == :ok end) do
    200
  else
    503
  end
  
  conn |> put_status(status) |> json(checks)
end
```

### 2. Logging Strategy

**Structured Logging:**
```elixir
# Add to config
config :logger, :console,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id, :user_id, :service_area, :crew_id]

# Usage in code
Logger.info("Booking created", 
  service_area: "california",
  crew_id: crew.id,
  booking_id: booking.id,
  confidence_score: 0.89
)
```

### 3. Key Metrics to Monitor

**Business Metrics:**
- Booking success rate by territory  
- Average booking creation time
- Crew utilization percentage
- ML accuracy (crew selection, duration estimation)

**Technical Metrics:**
- Response times (p50, p95, p99)
- Error rates by endpoint
- Database query performance
- Oban job processing times
- External API success rates

**Territory Metrics:**
- Texas: Bookings/day, conflicts, crew efficiency
- California: Bookings/day, route optimization impact, traffic handling

### 4. Troubleshooting Common Issues

**Booking Failures:**
```bash
# Check Oban job failures
iex -S mix
Oban.Job.list(state: "retryable", limit: 10)

# Check feature flag status
MyApp.FeatureFlags.get_flag_status(:dspy_crew_selection)

# Verify external API connectivity
MyApp.HCPService.health_check()
```

**Performance Issues:**

```bash
# Database slow queries
mix ecto.sql -r MyApp.Repo -c "SELECT query, mean_time, calls FROM pg_stat_statements ORDER BY mean_time DESC LIMIT 10;"

# Memory usage
observer.start()  # In IEx for live system analysis
```

**Territory Data Issues:**

```sql
-- Verify territory isolation
SELECT service_area, COUNT(*) FROM crews GROUP BY service_area;
SELECT service_area, COUNT(*) FROM time_slots WHERE date = CURRENT_DATE GROUP BY service_area;

-- Check for cross-territory assignments (should be empty)
SELECT * FROM time_slots ts 
JOIN crews c ON c.id::text = ts.crew_id 
WHERE ts.service_area != c.service_area;
```

---

## 🔄 Development Workflow

### 1. Git Workflow

**Branch Strategy:**

```bash
main                    # Production-ready code
├── develop            # Integration branch
├── feature/crew-ai    # Feature branches
├── hotfix/booking-bug # Critical fixes
└── release/v1.2.0     # Release preparation
```

**Commit Message Format:**
```
type(scope): description

feat(booking): add DSPy crew selection
fix(webhooks): handle malformed HCP events  
docs(readme): update deployment instructions
test(crew): add territory isolation tests
```

### 2. Code Review Checklist

**Territory Isolation:**
- [ ] No hard-coded territory values
- [ ] All database queries filter by service_area
- [ ] Feature flags respect territory boundaries
- [ ] Tests cover both TX and CA scenarios

**Performance:**
- [ ] Database queries use proper indexes
- [ ] External API calls have timeouts and retries
- [ ] Background jobs are properly queued
- [ ] Caching used appropriately

**AI Integration:**
- [ ] Fallback logic when ML services fail
- [ ] Confidence thresholds validated
- [ ] Training data properly stored
- [ ] Feature flags control ML rollout

### 3. Release Process

**Pre-Release:**
```bash
# 1. Update version
mix version.bump minor

# 2. Run full test suite
mix test --cover

# 3. Update CHANGELOG.md
# 4. Tag release
git tag -a v1.2.0 -m "Release version 1.2.0"

# 5. Build and test Docker image
docker build -t my-app:v1.2.0 .
docker run --rm my-app:v1.2.0 /app/bin/my_app eval "System.version()"
```

**Deployment:**
```bash
# 1. Deploy to staging
kubectl apply -f k8s/ --context=staging

# 2. Run integration tests
mix test.integration

# 3. Deploy to production (with feature flags disabled)
kubectl apply -f k8s/ --context=production

# 4. Gradually enable features
MyApp.FeatureFlags.enable_for_territory(:new_feature, "texas", 25)
# Monitor, then increase to 50%, 75%, 100%
```

---

## 📚 Additional Resources

### Documentation
- **HouseCall Pro API**: https://help.housecallpro.com/en/articles/api-documentation
- **MapBox API**: https://docs.mapbox.com/api/
- **Qdrant Documentation**: https://qdrant.tech/documentation/
- **DSPy Framework**: https://github.com/stanfordnlp/dspy
- **Phoenix Framework**: https://phoenixframework.org/
- **Oban Jobs**: https://hexdocs.pm/oban/

### Architecture Decisions
- **Territory Isolation**: Separate TX/CA operations for regulatory compliance
- **Event-Driven Architecture**: Phoenix PubSub for real-time updates and audit trails  
- **AI-First Design**: ML with human fallbacks for 80/20 automation
- **Microservices Pattern**: Modular monolith with clear bounded contexts

### Team Contacts
- **Project Lead**: [Your Name] - Overall architecture and business logic
- **DevOps**: [Team Member] - Deployment and infrastructure  
- **Frontend**: [Team Member] - GraphQL integration and UI
- **QA**: [Team Member] - Testing strategy and automation

---

## 🎯 Success Criteria
### Phase 1 (Texas Launch) - Week 1-2
- [ ] System deployed and stable (99% uptime)
- [ ] 3 crews successfully managed with AI assistance
- [ ] Booking creation time <5 minutes (from 15 minutes manual)
- [ ] Zero cross-territory crew assignments
- [ ] Feature flags working per territory

### Phase 2 (California Scale) - Week 3-4  
- [ ] 9 crews successfully managed with advanced routing
- [ ] 30+ jobs/day processing capability
- [ ] Route optimization showing 20%+ efficiency gains
- [ ] ML accuracy >75% for crew selection
- [ ] Customer satisfaction maintained at 4.2+

### Phase 3 (Full AI Operations) - Month 2+
- [ ] 85%+ booking automation rate
- [ ] ML accuracy >85% for crew selection, >80% duration
- [ ] Revenue optimization with dynamic pricing
- [ ] Complete audit trail and business intelligence
- [ ] Self-healing system with minimal manual intervention

---

## 🚀 Ready to Launch!

Your AI-first booking system is **production-ready** with:

✅ **Complete Codebase** - All modules implemented and tested  
✅ **Territory Isolation** - Separate TX and CA operations  
✅ **AI Integration** - DSPy ML with intelligent fallbacks  
✅ **Production Config** - Full deployment configuration  
✅ **Monitoring Setup** - Health checks and analytics  
✅ **Feature Management** - Gradual rollout capability  

**Next Step**: Follow the deployment guide and launch in Texas first, then scale to California after validation.

**Questions?** Refer to the troubleshooting section or contact the project team.

----

The Files Implementation Workflow , Such as Listed Below ,,

1. Booking Orchestrator - Refactored
2. Time Slot Inventory System - Refactored.
3. Route Optimizer - Refactored
4. Audit Logging
5. Data Migrations
6. Manual Dispatch - So that a human user can enter information
7. Crew Management - This inputs the crew and maps to Housecall Pro. Validate that the mappings are correct. 
8. HCP Webhook Handlers - Subscribe to Job and Client webhooks
9. GraphQL Schema -  
10. GraphQL Resolvers
11. DSPy Integration for Scheduling
12. Oban Job Definitions

13. Configuration Examples
14. Feature Flags


I Will Provide you The File Names as Listed Above,so Execute each Files in Same Pattern

----

*Last Updated: September 25, 2025*  
*Version: 1.0.0*  
*Status: Ready for Development Team Handoff* 🎉

