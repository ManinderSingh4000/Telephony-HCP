defmodule MyApp.Repo.Migrations.CreateCoreTables do
  use Ecto.Migration

  def change do
    # Create crews table with territory isolation
    create table(:crews) do
      add :name, :string, null: false
      add :service_area, :string, null: false
      add :skills, {:array, :string}, default: []
      add :capacity_per_day, :integer, default: 4
      add :active, :boolean, default: true
      add :hcp_employee_id, :string
      add :territory_specific_data, :map, default: %{}

      timestamps()
    end

    create index(:crews, [:service_area, :active])
    create index(:crews, [:hcp_employee_id])

    # Create time_slots table with territory isolation
    create table(:time_slots) do
      add :crew_id, references(:crews, on_delete: :delete_all), null: false
      add :service_area, :string, null: false
      add :date, :date, null: false
      add :start_time, :time, null: false
      add :end_time, :time, null: false
      add :status, :string, default: "available"
      add :booking_id, :string
      add :territory_specific_data, :map, default: %{}

      timestamps()
    end

    create index(:time_slots, [:service_area, :date, :status])
    create index(:time_slots, [:crew_id, :date])
    create index(:time_slots, [:booking_id])

    # Create bookings table
    create table(:bookings) do
      add :customer_name, :string, null: false
      add :customer_phone, :string, null: false
      add :customer_address, :string, null: false
      add :service_area, :string, null: false
      add :service_type, :string, null: false
      add :preferred_datetime, :utc_datetime, null: false
      add :actual_datetime, :utc_datetime
      add :crew_id, references(:crews, on_delete: :nilify)
      add :status, :string, default: "pending"
      add :estimated_duration_minutes, :integer
      add :actual_duration_minutes, :integer
      add :special_requirements, {:array, :string}, default: []
      add :hcp_job_id, :string
      add :dspy_confidence_score, :float
      add :dspy_reasoning, :text
      add :territory_specific_data, :map, default: %{}

      timestamps()
    end

    create index(:bookings, [:service_area, :status])
    create index(:bookings, [:customer_phone])
    create index(:bookings, [:hcp_job_id])
    create index(:bookings, [:preferred_datetime])

    # Create audit_events table for event sourcing
    create table(:audit_events) do
      add :event_type, :string, null: false
      add :service_area, :string, null: false
      add :entity_type, :string, null: false
      add :entity_id, :string, null: false
      add :event_data, :map, null: false
      add :user_id, :string
      add :timestamp, :utc_datetime, null: false
      add :metadata, :map, default: %{}

      timestamps()
    end

    create index(:audit_events, [:service_area, :timestamp])
    create index(:audit_events, [:event_type, :timestamp])
    create index(:audit_events, [:entity_type, :entity_id])

    # Create feature_flags table for FunWithFlags
    create table(:fun_with_flags_toggles, primary_key: false) do
      add :id, :bigserial, primary_key: true
      add :flag_name, :string, null: false
      add :gate_type, :string, null: false
      add :target, :string
      add :enabled, :boolean, null: false

      timestamps()
    end

    create unique_index(:fun_with_flags_toggles, [:flag_name, :gate_type, :target], name: :fwf_flag_gate_target_idx)

    # Create job_performance table for ML training
    create table(:job_performance) do
      add :booking_id, references(:bookings, on_delete: :delete_all), null: false
      add :crew_id, references(:crews, on_delete: :delete_all), null: false
      add :service_area, :string, null: false
      add :service_type, :string, null: false
      add :estimated_duration_minutes, :integer, null: false
      add :actual_duration_minutes, :integer, null: false
      add :customer_satisfaction_score, :float
      add :completion_status, :string, null: false
      add :weather_conditions, :string
      add :traffic_conditions, :string
      add :notes, :text
      add :territory_specific_data, :map, default: %{}

      timestamps()
    end

    create index(:job_performance, [:service_area, :service_type])
    create index(:job_performance, [:crew_id, :created_at])
    create index(:job_performance, [:booking_id])

    # Create webhook_events table
    create table(:webhook_events) do
      add :source, :string, null: false
      add :event_type, :string, null: false
      add :service_area, :string, null: false
      add :payload, :map, null: false
      add :status, :string, default: "pending"
      add :processed_at, :utc_datetime
      add :error_message, :text
      add :retry_count, :integer, default: 0
      add :metadata, :map, default: %{}

      timestamps()
    end

    create index(:webhook_events, [:service_area, :status, :created_at])
    create index(:webhook_events, [:source, :event_type, :status])
  end
end
