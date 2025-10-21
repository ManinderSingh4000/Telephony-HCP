defmodule TimeSlotInventory do
  @moduledoc """
  Database schema and migrations for time slot inventory system
  Run migrations with: mix ecto.migrate
  """

  # Migration: priv/repo/migrations/001_create_time_slot_inventory.exs
  defmodule Schema.CreateTimeSlotInventory do
    use Ecto.Migration
    def up do
      # Employees table (synced from HCP)
      create table(:employees, primary_key: false) do
        add :id, :string, primary_key: true  # HCP employee ID
        add :first_name, :string, null: false
        add :last_name, :string, null: false
        add :email, :string
        add :mobile_number, :string
        add :active, :boolean, default: true
        add :service_areas, {:array, :string}, default: []  # ["texas", "california"]
        add :skills, {:array, :string}, default: []
        add :hcp_data, :map  # Store full HCP employee data
        add :last_synced_at, :utc_datetime
        timestamps(type: :utc_datetime)
      end
      create unique_index(:employees, [:email])
      create index(:employees, [:active])
      create index(:employees, [:service_areas], using: :gin)

      # Time slots inventory table
      create table(:time_slots, primary_key: false) do
        add :id, :binary_id, primary_key: true
        add :employee_id, references(:employees, type: :string, on_delete: :delete_all), null: false
        add :date, :date, null: false
        add :start_time, :time, null: false
        add :end_time, :time, null: false
        add :duration_minutes, :integer, null: false
        add :status, :string, null: false  # "available", "reserved", "booked", "blocked"
        add :slot_type, :string, null: false  # "work_hours", "break", "travel_buffer"

        # Booking information (when status = "booked" or "reserved")
        add :job_id, :string  # HCP job ID
        add :customer_id, :string  # HCP customer ID
        add :reservation_id, :binary_id  # Temporary reservation ID
        add :reservation_expires_at, :utc_datetime
        add :customer_address, :string
        add :service_type, :string
        add :estimated_duration, :integer  # minutes
        add :travel_time_from_previous, :integer  # minutes

        # Metadata
        add :created_by, :string  # "ai_agent", "manual", "sync"
        add :metadata, :map, default: %{}
        add :last_updated_at, :utc_datetime
        timestamps(type: :utc_datetime)
      end

      # Critical indexes for performance
      create unique_index(:time_slots, [:employee_id, :date, :start_time])
      create index(:time_slots, [:employee_id, :date])
      create index(:time_slots, [:status])
      create index(:time_slots, [:reservation_expires_at])
      create index(:time_slots, [:job_id])

      # Business hours template
      create table(:business_hours) do
        add :id, :binary_id, primary_key: true
        add :service_area, :string, null: false  # "texas", "california"
        add :day_of_week, :integer, null: false  # 0 = Sunday, 6 = Saturday
        add :start_time, :time, null: false
        add :end_time, :time, null: false
        add :active, :boolean, default: true
        timestamps(type: :utc_datetime)
      end
      create unique_index(:business_hours, [:service_area, :day_of_week])

      # Time-off events (parsed from HCP events)
      create table(:time_off_events) do
        add :id, :binary_id, primary_key: true
        add :employee_id, references(:employees, type: :string), null: false
        add :hcp_event_id, :string  # Source HCP event ID
        add :event_name, :string, null: false  # "John Off"
        add :start_datetime, :utc_datetime, null: false
        add :end_datetime, :utc_datetime, null: false
        add :all_day, :boolean, default: false
        add :recurring, :boolean, default: false
        add :recurrence_rule, :string  # RRULE if recurring
        add :source, :string, default: "hcp_event"  # "hcp_event", "manual"
        timestamps(type: :utc_datetime)
      end
      create index(:time_off_events, [:employee_id])
      create index(:time_off_events, [:start_datetime, :end_datetime])
      create unique_index(:time_off_events, [:hcp_event_id])

      # Audit log for all time slot changes
      create table(:time_slot_audit_log) do
        add :id, :binary_id, primary_key: true
        add :time_slot_id, references(:time_slots, type: :binary_id)
        add :employee_id, :string, null: false
        add :action, :string, null: false  # "created", "reserved", "booked", "cancelled", "updated"
        add :old_status, :string
        add :new_status, :string
        add :changed_by, :string  # "ai_agent_123", "user_456", "system"
        add :reason, :string
        add :metadata, :map, default: %{}
        timestamps(type: :utc_datetime)
      end
      create index(:time_slot_audit_log, [:time_slot_id])
      create index(:time_slot_audit_log, [:employee_id])
      create index(:time_slot_audit_log, [:action])
      create index(:time_slot_audit_log, [:inserted_at])
    end

    def down do
      drop table(:time_slot_audit_log)
      drop table(:time_off_events)
      drop table(:business_hours)
      drop table(:time_slots)
      drop table(:employees)
    end
  end
end
