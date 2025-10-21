defmodule TimeSlotInventory.InventoryService do
  @moduledoc """
  Core time slot inventory management service with territory isolation

  Business Rules:
  - Texas crews NEVER work California jobs (and vice versa)
  - Crew IDs map to HCP employee IDs for webhook sync
  - Route positions tracked for OR-Tools optimization
  - Complete audit trail via Phoenix PubSub
  """

  use GenServer
  import Ecto.Query
  require Logger

  alias TimeSlotInventory.{Repo, TimeSlot, Employee, TimeOffEvent, CrewMember}
  alias AuditLogging
  alias CrewManagement

  # Enhanced state structure with territory caches
  defstruct [
    # Territory-specific in-memory caches for fast lookups
    employee_cache_tx: %{},       # Texas employees
    employee_cache_ca: %{},       # California employees
    slot_cache: %{},              # {employee_id, date} => [slots]
    reservation_timers: %{},      # reservation_id => timer_ref
    crew_hcp_mapping: %{},        # crew_id => [hcp_employee_id1, hcp_employee_id2]
    double_booking_warnings: %{}, # Track potential conflicts
    webhook_sync_status: %{},     # Track webhook processing status
    last_cache_refresh: nil,
    territory_stats: %{           # Track stats per territory
      texas: %{slots_generated: 0, reservations: 0, conflicts: 0},
      california: %{slots_generated: 0, reservations: 0, conflicts: 0}
    }
  ]

  # Public API
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, %__MODULE__{},
      opts ++ [name: __MODULE__])
  end

  @doc """
  Generate daily inventory for employee with territory validation
  """
  def generate_daily_inventory(employee_id, date, service_area \\ nil) do
    GenServer.call(__MODULE__, {:generate_daily_inventory, employee_id, date, service_area})
  end

  @doc """
  Check availability with territory filtering
  """
  def check_availability(employee_id, start_datetime, duration_minutes, opts \\ []) do
    GenServer.call(__MODULE__, {:check_availability, employee_id, start_datetime, duration_minutes, opts})
  end

  @doc """
  Reserve time slot with enhanced metadata for route optimization
  """
  def reserve_time_slot(employee_id, start_datetime, duration_minutes, opts \\ []) do
    GenServer.call(__MODULE__, {:reserve_slot, employee_id, start_datetime, duration_minutes, opts})
  end

  @doc """
  Confirm reservation with HCP job mapping
  """
  def confirm_reservation(reservation_id, booking_details) do
    GenServer.call(__MODULE__, {:confirm_reservation, reservation_id, booking_details})
  end

  @doc """
  Cancel reservation with audit trail
  """
  def cancel_reservation(reservation_id, reason \\ "cancelled") do
    GenServer.call(__MODULE__, {:cancel_reservation, reservation_id, reason})
  end

  @doc """
  Get employee schedule with GraphQL-friendly format
  """
  def get_employee_schedule(employee_id, date) do
    GenServer.call(__MODULE__, {:get_schedule, employee_id, date})
  end

  @doc """
  Sync HCP appointment from webhook
  """
  def sync_hcp_appointment(appointment_data) do
    GenServer.call(__MODULE__, {:sync_hcp_appointment, appointment_data})
  end

  @doc """
  Block time slot for maintenance/time-off
  """
  def block_time_slot(employee_id, start_datetime, end_datetime, reason, service_area \\ nil) do
    GenServer.call(__MODULE__, {:block_slot, employee_id, start_datetime, end_datetime, reason, service_area})
  end

  @doc """
  Get territory-specific availability statistics
  """
  def get_territory_stats(service_area) do
    GenServer.call(__MODULE__, {:get_territory_stats, service_area})
  end

  @doc """
  Check for potential double-booking conflicts
  """
  def check_double_booking_warnings(employee_id, date) do
    GenServer.call(__MODULE__, {:check_double_booking_warnings, employee_id, date})
  end

  # GenServer Callbacks
  def init(state) do
    # Schedule periodic cache refresh
    :timer.send_interval(60_000, :refresh_cache)  # Every minute

    # Schedule expired reservation cleanup
    :timer.send_interval(30_000, :cleanup_expired_reservations)  # Every 30 seconds

    # Subscribe to HCP webhook events
    Phoenix.PubSub.subscribe(MyApp.PubSub, "hcp_webhooks")
    Phoenix.PubSub.subscribe(MyApp.PubSub, "crew_updates")

    # Load initial data with territory separation
    {:ok, state, {:continue, :load_initial_data}}
  end

  def handle_continue(:load_initial_data, state) do
    # Load employees separated by territory
    texas_employees = load_territory_employees("texas")
    california_employees = load_territory_employees("california")

    employee_cache_tx = Map.new(texas_employees, fn emp -> {emp.id, emp} end)
    employee_cache_ca = Map.new(california_employees, fn emp -> {emp.id, emp} end)

    # Load crew to HCP employee mapping
    crew_mapping = load_crew_hcp_mapping()

    {:noreply, %{state |
      employee_cache_tx: employee_cache_tx,
      employee_cache_ca: employee_cache_ca,
      crew_hcp_mapping: crew_mapping,
      last_cache_refresh: DateTime.utc_now()
    }}
  end

  # Generate daily time slot inventory with territory validation
  def handle_call({:generate_daily_inventory, employee_id, date, service_area}, _from, state) do
    # Validate employee exists in correct territory
    employee = find_employee_in_caches(state, employee_id)

    case employee do
      nil ->
        {:reply, {:error, :employee_not_found}, state}

      emp when service_area != nil and emp.service_area != service_area ->
        Logger.warn("Territory mismatch: Employee #{employee_id} in #{emp.service_area}, requested #{service_area}")
        {:reply, {:error, :territory_mismatch}, state}

      emp ->
        # Check if inventory already exists for this date
        existing_slots = get_existing_slots(employee_id, date)

        if Enum.empty?(existing_slots) do
          slots = generate_slots_for_date(emp, date)

          # Update territory stats
          updated_stats = increment_territory_stat(state.territory_stats, emp.service_area, :slots_generated, length(slots))

          # Publish event
          publish_inventory_event(:slots_generated, %{
            employee_id: employee_id,
            date: date,
            service_area: emp.service_area,
            slot_count: length(slots)
          })

          {:reply, {:ok, slots}, %{state |
            territory_stats: updated_stats,
            slot_cache: update_slot_cache(state.slot_cache, employee_id, date, slots)
          }}
        else
          {:reply, {:ok, existing_slots}, state}
        end
    end
  end

  # Check availability with enhanced conflict detection
  def handle_call({:check_availability, employee_id, start_datetime, duration_minutes, opts}, _from, state) do
    employee = find_employee_in_caches(state, employee_id)

    case employee do
      nil ->
        {:reply, {:error, :employee_not_found}, state}

      emp ->
        date = DateTime.to_date(start_datetime)
        start_time = DateTime.to_time(start_datetime)
        end_time = Time.add(start_time, duration_minutes * 60, :second)

        # Get slots from cache or database
        slots = get_slots_for_date(state, employee_id, date)

        # Check availability with double-booking detection
        availability_result = check_time_availability_enhanced(slots, start_time, end_time, duration_minutes, opts)

        # Log potential conflicts for dashboard warnings
        case availability_result do
          {:unavailable, {:conflicts, conflicts}} ->
            log_double_booking_warning(state, employee_id, start_datetime, conflicts)
          _ -> :ok
        end

        {:reply, availability_result, state}
    end
  end

  # Reserve time slot with enhanced metadata
  def handle_call({:reserve_slot, employee_id, start_datetime, duration_minutes, opts}, _from, state) do
    employee = find_employee_in_caches(state, employee_id)

    case employee do
      nil ->
        {:reply, {:error, :employee_not_found}, state}

      emp ->
        case check_and_reserve_slot_enhanced(employee_id, start_datetime, duration_minutes, opts, emp.service_area) do
          {:ok, reservation} ->
            # Set expiry timer
            expiry_ms = Keyword.get(opts, :expires_in_seconds, 300) * 1000  # Default 5 minutes
            timer_ref = Process.send_after(self(), {:expire_reservation, reservation.id}, expiry_ms)

            updated_timers = Map.put(state.reservation_timers, reservation.id, timer_ref)

            # Update territory stats
            updated_stats = increment_territory_stat(state.territory_stats, emp.service_area, :reservations, 1)

            # Publish reservation event
            publish_inventory_event(:slot_reserved, %{
              reservation_id: reservation.id,
              employee_id: employee_id,
              service_area: emp.service_area,
              start_time: start_datetime,
              duration: duration_minutes,
              route_position: Keyword.get(opts, :route_position),
              created_by: Keyword.get(opts, :created_by, "system")
            })

            {:reply, {:ok, reservation}, %{state |
              reservation_timers: updated_timers,
              territory_stats: updated_stats
            }}

          error ->
            {:reply, error, state}
        end
    end
  end

  # Confirm reservation with HCP job mapping
  def handle_call({:confirm_reservation, reservation_id, booking_details}, _from, state) do
    case confirm_reservation_in_db_enhanced(reservation_id, booking_details) do
      {:ok, booked_slot} ->
        # Cancel expiry timer
        case Map.get(state.reservation_timers, reservation_id) do
          nil -> :ok
          timer_ref -> Process.cancel_timer(timer_ref)
        end

        updated_timers = Map.delete(state.reservation_timers, reservation_id)

        # Publish booking confirmed event
        publish_inventory_event(:slot_booked, %{
          time_slot: booked_slot,
          booking_details: booking_details,
          hcp_job_id: booking_details[:job_id],
          hcp_customer_id: booking_details[:customer_id]
        })

        # Update cache
        updated_cache = invalidate_slot_cache_for_employee(state.slot_cache, booked_slot.employee_id, booked_slot.date)

        {:reply, {:ok, booked_slot}, %{state |
          reservation_timers: updated_timers,
          slot_cache: updated_cache
        }}

      error ->
        {:reply, error, state}
    end
  end

  # Sync HCP appointment from webhook
  def handle_call({:sync_hcp_appointment, appointment_data}, _from, state) do
    Logger.info("Syncing HCP appointment: #{appointment_data["id"]}")

    # Extract employee IDs from dispatched_employees_ids
    hcp_employee_ids = appointment_data["dispatched_employees_ids"] || []

    # Find local crew from HCP employee mapping
    crew_id = find_crew_by_hcp_employees(state.crew_hcp_mapping, hcp_employee_ids)

    case crew_id do
      nil ->
        Logger.warn("No crew found for HCP employees: #{inspect(hcp_employee_ids)}")
        {:reply, {:error, :crew_not_found}, state}

      crew_id ->
        # Update or create time slots based on HCP appointment
        sync_result = sync_appointment_to_slots(appointment_data, crew_id)

        # Update webhook sync status
        updated_status = Map.put(state.webhook_sync_status, appointment_data["id"], %{
          synced_at: DateTime.utc_now(),
          crew_id: crew_id,
          result: sync_result
        })

        # Publish sync event
        publish_inventory_event(:hcp_appointment_synced, %{
          hcp_appointment_id: appointment_data["id"],
          crew_id: crew_id,
          sync_result: sync_result
        })

        {:reply, sync_result, %{state | webhook_sync_status: updated_status}}
    end
  end

  # Get territory-specific statistics
  def handle_call({:get_territory_stats, service_area}, _from, state) do
    stats = Map.get(state.territory_stats, String.to_atom(service_area), %{})
    {:reply, {:ok, stats}, state}
  end

  # Check for double-booking warnings
  def handle_call({:check_double_booking_warnings, employee_id, date}, _from, state) do
    warnings = get_double_booking_warnings_for_employee(state, employee_id, date)
    {:reply, {:ok, warnings}, state}
  end

  # Handle reservation expiry
  def handle_info({:expire_reservation, reservation_id}, state) do
    cancel_reservation_in_db(reservation_id, "expired")

    # Publish expiry event
    publish_inventory_event(:reservation_expired, %{
      reservation_id: reservation_id,
      expired_at: DateTime.utc_now()
    })

    # Remove from timers
    updated_timers = Map.delete(state.reservation_timers, reservation_id)

    {:noreply, %{state | reservation_timers: updated_timers}}
  end

  # Handle HCP webhook events
  def handle_info({:hcp_webhook, "appointment.updated", payload}, state) do
    # Queue sync job to avoid blocking GenServer
    %{action: "sync_appointment", payload: payload}
    |> HCPSyncJob.new()
    |> Oban.insert()

    {:noreply, state}
  end

  def handle_info({:hcp_webhook, "job.completed", payload}, state) do
    # Extract performance data for ML learning
    job_data = payload["job"]
    work_timestamps = job_data["work_timestamps"]

    # Store completion data for DSPy training
    if work_timestamps do
      AuditLogging.log_job_completion(job_data)
    end

    {:noreply, state}
  end

  # Periodic cache refresh
  def handle_info(:refresh_cache, state) do
    # Refresh employee caches per territory
    texas_employees = load_territory_employees("texas")
    california_employees = load_territory_employees("california")

    employee_cache_tx = Map.new(texas_employees, fn emp -> {emp.id, emp} end)
    employee_cache_ca = Map.new(california_employees, fn emp -> {emp.id, emp} end)

    # Refresh crew mapping
    crew_mapping = load_crew_hcp_mapping()

    {:noreply, %{state |
      employee_cache_tx: employee_cache_tx,
      employee_cache_ca: employee_cache_ca,
      crew_hcp_mapping: crew_mapping,
      last_cache_refresh: DateTime.utc_now()
    }}
  end

  # Cleanup expired reservations
  def handle_info(:cleanup_expired_reservations, state) do
    cleanup_expired_reservations_in_db()
    {:noreply, state}
  end

  # Private helper functions enhanced for territories

  defp find_employee_in_caches(state, employee_id) do
    case Map.get(state.employee_cache_tx, employee_id) do
      nil -> Map.get(state.employee_cache_ca, employee_id)
      employee -> employee
    end
  end

  defp load_territory_employees(service_area) do
    from(e in Employee,
      where: e.active == true and e.service_area == ^service_area
    )
    |> Repo.all()
  end

  defp load_crew_hcp_mapping do
    # Load crew to HCP employee ID mapping from CrewMember table
    crew_members = from(cm in CrewMember,
      join: c in assoc(cm, :crew),
      where: c.active == true,
      select: {c.id, cm.hcp_employee_id}
    )
    |> Repo.all()

    # Group by crew_id
    Enum.group_by(crew_members, fn {crew_id, _} -> crew_id end, fn {_, hcp_id} -> hcp_id end)
  end

  defp find_crew_by_hcp_employees(crew_mapping, hcp_employee_ids) do
    # Find crew that has any of these HCP employees
    Enum.find_value(crew_mapping, fn {crew_id, crew_hcp_ids} ->
      if Enum.any?(hcp_employee_ids, fn id -> id in crew_hcp_ids end) do
        crew_id
      end
    end)
  end

  defp check_time_availability_enhanced(slots, start_time, end_time, duration_minutes, opts) do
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

    # Enhanced conflict detection
    conflicts = if not all_available do
      Enum.reject(overlapping_slots, fn slot -> slot.status == "available" end)
    else
      []
    end

    cond do
      Enum.empty?(overlapping_slots) ->
        {:unavailable, :outside_business_hours}

      not all_available ->
        # Enhanced conflict reporting with more details
        conflict_details = Enum.map(conflicts, fn slot ->
          %{
            slot_id: slot.id,
            status: slot.status,
            start_time: slot.start_time,
            end_time: slot.end_time,
            job_id: slot.job_id,
            customer_id: slot.customer_id,
            reservation_id: slot.reservation_id
          }
        end)
        {:unavailable, {:conflicts, conflict_details}}

      not has_enough_time ->
        {:unavailable, :insufficient_time}

      true ->
        {:available, overlapping_slots}
    end
  end

  defp check_and_reserve_slot_enhanced(employee_id, start_datetime, duration_minutes, opts, service_area) do
    Repo.transaction(fn ->
      date = DateTime.to_date(start_datetime)
      start_time = DateTime.to_time(start_datetime)
      end_time = Time.add(start_time, duration_minutes * 60, :second)

      # Lock relevant slots for update with territory filtering
      overlapping_slots =
        from(s in TimeSlot,
          join: e in Employee, on: s.employee_id == e.id,
          where: s.employee_id == ^employee_id and
                 s.date == ^date and
                 e.service_area == ^service_area and
                 fragment("? < ? AND ? > ?", s.start_time, ^end_time, s.end_time, ^start_time),
          lock: "FOR UPDATE"
        )
        |> Repo.all()

      # Verify availability
      case check_time_availability_enhanced(overlapping_slots, start_time, end_time, duration_minutes, opts) do
        {:available, available_slots} ->
          # Mark slots as reserved with enhanced metadata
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
            route_position: Keyword.get(opts, :route_position),
            daily_route_id: Keyword.get(opts, :daily_route_id),
            service_area: service_area,
            dspy_confidence: Keyword.get(opts, :dspy_confidence),
            created_by: Keyword.get(opts, :created_by, "system"),
            metadata: Keyword.get(opts, :metadata, %{})
          }

          updated_slots = Enum.map(available_slots, fn slot ->
            slot
            |> TimeSlot.changeset(reservation_attrs)
            |> Repo.update!()
          end)

          # Create audit log entry
          log_time_slot_action(List.first(updated_slots), "reserved", reservation_attrs.created_by)

          %{
            id: reservation_id,
            employee_id: employee_id,
            start_datetime: start_datetime,
            duration_minutes: duration_minutes,
            expires_at: expires_at,
            service_area: service_area,
            slots: updated_slots,
            route_position: reservation_attrs.route_position
          }

        error ->
          Repo.rollback(error)
      end
    end)
  end

  defp confirm_reservation_in_db_enhanced(reservation_id, booking_details) do
    Repo.transaction(fn ->
      # Find reserved slots
      reserved_slots = from(s in TimeSlot,
        where: s.reservation_id == ^reservation_id and s.status == "reserved"
      )
      |> Repo.all()

      if Enum.empty?(reserved_slots) do
        Repo.rollback({:error, :reservation_not_found})
      else
        # Update slots to booked status with HCP details
        confirmation_attrs = %{
          status: "booked",
          job_id: booking_details[:job_id],
          customer_id: booking_details[:customer_id],
          appointment_id: booking_details[:appointment_id],
          quote_id: booking_details[:quote_id],
          reservation_id: nil,
          reservation_expires_at: nil,
          last_updated_at: DateTime.utc_now()
        }

        confirmed_slots = Enum.map(reserved_slots, fn slot ->
          slot
          |> TimeSlot.changeset(confirmation_attrs)
          |> Repo.update!()
        end)

        # Log confirmation
        Enum.each(confirmed_slots, fn slot ->
          log_time_slot_action(slot, "confirmed", "booking_orchestrator")
        end)

        List.first(confirmed_slots)
      end
    end)
  end

  defp sync_appointment_to_slots(appointment_data, crew_id) do
    # Convert HCP appointment to time slots
    start_time = parse_hcp_datetime(appointment_data["start_time"])
    end_time = parse_hcp_datetime(appointment_data["end_time"])

    if start_time && end_time do
      date = DateTime.to_date(start_time)
      duration_minutes = DateTime.diff(end_time, start_time, :second) |> div(60)

      # Find or create corresponding time slots
      case InventoryService.check_availability(crew_id, start_time, duration_minutes) do
        {:available, _slots} ->
          # Reserve and confirm in one step for HCP sync
          case InventoryService.reserve_time_slot(crew_id, start_time, duration_minutes,
            expires_in_seconds: 1,  # Immediate expiry
            created_by: "hcp_sync"
          ) do
            {:ok, reservation} ->
              InventoryService.confirm_reservation(reservation.id, %{
                job_id: appointment_data["job_id"],
                customer_id: appointment_data["customer_id"] || "hcp_import",
                appointment_id: appointment_data["id"]
              })

            error -> error
          end

        {:unavailable, reason} ->
          Logger.warn("HCP appointment sync conflict: #{inspect(reason)}")
          {:error, {:sync_conflict, reason}}
      end
    else
      {:error, :invalid_appointment_times}
    end
  end

  defp parse_hcp_datetime(datetime_string) when is_binary(datetime_string) do
    case DateTime.from_iso8601(datetime_string) do
      {:ok, datetime, _} -> datetime
      {:error, _} -> nil
    end
  end
  defp parse_hcp_datetime(_), do: nil

  defp increment_territory_stat(territory_stats, service_area, stat_key, increment) do
    service_area_atom = String.to_atom(service_area)
    current_stats = Map.get(territory_stats, service_area_atom, %{})
    current_value = Map.get(current_stats, stat_key, 0)

    updated_stats = Map.put(current_stats, stat_key, current_value + increment)
    Map.put(territory_stats, service_area_atom, updated_stats)
  end

  defp log_double_booking_warning(state, employee_id, start_datetime, conflicts) do
    warning_key = "#{employee_id}_#{DateTime.to_date(start_datetime)}"

    warning_data = %{
      employee_id: employee_id,
      attempted_time: start_datetime,
      conflicts: conflicts,
      timestamp: DateTime.utc_now()
    }

    # Store warning for dashboard display
    updated_warnings = Map.put(state.double_booking_warnings, warning_key, warning_data)

    # Publish warning event
    publish_inventory_event(:double_booking_warning, warning_data)

    updated_warnings
  end

  defp get_double_booking_warnings_for_employee(state, employee_id, date) do
    warning_key = "#{employee_id}_#{date}"
    case Map.get(state.double_booking_warnings, warning_key) do
      nil -> []
      warning -> [warning]
    end
  end

  defp publish_inventory_event(event_type, event_data) do
    # Publish to Phoenix PubSub for real-time updates
    Phoenix.PubSub.broadcast(
      MyApp.PubSub,
      "inventory_events",
      {event_type, event_data}
    )

    # Log to audit system
    AuditLogging.log_event(
      to_string(event_type),
      "time_slot",
      event_data[:employee_id] || event_data[:reservation_id] || "unknown",
      event_data,
      event_data[:created_by] || "inventory_service"
    )
  end

  defp update_slot_cache(slot_cache, employee_id, date, slots) do
    cache_key = {employee_id, date}
    Map.put(slot_cache, cache_key, slots)
  end

  defp invalidate_slot_cache_for_employee(slot_cache, employee_id, date) do
    cache_key = {employee_id, date}
    Map.delete(slot_cache, cache_key)
  end

  defp get_slots_for_date(state, employee_id, date) do
    cache_key = {employee_id, date}

    case Map.get(state.slot_cache, cache_key) do
      nil ->
        get_existing_slots(employee_id, date)

      cached_slots ->
        cached_slots
    end
  end

  # Database utility functions (enhanced from original)
  defp get_existing_slots(employee_id, date) do
    from(s in TimeSlot,
      where: s.employee_id == ^employee_id and s.date == ^date,
      order_by: [asc: s.start_time]
    )
    |> Repo.all()
  end

  defp generate_slots_for_date(employee, date) do
    # Get business hours for employee's service area
    business_hours = get_business_hours(employee.service_area, Date.day_of_week(date))

    # Get time-off events for this employee and date
    time_off_events = get_time_off_events(employee.id, date)

    # Generate base time slots from business hours
    base_slots = generate_base_slots(employee.id, date, business_hours, employee.service_area)

    # Subtract time-off periods
    available_slots = subtract_time_off_periods(base_slots, time_off_events)

    # Insert slots into database
    insert_slots_batch(available_slots)

    available_slots
  end

  defp generate_base_slots(employee_id, date, business_hours, service_area) do
    Enum.flat_map(business_hours, fn hours ->
      generate_slots_for_time_range(
        employee_id,
        date,
        hours.start_time,
        hours.end_time,
        30,  # 30-minute slots
        service_area
      )
    end)
  end

  defp generate_slots_for_time_range(employee_id, date, start_time, end_time, slot_duration_minutes, service_area) do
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
          service_area: service_area,
          route_position: nil,  # Will be set by route optimization
          created_by: "system",
          metadata: %{},
          inserted_at: DateTime.utc_now(),
          updated_at: DateTime.utc_now()
        }

        next_start = Time.add(current_time, slot_duration_seconds, :second)
        {slot, next_start}
      end
    end)
    |> Enum.to_list()
  end

  defp get_business_hours(service_area, day_of_week) do
    # Territory-specific business hours
    case service_area do
      "texas" ->
        # The Woodlands standard hours
        [%{start_time: ~T[08:00:00], end_time: ~T[17:00:00]}]

      "california" ->
        # Orange County hours (longer to handle more jobs)
        [%{start_time: ~T[07:00:00], end_time: ~T[18:00:00]}]

      _ ->
        # Default hours
        [%{start_time: ~T[08:00:00], end_time: ~T[17:00:00]}]
    end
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

  defp subtract_time_off_periods(base_slots, time_off_events) do
    # Remove slots that conflict with time-off events
    Enum.reject(base_slots, fn slot ->
      slot_start_dt = DateTime.new!(slot.date, slot.start_time)
      slot_end_dt = DateTime.new!(slot.date, slot.end_time)

      Enum.any?(time_off_events, fn event ->
        DateTime.compare(slot_start_dt, event.end_datetime) == :lt and
        DateTime.compare(slot_end_dt, event.start_datetime) == :gt
      end)
    end)
  end

  defp insert_slots_batch(slots) when is_list(slots) do
    {count, _} = Repo.insert_all(TimeSlot, slots,
      on_conflict: :nothing,
      conflict_target: [:employee_id, :date, :start_time]
    )
    count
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

  defp log_time_slot_action(time_slot, action, changed_by) do
    AuditLogging.log_event(
      action,
      "time_slot",
      time_slot.id,
      %{
        employee_id: time_slot.employee_id,
        date: time_slot.date,
        start_time: time_slot.start_time,
        status: time_slot.status,
        job_id: time_slot.job_id,
        service_area: time_slot.service_area
      },
      changed_by
    )
  end

  defp cancel_reservation_in_db(reservation_id, reason) do
    now = DateTime.utc_now()

    {count, _} =
      from(s in TimeSlot,
        where: s.reservation_id == ^reservation_id and s.status == "reserved"
      )
      |> Repo.update_all(set: [
        status: "available",
        reservation_id: nil,
        reservation_expires_at: nil,
        customer_address: nil,
        service_type: nil,
        estimated_duration: nil,
        route_position: nil,
        last_updated_at: now,
        metadata: %{cancellation_reason: reason}
      ])

    if count > 0 do
      Logger.info("Cancelled reservation #{reservation_id}: #{reason}")
    end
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
        route_position: nil,
        last_updated_at: now,
        metadata: %{cancellation_reason: "expired"}
      ])

    if count > 0 do
      Logger.info("Cleaned up #{count} expired reservations")
    end
  end
end

# ==============================================================================
# HCP SYNC OBAN JOB FOR WEBHOOK PROCESSING
# ==============================================================================

defmodule HCPSyncJob do
  @moduledoc """
  Oban job for processing HCP webhook events asynchronously
  """

  use Oban.Worker, queue: :hcp_sync, max_attempts: 3

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"action" => "sync_appointment", "payload" => payload}}) do
    Logger.info("Processing HCP appointment sync for appointment #{payload["id"]}")

    case TimeSlotInventory.InventoryService.sync_hcp_appointment(payload) do
      {:ok, result} ->
        Logger.info("HCP appointment sync completed: #{inspect(result)}")
        :ok

      {:error, reason} ->
        Logger.error("HCP appointment sync failed: #{inspect(reason)}")
        {:error, reason}
    end
  end

  def perform(%Oban.Job{args: %{"action" => "sync_job_completion", "payload" => payload}}) do
    # Process job completion for ML training data
    job_data = payload["job"]
    work_timestamps = job_data["work_timestamps"]

    if work_timestamps do
      # Extract performance metrics
      started_at = parse_timestamp(work_timestamps["started_at"])
      completed_at = parse_timestamp(work_timestamps["completed_at"])
      on_my_way_at = parse_timestamp(work_timestamps["on_my_way_at"])

      if started_at && completed_at do
        actual_duration = DateTime.diff(completed_at, started_at, :minute)
        travel_time = if on_my_way_at && started_at do
          DateTime.diff(started_at, on_my_way_at, :minute)
        end

        # Store for DSPy training
        AuditLogging.import_historical_job_performance(%{
          hcp_job_id: job_data["id"],
          actual_duration: actual_duration,
          travel_time: travel_time,
          service_type: extract_service_type(job_data),
          crew_ids: extract_crew_ids(job_data),
          customer_address: extract_customer_address(job_data),
          completion_timestamp: completed_at
        })

        Logger.info("Stored job completion data for ML training: #{job_data["id"]}")
      end
    end

    :ok
  end

  defp parse_timestamp(timestamp_string) when is_binary(timestamp_string) do
    case DateTime.from_iso8601(timestamp_string) do
      {:ok, datetime, _} -> datetime
      _ -> nil
    end
  end
  defp parse_timestamp(_), do: nil

  defp extract_service_type(job_data) do
    # Extract service type from job description or other fields
    job_data["description"] || "unknown"
  end

  defp extract_crew_ids(job_data) do
    # Extract crew IDs from assigned employees
    (job_data["assigned_employees"] || [])
    |> Enum.map(fn emp -> emp["id"] end)
  end

  defp extract_customer_address(job_data) do
    # Extract customer address
    if address = job_data["address"] do
      "#{address["street"]}, #{address["city"]}, #{address["state"]} #{address["zip"]}"
    else
      "unknown"
    end
  end
end
