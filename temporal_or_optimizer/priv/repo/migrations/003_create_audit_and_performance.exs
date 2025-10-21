defmodule MyApp.Repo.Migrations.CreateAuditAndPerformance do
  use Ecto.Migration

  def up do
    # Audit events table - Complete event sourcing
    create table(:audit_events, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :event_type, :string, null: false  # "created", "updated", "cancelled", "rescheduled"
      add :entity_type, :string, null: false  # "booking", "crew", "time_slot", "customer"
      add :entity_id, :string, null: false
      add :actor_type, :string, null: false  # "ai_agent", "owner", "customer", "system", "webhook"
      add :actor_id, :string
      add :changes, :map  # Before/after state
      add :metadata, :map, default: %{}  # Additional context
      add :service_area, :string  # For territory-specific analytics
      add :ip_address, :inet
      add :user_agent, :text
      add :created_at, :utc_datetime, null: false

      timestamps(type: :utc_datetime)
    end

    # Audit constraints
    create constraint(:audit_events, :audit_service_area_check,
      check: "service_area IS NULL OR service_area IN ('texas', 'california')")

    # Audit indexes for fast queries
    create index(:audit_events, [:entity_type, :entity_id], name: :idx_audit_entity)
    create index(:audit_events, [:actor_type, :actor_id], name: :idx_audit_actor)
    create index(:audit_events, [:created_at], name: :idx_audit_timestamp)
    create index(:audit_events, [:service_area, :created_at], name: :idx_audit_territory_time)
    create index(:audit_events, [:event_type], name: :idx_audit_event_type)

    # Job performance tracking for ML training
    create table(:job_performance, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :hcp_job_id, :string, null: false
      add :estimated_duration, :integer  # Minutes from booking
      add :actual_duration, :integer, null: false    # Minutes from work_timestamps
      add :travel_time, :integer         # From on_my_way_at to started_at
      add :crew_id, :string
      add :service_type, :string
      add :service_area, :string, null: false
      add :bedrooms, :integer
      add :bathrooms, :integer
      add :square_feet, :integer
      add :customer_address, :text
      add :accuracy_score, :decimal, precision: 5, scale: 3      # How close estimate was to actual
      add :customer_satisfaction, :integer  # 1-10 rating if available
      add :route_position, :integer      # Position in daily route
      add :metadata, :map, default: %{}

      timestamps(type: :utc_datetime)
    end

    # Performance constraints
    create constraint(:job_performance, :performance_service_area_check,
      check: "service_area IN ('texas', 'california')")
    create constraint(:job_performance, :satisfaction_range_check,
      check: "customer_satisfaction IS NULL OR (customer_satisfaction >= 1 AND customer_satisfaction <= 10)")

    # Performance indexes for ML and analytics
    create unique_index(:job_performance, [:hcp_job_id], name: :job_performance_unique_hcp_job)
    create index(:job_performance, [:crew_id, :created_at], name: :idx_performance_crew_time)
    create index(:job_performance, [:service_type, :service_area, :created_at], name: :idx_performance_service_territory)
    create index(:job_performance, [:service_area, :created_at], name: :idx_performance_territory_time)
    create index(:job_performance, [:accuracy_score], name: :idx_performance_accuracy)

    # Performance metrics cache for dashboards
    create table(:performance_metrics, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :metric_type, :string, null: false  # "crew_revenue", "job_efficiency", etc.
      add :entity_id, :string, null: false   # crew_id, service_type, etc.
      add :time_period, :string, null: false  # "daily", "weekly", "monthly"
      add :service_area, :string, null: false
      add :metric_value, :decimal, precision: 12, scale: 2
      add :metadata, :map, default: %{}
      add :calculated_at, :utc_datetime, null: false

      timestamps(type: :utc_datetime)
    end

    # Metrics constraints
    create constraint(:performance_metrics, :metrics_service_area_check,
      check: "service_area IN ('texas', 'california')")
    create constraint(:performance_metrics, :metrics_time_period_check,
      check: "time_period IN ('daily', 'weekly', 'monthly')")

    # Unique constraint for metrics to prevent duplicates
    create unique_index(:performance_metrics, [:metric_type, :entity_id, :time_period, :service_area],
      name: :performance_metrics_unique_combo)

    # Metrics indexes
    create index(:performance_metrics, [:metric_type, :service_area], name: :idx_metrics_type_territory)
    create index(:performance_metrics, [:calculated_at], name: :idx_metrics_calculated_at)
  end

  def down do
    drop table(:performance_metrics)
    drop table(:job_performance)
    drop table(:audit_events)
  end
end
