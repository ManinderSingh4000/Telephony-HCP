defmodule TemporalOrOptimizer.Repo.Migrations.CreateAuditLoggingTables do
  use Ecto.Migration

  def change do
    # Create audit_events table
    create table(:audit_events, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :event_type, :string, null: false
      add :entity_type, :string, null: false
      add :entity_id, :string, null: false
      add :actor_type, :string, null: false
      add :actor_id, :string
      add :changes, :map
      add :metadata, :map
      add :service_area, :string  # "texas" or "california"
      add :ip_address, :string
      add :user_agent, :string
      add :created_at, :utc_datetime, null: false

      timestamps(type: :utc_datetime)
    end

    # Create indexes for audit_events
    create index(:audit_events, [:service_area, :created_at])
    create index(:audit_events, [:entity_type, :entity_id, :created_at])
    create index(:audit_events, [:actor_type, :actor_id, :created_at])
    create index(:audit_events, [:event_type, :created_at])

    # Create job_performance table
    create table(:job_performance, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :hcp_job_id, :string, null: false
      add :estimated_duration, :integer
      add :actual_duration, :integer, null: false
      add :travel_time, :integer
      add :crew_id, :string
      add :service_type, :string
      add :service_area, :string  # "texas" or "california"
      add :bedrooms, :integer
      add :bathrooms, :integer
      add :square_feet, :integer
      add :customer_address, :string
      add :accuracy_score, :decimal, precision: 5, scale: 4
      add :customer_satisfaction, :integer
      add :route_position, :integer
      add :metadata, :map, default: %{}

      timestamps(type: :utc_datetime)
    end

    # Create indexes for job_performance
    create unique_index(:job_performance, [:hcp_job_id])
    create index(:job_performance, [:service_area, :crew_id, :inserted_at])
    create index(:job_performance, [:service_area, :inserted_at])
    create index(:job_performance, [:crew_id, :inserted_at])

    # Create performance_metrics table
    create table(:performance_metrics, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :metric_type, :string, null: false
      add :entity_id, :string, null: false
      add :time_period, :string, null: false
      add :service_area, :string, null: false
      add :metric_value, :decimal, precision: 10, scale: 4
      add :metadata, :map, default: %{}
      add :calculated_at, :utc_datetime, null: false

      timestamps(type: :utc_datetime)
    end

    # Create indexes for performance_metrics
    create index(:performance_metrics, [:service_area, :metric_type, :calculated_at])
    create index(:performance_metrics, [:entity_id, :metric_type, :time_period, :calculated_at])
    create index(:performance_metrics, [:metric_type, :time_period, :service_area])
  end
end
