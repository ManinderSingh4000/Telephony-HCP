defmodule TimeSlotInventory.TimeSlot do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}

  schema "time_slots" do
    field :date, :date
    field :start_time, :time
    field :end_time, :time
    field :duration_minutes, :integer
    field :status, :string  # "available", "reserved", "booked", "blocked"
    field :slot_type, :string  # "work_hours", "break", "travel_buffer"

    # Booking fields
    field :job_id, :string  # HCP job ID
    field :customer_id, :string  # HCP customer ID
    field :appointment_id, :string  # HCP appointment ID
    field :reservation_id, :binary_id
    field :reservation_expires_at, :utc_datetime
    field :customer_address, :string
    field :service_type, :string
    field :estimated_duration, :integer

    # Route optimization fields
    field :route_position, :integer  # Position in daily route (1, 2, 3, 4)
    field :daily_route_id, :string   # Daily route identifier
    field :travel_time_from_previous, :integer  # Minutes

    # Territory and ML fields
    field :service_area, :string     # CRITICAL: inherited from employee
    field :dspy_confidence, :decimal # DSPy confidence score
    field :quote_id, :string         # Link to quote/pricing

    # Metadata
    field :created_by, :string
    field :metadata, :map, default: %{}
    field :last_updated_at, :utc_datetime

    belongs_to :employee, TimeSlotInventory.Employee, type: :string

    timestamps(type: :utc_datetime)
  end

  def changeset(time_slot, attrs) do
    time_slot
    |> cast(attrs, [:employee_id, :date, :start_time, :end_time, :duration_minutes,
                   :status, :slot_type, :job_id, :customer_id, :appointment_id,
                   :reservation_id, :reservation_expires_at, :customer_address,
                   :service_type, :estimated_duration, :route_position,
                   :daily_route_id, :travel_time_from_previous, :service_area,
                   :dspy_confidence, :quote_id, :created_by, :metadata, :last_updated_at])
    |> validate_required([:employee_id, :date, :start_time, :end_time,
                         :duration_minutes, :status, :slot_type])
    |> validate_inclusion(:status, ["available", "reserved", "booked", "blocked"])
    |> validate_inclusion(:slot_type, ["work_hours", "break", "travel_buffer"])
    |> validate_inclusion(:service_area, ["texas", "california"])
    |> unique_constraint([:employee_id, :date, :start_time])
    |> put_change(:last_updated_at, DateTime.utc_now())
  end
end
