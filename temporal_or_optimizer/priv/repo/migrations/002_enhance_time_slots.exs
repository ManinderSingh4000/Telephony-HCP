defmodule MyApp.Repo.Migrations.EnhanceTimeSlots do
  use Ecto.Migration

  def up do
    # Employees table (enhanced from original)
    create table(:employees, primary_key: false) do
      add :id, :string, primary_key: true  # HCP employee ID
      add :first_name, :string, null: false
      add :last_name, :string, null: false
      add :email, :string
      add :mobile_number, :string
      add :active, :boolean, default: true, null: false
      add :service_area, :string, null: false  # CRITICAL: Territory isolation
      add :skills, {:array, :string}, default: []
      add :hcp_data, :map, default: %{}
      add :last_synced_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    # Territory constraint for employees
    create constraint(:employees, :employee_service_area_check,
      check: "service_area IN ('texas', 'california')")

    # Employee indexes
    create unique_index(:employees, [:email], name: :employees_unique_email)
    create index(:employees, [:service_area, :active], name: :idx_employees_territory_active)
    create index(:employees, [:skills], using: :gin, name: :idx_employees_skills)

    # Enhanced time slots table with route optimization and territory tracking
    create table(:time_slots, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :employee_id, references(:employees, type: :string, on_delete: :delete_all), null: false
      add :date, :date, null: false
      add :start_time, :time, null: false
      add :end_time, :time, null: false
      add :duration_minutes, :integer, null: false
      add :status, :string, null: false  # "available", "reserved", "booked", "blocked"
      add :slot_type, :string, null: false  # "work_hours", "break", "travel_buffer"

      # Booking information
      add :job_id, :string  # HCP job ID
      add :customer_id, :string  # HCP customer ID
      add :appointment_id, :string  # HCP appointment ID
      add :reservation_id, :binary_id  # Temporary reservation ID
      add :reservation_expires_at, :utc_datetime
      add :customer_address, :string
      add :service_type, :string
      add :estimated_duration, :integer  # minutes

      # Route optimization fields (NEW)
      add :route_position, :integer  # Position in daily route (1, 2, 3, 4)
      add :daily_route_id, :string   # Daily route identifier
      add :travel_time_from_previous, :integer  # minutes

      # Territory and ML fields (NEW)
      add :service_area, :string     # CRITICAL: inherited from employee
      add :dspy_confidence, :decimal, precision: 5, scale: 3  # DSPy confidence score
      add :quote_id, :string         # Link to quote/pricing

      # Metadata
      add :created_by, :string, default: "system"
      add :metadata, :map, default: %{}
      add :last_updated_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    # Critical constraints for time slots
    create constraint(:time_slots, :slot_status_check,
      check: "status IN ('available', 'reserved', 'booked', 'blocked')")
    create constraint(:time_slots, :slot_type_check,
      check: "slot_type IN ('work_hours', 'break', 'travel_buffer')")
    create constraint(:time_slots, :service_area_check,
      check: "service_area IN ('texas', 'california')")
    create constraint(:time_slots, :route_position_check,
      check: "route_position IS NULL OR (route_position >= 1 AND route_position <= 4)")

    # Critical unique constraint - prevent double booking
    create unique_index(:time_slots, [:employee_id, :date, :start_time],
      name: :time_slots_unique_employee_datetime)

    # Performance indexes for territory isolation and route optimization
    create index(:time_slots, [:employee_id, :date], name: :idx_time_slots_employee_date)
    create index(:time_slots, [:service_area, :date, :status], name: :idx_time_slots_territory_date_status)
    create index(:time_slots, [:status], name: :idx_time_slots_status)
    create index(:time_slots, [:reservation_expires_at], name: :idx_time_slots_reservation_expiry)
    create index(:time_slots, [:job_id], name: :idx_time_slots_hcp_job)
    create index(:time_slots, [:daily_route_id], name: :idx_time_slots_route)
    create index(:time_slots, [:route_position], name: :idx_time_slots_route_position)

    # Time-off events table
    create table(:time_off_events, primary_key: false) do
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

    # Time off indexes
    create index(:time_off_events, [:employee_id])
    create index(:time_off_events, [:start_datetime, :end_datetime])
    create unique_index(:time_off_events, [:hcp_event_id],
      where: "hcp_event_id IS NOT NULL", name: :time_off_events_unique_hcp_id)
  end

  def down do
    drop table(:time_off_events)
    drop table(:time_slots)
    drop table(:employees)
  end
end
