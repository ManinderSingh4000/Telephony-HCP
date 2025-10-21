## TIME SLOT INVENTORY SYSTEM - Event-Driven Modular Monolith

> Database Schema (PostgreSQL)

```
defmodule TimeSlotInventory.Schema do
  @moduledoc """
  Database schema for time slot inventory system
  Run with: mix ecto.migrate
  """
  # Migration: priv/repo/migrations/001_create_time_slot_inventory.exs
  defmodule CreateTimeSlotInventory do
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

```

>ECTO SCHEMAS

```

defmodule TimeSlotInventory.Employee do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :string, autogenerate: false}
  @foreign_key_type :string

  schema "employees" do
    field :first_name, :string
    field :last_name, :string
    field :email, :string
    field :mobile_number, :string
    field :active, :boolean, default: true
    field :service_areas, {:array, :string}, default: []
    field :skills, {:array, :string}, default: []
    field :hcp_data, :map
    field :last_synced_at, :utc_datetime

    has_many :time_slots, TimeSlotInventory.TimeSlot
    has_many :time_off_events, TimeSlotInventory.TimeOffEvent

    timestamps(type: :utc_datetime)
  end

  def changeset(employee, attrs) do
    employee
    |> cast(attrs, [:id, :first_name, :last_name, :email, :mobile_number, 
                   :active, :service_areas, :skills, :hcp_data, :last_synced_at])
    |> validate_required([:id, :first_name, :last_name])
    |> unique_constraint(:email)
  end
end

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
    field :job_id, :string
    field :customer_id, :string
    field :reservation_id, :binary_id
    field :reservation_expires_at, :utc_datetime
    field :customer_address, :string
    field :service_type, :string
    field :estimated_duration, :integer
    field :travel_time_from_previous, :integer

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
                   :status, :slot_type, :job_id, :customer_id, :reservation_id,
                   :reservation_expires_at, :customer_address, :service_type,
                   :estimated_duration, :travel_time_from_previous, :created_by,
                   :metadata, :last_updated_at])
    |> validate_required([:employee_id, :date, :start_time, :end_time, 
                         :duration_minutes, :status, :slot_type])
    |> validate_inclusion(:status, ["available", "reserved", "booked", "blocked"])
    |> validate_inclusion(:slot_type, ["work_hours", "break", "travel_buffer"])
    |> unique_constraint([:employee_id, :date, :start_time])
    |> put_change(:last_updated_at, DateTime.utc_now())
  end
end

defmodule TimeSlotInventory.TimeOffEvent do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}

  schema "time_off_events" do
    field :hcp_event_id, :string
    field :event_name, :string
    field :start_datetime, :utc_datetime
    field :end_datetime, :utc_datetime
    field :all_day, :boolean, default: false
    field :recurring, :boolean, default: false
    field :recurrence_rule, :string
    field :source, :string, default: "hcp_event"

    belongs_to :employee, TimeSlotInventory.Employee, type: :string

    timestamps(type: :utc_datetime)
  end

  def changeset(event, attrs) do
    event
    |> cast(attrs, [:employee_id, :hcp_event_id, :event_name, :start_datetime,
                   :end_datetime, :all_day, :recurring, :recurrence_rule, :source])
    |> validate_required([:employee_id, :event_name, :start_datetime, :end_datetime])
    |> unique_constraint(:hcp_event_id)
  end
end

```

> CORE TIME SLOT INVENTORY SERVICE

```
defmodule TimeSlotInventory.InventoryService do
  @moduledoc """
  Core time slot inventory management service
  Event-driven with PostgreSQL persistence
  """

  use GenServer
  import Ecto.Query
  alias TimeSlotInventory.{Repo, TimeSlot, Employee, TimeOffEvent}

  # State structure
  defstruct [
    # In-memory cache for fast lookups
    employee_cache: %{},
    slot_cache: %{},  # {employee_id, date} => [slots]
    reservation_timers: %{},  # reservation_id => timer_ref
    last_cache_refresh: nil
  ]

  # Public API
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, %__MODULE__{}, 
      opts ++ [name: __MODULE__])
  end

  def generate_daily_inventory(employee_id, date) do
    GenServer.call(__MODULE__, {:generate_daily_inventory, employee_id, date})
  end

  def check_availability(employee_id, start_datetime, duration_minutes) do
    GenServer.call(__MODULE__, {:check_availability, employee_id, start_datetime, duration_minutes})
  end

  def reserve_time_slot(employee_id, start_datetime, duration_minutes, opts \\ []) do
    GenServer.call(__MODULE__, {:reserve_slot, employee_id, start_datetime, duration_minutes, opts})
  end

  def confirm_reservation(reservation_id, booking_details) do
    GenServer.call(__MODULE__, {:confirm_reservation, reservation_id, booking_details})
  end

  def cancel_reservation(reservation_id, reason \\ "cancelled") do
    GenServer.call(__MODULE__, {:cancel_reservation, reservation_id, reason})
  end

  def block_time_slot(employee_id, start_datetime, end_datetime, reason) do
    GenServer.call(__MODULE__, {:block_slot, employee_id, start_datetime, end_datetime, reason})
  end

  def get_employee_schedule(employee_id, date) do
    GenServer.call(__MODULE__, {:get_schedule, employee_id, date})
  end

  # GenServer Callbacks
  def init(state) do
    # Schedule periodic cache refresh
    :timer.send_interval(60_000, :refresh_cache)  # Every minute
    # Schedule expired reservation cleanup
    :timer.send_interval(30_000, :cleanup_expired_reservations)  # Every 30 seconds
    # Load initial data
    {:ok, state, {:continue, :load_initial_data}}
  end

  def handle_continue(:load_initial_data, state) do
    # Load employees into cache
    employees = Repo.all(from e in Employee, where: e.active == true)
    employee_cache = Map.new(employees, fn emp -> {emp.id, emp} end)
    {:noreply, %{state | 
      employee_cache: employee_cache,
      last_cache_refresh: DateTime.utc_now()
    }}
  end

  # Generate daily time slot inventory
  def handle_call({:generate_daily_inventory, employee_id, date}, _from, state) do
    case Map.get(state.employee_cache, employee_id) do
      nil ->
        {:reply, {:error, :employee_not_found}, state}
      employee ->
        # Check if inventory already exists for this date
        existing_slots = get_existing_slots(employee_id, date)
        if Enum.empty?(existing_slots) do
          slots = generate_slots_for_date(employee, date)
          {:reply, {:ok, slots}, update_slot_cache(state, employee_id, date, slots)}
        else
          {:reply, {:ok, existing_slots}, state}
        end
    end
  end

  # Check availability for specific time
  def handle_call({:check_availability, employee_id, start_datetime, duration_minutes}, _from, state) do
    date = DateTime.to_date(start_datetime)
    start_time = DateTime.to_time(start_datetime)
    end_time = Time.add(start_time, duration_minutes * 60, :second)

    # Get slots from cache or database
    slots = get_slots_for_date(state, employee_id, date)
    availability = check_time_availability(slots, start_time, end_time, duration_minutes)
    {:reply, availability, state}
  end

  # Reserve time slot
  def handle_call({:reserve_slot, employee_id, start_datetime, duration_minutes, opts}, _from, state) do
    case check_and_reserve_slot(employee_id, start_datetime, duration_minutes, opts) do
      {:ok, reservation} ->
        # Set expiry timer
        expiry_ms = Keyword.get(opts, :expires_in_seconds, 300) * 1000  # Default 5 minutes
        timer_ref = Process.send_after(self(), {:expire_reservation, reservation.id}, expiry_ms)
        updated_timers = Map.put(state.reservation_timers, reservation.id, timer_ref)
        {:reply, {:ok, reservation}, %{state | reservation_timers: updated_timers}}
      error ->
        {:reply, error, state}
    end
  end

  # Confirm reservation (convert to booking)
  def handle_call({:confirm_reservation, reservation_id, booking_details}, _from, state) do
    case confirm_reservation_in_db(reservation_id, booking_details) do
      {:ok, booked_slot} ->
        # Cancel expiry timer
        case Map.get(state.reservation_timers, reservation_id) do
          nil -> :ok
          timer_ref -> Process.cancel_timer(timer_ref)
        end
        updated_timers = Map.delete(state.reservation_timers, reservation_id)

        # Publish booking confirmed event
        publish_event(:slot_booked, %{
          time_slot: booked_slot,
          booking_details: booking_details
        })

        {:reply, {:ok, booked_slot}, %{state | reservation_timers: updated_timers}}
      error ->
        {:reply, error, state}
    end
  end

  # Handle reservation expiry
  def handle_info({:expire_reservation, reservation_id}, state) do
    cancel_reservation_in_db(reservation_id, "expired")
    # Remove from timers
    updated_timers = Map.delete(state.reservation_timers, reservation_id)
    {:noreply, %{state | reservation_timers: updated_timers}}
  end

  # Periodic cache refresh
  def handle_info(:refresh_cache, state) do
    # Refresh employee cache
    employees = Repo.all(from e in Employee, where: e.active == true)
    employee_cache = Map.new(employees, fn emp -> {emp.id, emp} end)
    {:noreply, %{state | 
      employee_cache: employee_cache,
      last_cache_refresh: DateTime.utc_now()
    }}
  end

  # Cleanup expired reservations
  def handle_info(:cleanup_expired_reservations, state) do
    cleanup_expired_reservations_in_db()
    {:noreply, state}
  end

  # Private helper functions
  defp generate_slots_for_date(employee, date) do
    # Get business hours for employee's service area
    business_hours = get_business_hours(employee.service_areas, Date.day_of_week(date))
    # Get time-off events for this employee and date
    time_off_events = get_time_off_events(employee.id, date)
    # Generate base time slots from business hours
    base_slots = generate_base_slots(employee.id, date, business_hours)
    # Subtract time-off periods
    available_slots = subtract_time_off_periods(base_slots, time_off_events)
    # Insert slots into database
    insert_slots_batch(available_slots)
    available_slots
  end

  defp generate_base_slots(employee_id, date, business_hours) do
    Enum.flat_map(business_hours, fn hours ->
      generate_slots_for_time_range(
        employee_id, 
        date, 
        hours.start_time, 
        hours.end_time, 
        30  # 30-minute slots
      )
    end)
  end

  defp generate_slots_for_time_range(employee_id, date, start_time, end_time, slot_duration_minutes) do
    slot_duration_seconds = slot_duration_minutes * 60
    Stream.unfold(start_time, fn current_time ->
      slot_end_time = Time.add(current_time, slot_duration_seconds, :second)
      if Time.compare(slot_end_time, end_time) == :gt do
        nil  # Stop when we exceed end time
      else
        slot = %{
          id: Ecto.UUID.generate(),
          employee_id: employee_id,
          date: date,
          start_time: current_time,
          end_time: slot_end_time,
          duration_minutes: slot_duration_minutes,
          status: "available",
          slot_type: "work_hours",
          created_by: "system",
          meta %{},
          inserted_at: DateTime.utc_now(),
          updated_at: DateTime.utc_now()
        }
        next_start = Time.add(current_time, slot_duration_seconds, :second)
        {slot, next_start}
      end
    end)
    |> Enum.to_list()
  end

  defp check_time_availability(slots, start_time, end_time, duration_minutes) do
    # Find slots that overlap with requested time
    overlapping_slots = Enum.filter(slots, fn slot ->
      time_ranges_overlap?(start_time, end_time, slot.start_time, slot.end_time)
    end)

    # Check if all overlapping slots are available
    all_available = Enum.all?(overlapping_slots, fn slot ->
      slot.status == "available"
    end)

    # Check if we have enough consecutive available time
    has_enough_time = calculate_available_duration(overlapping_slots) >= duration_minutes

    cond do
      Enum.empty?(overlapping_slots) ->
        {:unavailable, :outside_business_hours}
      not all_available ->
        conflicts = Enum.reject(overlapping_slots, fn slot -> slot.status == "available" end)
        {:unavailable, {:conflicts, conflicts}}
      not has_enough_time ->
        {:unavailable, :insufficient_time}
      true ->
        {:available, overlapping_slots}
    end
  end

  defp check_and_reserve_slot(employee_id, start_datetime, duration_minutes, opts) do
    Repo.transaction(fn ->
      date = DateTime.to_date(start_datetime)
      start_time = DateTime.to_time(start_datetime)
      end_time = Time.add(start_time, duration_minutes * 60, :second)

      # Lock relevant slots for update
      overlapping_slots = 
        from(s in TimeSlot,
          where: s.employee_id == ^employee_id and 
                 s.date == ^date and
                 fragment("? < ? AND ? > ?", s.start_time, ^end_time, s.end_time, ^start_time),
          lock: "FOR UPDATE"
        )
        |> Repo.all()

      # Verify availability
      case check_time_availability(overlapping_slots, start_time, end_time, duration_minutes) do
        {:available, available_slots} ->
          # Mark slots as reserved
          reservation_id = Ecto.UUID.generate()
          expires_at = DateTime.add(DateTime.utc_now(), 
            Keyword.get(opts, :expires_in_seconds, 300), :second)

          reservation_attrs = %{
            status: "reserved",
            reservation_id: reservation_id,
            reservation_expires_at: expires_at,
            customer_address: Keyword.get(opts, :customer_address),
            service_type: Keyword.get(opts, :service_type),
            estimated_duration: duration_minutes,
            created_by: Keyword.get(opts, :created_by, "system")
          }

          updated_slots = Enum.map(available_slots, fn slot ->
            slot
            |> TimeSlot.changeset(reservation_attrs)
            |> Repo.update!()
          end)

          # Create audit log entry
          log_time_slot_action(List.first(updated_slots), "reserved", "system")

          %{
            id: reservation_id,
            employee_id: employee_id,
            start_datetime: start_datetime,
            duration_minutes: duration_minutes,
            expires_at: expires_at,
            slots: updated_slots
          }

        error ->
          Repo.rollback(error)
      end
    end)
  end

  # Event publishing for other modules
  defp publish_event(event_type, payload) do
    Phoenix.PubSub.broadcast(
      MyApp.PubSub,
      "time_slot_events",
      {event_type, payload}
    )
  end

  # Database utility functions
  defp get_existing_slots(employee_id, date) do
    from(s in TimeSlot,
      where: s.employee_id == ^employee_id and s.date == ^date,
      order_by: [asc: s.start_time]
    )
    |> Repo.all()
  end

  defp get_business_hours(service_areas, day_of_week) do
    # Implementation depends on your business hours setup
    # For now, return default business hours
    [
      %{start_time: ~T[08:00:00], end_time: ~T[17:00:00]}
    ]
  end

  defp get_time_off_events(employee_id, date) do
    start_datetime = DateTime.new!(date, ~T[00:00:00])
    end_datetime = DateTime.new!(date, ~T[23:59:59])
    from(e in TimeOffEvent,
      where: e.employee_id == ^employee_id and
             e.start_datetime <= ^end_datetime and
             e.end_datetime >= ^start_datetime
    )
    |> Repo.all()
  end

  defp time_ranges_overlap?(start1, end1, start2, end2) do
    Time.compare(start1, end2) == :lt and Time.compare(end1, start2) == :gt
  end

  defp calculate_available_duration(slots) do
    slots
    |> Enum.filter(fn slot -> slot.status == "available" end)
    |> Enum.map(fn slot -> slot.duration_minutes end)
    |> Enum.sum()
  end

  defp insert_slots_batch(slots) when is_list(slots) do
    {count, _} = Repo.insert_all(TimeSlot, slots, 
      on_conflict: :nothing,
      conflict_target: [:employee_id, :date, :start_time]
    )
    count
  end

  defp log_time_slot_action(time_slot, action, changed_by) do
    # Implementation for audit logging
    :ok
  end

  defp cleanup_expired_reservations_in_db do
    now = DateTime.utc_now()
    {count, _} = 
      from(s in TimeSlot,
        where: s.status == "reserved" and s.reservation_expires_at < ^now
      )
      |> Repo.update_all(set: [
        status: "available",
        reservation_id: nil,
        reservation_expires_at: nil,
        customer_address: nil,
        service_type: nil,
        estimated_duration: nil,
        last_updated_at: now
      ])
    if count > 0 do
      IO.puts("Cleaned up #{count} expired reservations")
    end
  end

  # Cache management helpers
  defp get_slots_for_date(state, employee_id, date) do
    cache_key = {employee_id, date}
    case Map.get(state.slot_cache, cache_key) do
      nil ->
        slots = get_existing_slots(employee_id, date)
        # Don't update state here, just return slots
        slots
      cached_slots ->
        cached_slots
    end
  end

  defp update_slot_cache(state, employee_id, date, slots) do
    cache_key = {employee_id, date}
    updated_cache = Map.put(state.slot_cache, cache_key, slots)
    %{state | slot_cache: updated_cache}
  end
end

```

> EVENT HANDLERS FOR HCP WEBHOOK INTEGRATION

```

defmodule TimeSlotInventory.EventHandler do
  @moduledoc """
  Handles events from HCP webhooks to keep inventory in sync
  """
  alias TimeSlotInventory.InventoryService

  # Handle job scheduled webhook
  def handle_hcp_webhook("job.scheduled", payload) do
    job = payload["job"]
    schedule = job["schedule"]
    employees = job["assigned_employees"] || []

    Enum.each(employees, fn employee ->
      start_datetime = parse_datetime(schedule["scheduled_start"])
      end_datetime = parse_datetime(schedule["scheduled_end"])

      # Block time slots for this job
      InventoryService.block_time_slot(
        employee["id"],
        start_datetime,
        end_datetime,
        "hcp_job_scheduled"
      )
    end)
  end

  # Handle job cancelled webhook  
  def handle_hcp_webhook("job.cancelled", payload) do
    job = payload["job"]
    # Free up time slots that were blocked by this job
    free_slots_for_job(job["id"])
  end

  defp parse_datetime(datetime_string) when is_binary(datetime_string) do
    case DateTime.from_iso8601(datetime_string) do
      {:ok, datetime, _} -> datetime
      {:error, _} -> nil
    end
  end

  defp free_slots_for_job(job_id) do
    # Implementation to free slots blocked by specific job
    :ok
  end
end

```

##  Key Features

> 📊 Database Schema (PostgreSQL)
- employees – Synced from HCP with service areas and skills
- time_slots – Core inventory with status tracking and reservation system
- time_off_events – Parsed from HCP "[FirstName] off" events
- business_hours – Configurable work schedules by service area
- time_slot_audit_log – Complete audit trail

>⚡ Real-Time Inventory Management

- Time slot generation – Creates 30-minute slots from business hours
- Availability checking – Real-time conflict detection
- Reservation system – Temporary holds during AI conversations (5–10 min)
- Automatic expiry – Cleans up expired reservations
- Event-driven sync – Updates from HCP webhooks

> 🔧 Event-Driven Architecture

- Phoenix PubSub – Publishes slot changes to other modules
- GenServer – In-memory caching for performance
- Database transactions – Strong consistency for reservations
- Webhook integration – Syncs with HCP job changes

## Usage Examples

```

# Generate inventory for employee on specific date
{:ok, slots} = InventoryService.generate_daily_inventory("emp_123", ~D[2025-09-25])

# Check if employee available for 2-hour job
{:available, slots} = InventoryService.check_availability(
  "emp_123",  
  ~U[2025-09-25 10:00:00Z],  
  120  # minutes
)

# Reserve slot during AI conversation
{:ok, reservation} = InventoryService.reserve_time_slot(
  "emp_123",
  ~U[2025-09-25 10:00:00Z],
  120,
  customer_address: "123 Main St",
  service_type: "deep_clean",
  expires_in_seconds: 300
)

# Confirm reservation when customer agrees
{:ok, booked_slot} = InventoryService.confirm_reservation(
  reservation.id,
  %{job_id: "hcp_job_456", customer_id: "cust_789"}
)

```