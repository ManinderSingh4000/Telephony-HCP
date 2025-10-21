defmodule AuditLogging do
  @moduledoc """
  Complete audit trail system with event sourcing for compliance, debugging, and ML training.

  Features:
  - Event sourcing for all system changes
  - Territory-specific analytics and reporting
  - ML training data extraction from job completions
  - Performance metrics calculation and caching
  - Real-time dashboard feeds via Phoenix PubSub
  """

  use GenServer
  import Ecto.Query
  require Logger

  alias AuditLogging.{Repo, AuditEvent, JobPerformance, PerformanceMetrics}

  # State structure for metrics caching and real-time processing
  defstruct [
    event_buffer: [],             # Buffer events for batch processing
    metrics_cache: %{},           # Cached metrics to avoid recalculation
    territory_counters: %{        # Real-time territory counters
      texas: %{bookings: 0, completions: 0, cancellations: 0},
      california: %{bookings: 0, completions: 0, cancellations: 0}
    },
    last_metrics_update: nil,
    buffer_size: 0,
    max_buffer_size: 100
  ]

  #=======================================================================
  # PUBLIC API
  #=======================================================================

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, %__MODULE__{},
      opts ++ [name: __MODULE__])
  end

  @doc """
  Log system event with territory awareness

  ## Examples
      iex> AuditLogging.log_event("created", "booking", "book_123", %{customer_id: "cust_456"}, "ai_agent")
      :ok
  """
  def log_event(event_type, entity_type, entity_id, changes, actor_type, opts \\ []) do
    GenServer.cast(__MODULE__, {:log_event, event_type, entity_type, entity_id, changes, actor_type, opts})
  end

  @doc """
  Get complete audit trail for entity
  """
  def get_audit_trail(entity_type, entity_id, opts \\ []) do
    GenServer.call(__MODULE__, {:get_audit_trail, entity_type, entity_id, opts})
  end

  @doc """
  Get user actions within date range
  """
  def get_user_actions(actor_id, date_range \\ nil) do
    GenServer.call(__MODULE__, {:get_user_actions, actor_id, date_range})
  end

  @doc """
  Get complete booking history with performance data
  """
  def get_booking_history(booking_id) do
    GenServer.call(__MODULE__, {:get_booking_history, booking_id})
  end

  @doc """
  Log job completion from HCP webhook for ML training
  """
  def log_job_completion(hcp_job_data) do
    GenServer.cast(__MODULE__, {:log_job_completion, hcp_job_data})
  end

  @doc """
  Import historical job performance data for DSPy training
  """
  def import_historical_job_performance(job_data) do
    GenServer.cast(__MODULE__, {:import_job_performance, job_data})
  end

  @doc """
  Get similar completed jobs for DSPy pattern matching
  """
  def get_similar_completed_jobs(service_request, limit \\ 10) do
    GenServer.call(__MODULE__, {:get_similar_jobs, service_request, limit})
  end

  @doc """
  Get crew performance metrics for specific date range
  """
  def get_crew_performance_metrics(crew_id, date_range \\ nil) do
    GenServer.call(__MODULE__, {:get_crew_performance, crew_id, date_range})
  end

  @doc """
  Get territory-specific analytics
  """
  def get_territory_analytics(service_area, date_range, metrics \\ [:all]) do
    GenServer.call(__MODULE__, {:get_territory_analytics, service_area, date_range, metrics})
  end

  @doc """
  Get recent job performance for DSPy retraining
  """
  def get_recent_job_performance(opts \\ []) do
    days = Keyword.get(opts, :days, 30)
    service_area = Keyword.get(opts, :service_area, nil)
    GenServer.call(__MODULE__, {:get_recent_performance, days, service_area})
  end

  @doc """
  Calculate and cache performance metrics
  """
  def refresh_performance_metrics(service_area \\ nil) do
    GenServer.call(__MODULE__, {:refresh_metrics, service_area})
  end

  #=======================================================================
  # GENSERVER CALLBACKS
  #=======================================================================

  def init(state) do
    # Schedule periodic metrics calculation
    :timer.send_interval(300_000, :calculate_metrics)  # Every 5 minutes

    # Schedule buffer flush
    :timer.send_interval(30_000, :flush_buffer)  # Every 30 seconds

    # Subscribe to all system events
    Phoenix.PubSub.subscribe(MyApp.PubSub, "booking_events")
    Phoenix.PubSub.subscribe(MyApp.PubSub, "inventory_events")
    Phoenix.PubSub.subscribe(MyApp.PubSub, "crew_events")
    Phoenix.PubSub.subscribe(MyApp.PubSub, "hcp_webhooks")

    Logger.info("AuditLogging started with territory-specific tracking")

    {:ok, state}
  end

  def handle_cast({:log_event, event_type, entity_type, entity_id, changes, actor_type, opts}, state) do
    # Extract service area for territory tracking
    service_area = extract_service_area(changes, opts)

    # Create audit event
    event_data = %{
      event_type: event_type,
      entity_type: entity_type,
      entity_id: entity_id,
      actor_type: actor_type,
      actor_id: Keyword.get(opts, :actor_id),
      changes: changes,
      metadata: Keyword.get(opts, :metadata, %{}),
      service_area: service_area,
      ip_address: Keyword.get(opts, :ip_address),
      user_agent: Keyword.get(opts, :user_agent),
      created_at: DateTime.utc_now()
    }

    # Add to buffer for batch processing
    updated_buffer = [event_data | state.event_buffer]
    updated_size = state.buffer_size + 1

    # Update territory counters for real-time stats
    updated_counters = update_territory_counters(state.territory_counters, event_type, service_area)

    # Flush buffer if it's getting full
    if updated_size >= state.max_buffer_size do
      flush_event_buffer(updated_buffer)

      {:noreply, %{state |
        event_buffer: [],
        buffer_size: 0,
        territory_counters: updated_counters
      }}
    else
      {:noreply, %{state |
        event_buffer: updated_buffer,
        buffer_size: updated_size,
        territory_counters: updated_counters
      }}
    end
  end

  def handle_cast({:log_job_completion, hcp_job_data}, state) do
    # Process job completion for performance tracking and ML training
    spawn_link(fn -> process_job_completion(hcp_job_data) end)
    {:noreply, state}
  end

  def handle_cast({:import_job_performance, job_data}, state) do
    # Import historical performance data
    spawn_link(fn -> import_performance_data(job_data) end)
    {:noreply, state}
  end

  def handle_call({:get_audit_trail, entity_type, entity_id, opts}, _from, state) do
    limit = Keyword.get(opts, :limit, 100)
    service_area = Keyword.get(opts, :service_area)

    query = from(ae in AuditEvent,
      where: ae.entity_type == ^entity_type and ae.entity_id == ^entity_id,
      order_by: [desc: ae.created_at],
      limit: ^limit
    )

    query = if service_area do
      where(query, [ae], ae.service_area == ^service_area)
    else
      query
    end

    events = Repo.all(query)
    {:reply, {:ok, events}, state}
  end

  def handle_call({:get_user_actions, actor_id, date_range}, _from, state) do
    query = from(ae in AuditEvent,
      where: ae.actor_id == ^actor_id,
      order_by: [desc: ae.created_at]
    )

    query = if date_range do
      {start_date, end_date} = date_range
      where(query, [ae], ae.created_at >= ^start_date and ae.created_at <= ^end_date)
    else
      query
    end

    actions = Repo.all(query)
    {:reply, {:ok, actions}, state}
  end

  def handle_call({:get_booking_history, booking_id}, _from, state) do
    # Get all events related to a booking
    booking_events = from(ae in AuditEvent,
      where: ae.entity_id == ^booking_id and ae.entity_type == "booking",
      order_by: [asc: ae.created_at]
    )
    |> Repo.all()

    # Get related job performance if available
    job_performance = from(jp in JobPerformance,
      where: fragment("?->>'booking_id' = ?", jp.metadata, ^booking_id)
    )
    |> Repo.all()

    history = %{
      booking_events: booking_events,
      job_performance: job_performance,
      timeline: build_booking_timeline(booking_events, job_performance)
    }

    {:reply, {:ok, history}, state}
  end

  def handle_call({:get_similar_jobs, service_request, limit}, _from, state) do
    service_area = determine_service_area_from_address(service_request.customer_address)

    # Find similar jobs based on service type, area, and house characteristics
    similar_jobs = from(jp in JobPerformance,
      where: jp.service_type == ^service_request.service_type and
             jp.service_area == ^service_area and
             not is_nil(jp.actual_duration),
      order_by: [desc: jp.created_at],
      limit: ^limit
    )
    |> Repo.all()

    {:reply, {:ok, similar_jobs}, state}
  end

  def handle_call({:get_crew_performance, crew_id, date_range}, _from, state) do
    # Get cached metrics first
    cache_key = "crew_#{crew_id}_#{hash_date_range(date_range)}"

    case Map.get(state.metrics_cache, cache_key) do
      nil ->
        # Calculate fresh metrics
        performance_data = calculate_crew_performance(crew_id, date_range)

        # Cache the result
        updated_cache = Map.put(state.metrics_cache, cache_key, performance_data)

        {:reply, {:ok, performance_data}, %{state | metrics_cache: updated_cache}}

      cached_data ->
        {:reply, {:ok, cached_data}, state}
    end
  end

  def handle_call({:get_territory_analytics, service_area, date_range, metrics}, _from, state) do
    analytics_data = calculate_territory_analytics(service_area, date_range, metrics)
    {:reply, {:ok, analytics_data}, state}
  end

  def handle_call({:get_recent_performance, days, service_area}, _from, state) do
    cutoff_date = DateTime.utc_now() |> DateTime.add(-days * 24 * 3600, :second)

    query = from(jp in JobPerformance,
      where: jp.created_at >= ^cutoff_date and not is_nil(jp.actual_duration),
      order_by: [desc: jp.created_at]
    )

    query = if service_area do
      where(query, [jp], jp.service_area == ^service_area)
    else
      query
    end

    performance_data = Repo.all(query)
    {:reply, {:ok, performance_data}, state}
  end

  def handle_call({:refresh_metrics, service_area}, _from, state) do
    # Trigger metrics recalculation
    spawn_link(fn -> recalculate_all_metrics(service_area) end)

    # Clear relevant cache entries
    cache_pattern = if service_area, do: "_#{service_area}", else: ""
    updated_cache = Enum.reduce(state.metrics_cache, %{}, fn {key, value}, acc ->
      if String.contains?(key, cache_pattern) do
        acc
      else
        Map.put(acc, key, value)
      end
    end)

    {:reply, :ok, %{state | metrics_cache: updated_cache}}
  end

  # Handle system events for automatic logging
  def handle_info({:booking_created, event_data}, state) do
    log_event("created", "booking", event_data.booking_id, event_data, "system")
    {:noreply, state}
  end

  def handle_info({:booking_completed, event_data}, state) do
    log_event("completed", "booking", event_data.booking_id, event_data, "system")
    {:noreply, state}
  end

  def handle_info({:slot_reserved, event_data}, state) do
    log_event("reserved", "time_slot", event_data.reservation_id, event_data, "system")
    {:noreply, state}
  end

  def handle_info({:crew_created, event_data}, state) do
    log_event("created", "crew", event_data.crew.id, event_data, "system")
    {:noreply, state}
  end

  # Periodic buffer flush
  def handle_info(:flush_buffer, state) do
    if state.buffer_size > 0 do
      flush_event_buffer(state.event_buffer)

      {:noreply, %{state |
        event_buffer: [],
        buffer_size: 0
      }}
    else
      {:noreply, state}
    end
  end

  # Periodic metrics calculation
  def handle_info(:calculate_metrics, state) do
    # Queue metrics calculation job
    %{action: "calculate_daily_metrics", date: Date.utc_today()}
    |> MetricsCalculationJob.new()
    |> Oban.insert()

    {:noreply, %{state | last_metrics_update: DateTime.utc_now()}}
  end

  #=======================================================================
  # PRIVATE HELPER FUNCTIONS
  #=======================================================================

  defp extract_service_area(changes, opts) do
    # Try to extract service area from various sources
    cond do
      service_area = Keyword.get(opts, :service_area) -> service_area
      service_area = Map.get(changes, :service_area) -> service_area
      service_area = Map.get(changes, "service_area") -> service_area
      customer_address = Map.get(changes, :customer_address) -> determine_service_area_from_address(customer_address)
      customer_address = Map.get(changes, "customer_address") -> determine_service_area_from_address(customer_address)
      true -> nil
    end
  end

  defp determine_service_area_from_address(address) when is_binary(address) do
    address_lower = String.downcase(address)
    cond do
      String.contains?(address_lower, "texas") or String.contains?(address_lower, " tx ") -> "texas"
      String.contains?(address_lower, "california") or String.contains?(address_lower, " ca ") -> "california"
      true -> nil
    end
  end
  defp determine_service_area_from_address(_), do: nil

  defp update_territory_counters(counters, event_type, service_area) when is_binary(service_area) do
    service_area_atom = String.to_atom(service_area)
    current_counters = Map.get(counters, service_area_atom, %{bookings: 0, completions: 0, cancellations: 0})

    updated_counters = case event_type do
      "created" -> %{current_counters | bookings: current_counters.bookings + 1}
      "completed" -> %{current_counters | completions: current_counters.completions + 1}
      "cancelled" -> %{current_counters | cancellations: current_counters.cancellations + 1}
      _ -> current_counters
    end

    Map.put(counters, service_area_atom, updated_counters)
  end
  defp update_territory_counters(counters, _event_type, _service_area), do: counters

  defp flush_event_buffer(events) when length(events) > 0 do
    # Batch insert audit events
    event_structs = Enum.map(events, fn event ->
      %{
        event_type: event.event_type,
        entity_type: event.entity_type,
        entity_id: event.entity_id,
        actor_type: event.actor_type,
        actor_id: event.actor_id,
        changes: event.changes,
        metadata: event.metadata,
        service_area: event.service_area,
        ip_address: event.ip_address,
        user_agent: event.user_agent,
        created_at: event.created_at,
        inserted_at: DateTime.utc_now(),
        updated_at: DateTime.utc_now()
      }
    end)

    {count, _} = Repo.insert_all(AuditEvent, event_structs)

    Logger.debug("Flushed #{count} audit events to database")

    # Publish real-time updates
    Phoenix.PubSub.broadcast(
      MyApp.PubSub,
      "audit_updates",
      {:events_logged, length(events)}
    )
  end
  defp flush_event_buffer([]), do: :ok

  defp process_job_completion(hcp_job_data) do
    work_timestamps = hcp_job_data["work_timestamps"] || %{}
    assigned_employees = hcp_job_data["assigned_employees"] || []

    # Parse timestamps
    started_at = parse_hcp_timestamp(work_timestamps["started_at"])
    completed_at = parse_hcp_timestamp(work_timestamps["completed_at"])
    on_my_way_at = parse_hcp_timestamp(work_timestamps["on_my_way_at"])

    if started_at && completed_at do
      # Calculate performance metrics
      actual_duration = DateTime.diff(completed_at, started_at, :minute)
      travel_time = if on_my_way_at && started_at do
        DateTime.diff(started_at, on_my_way_at, :minute)
      end

      # Extract job details
      service_area = determine_service_area_from_hcp_job(hcp_job_data)
      customer_address = extract_customer_address_from_hcp(hcp_job_data)

      # Create performance record for ML training
      performance_attrs = %{
        hcp_job_id: hcp_job_data["id"],
        estimated_duration: extract_estimated_duration(hcp_job_data),
        actual_duration: actual_duration,
        travel_time: travel_time,
        crew_id: extract_crew_id_from_employees(assigned_employees),
        service_type: extract_service_type_from_hcp(hcp_job_data),
        service_area: service_area,
        bedrooms: extract_bedrooms(hcp_job_data),
        bathrooms: extract_bathrooms(hcp_job_data),
        square_feet: extract_square_feet(hcp_job_data),
        customer_address: customer_address,
        accuracy_score: calculate_accuracy_score(extract_estimated_duration(hcp_job_data), actual_duration),
        customer_satisfaction: extract_customer_satisfaction(hcp_job_data),
        route_position: extract_route_position(hcp_job_data),
        created_at: DateTime.utc_now()
      }

      # Insert performance data
      %JobPerformance{}
      |> JobPerformance.changeset(performance_attrs)
      |> Repo.insert()
      |> case do
        {:ok, performance} ->
          Logger.info("Logged job performance for ML training: #{hcp_job_data["id"]}")

          # Check if we should trigger DSPy retraining
          if should_trigger_retraining?(performance) do
            %{action: "retrain_dspy_model", service_area: service_area}
            |> DSPyRetrainingJob.new()
            |> Oban.insert()
          end

        {:error, changeset} ->
          Logger.error("Failed to log job performance: #{inspect(changeset.errors)}")
      end
    end
  end

  defp import_performance_data(job_data) do
    # Import historical performance data (from job_data parameter, not HCP webhook)
    performance_attrs = %{
      hcp_job_id: job_data.hcp_job_id,
      estimated_duration: job_data[:estimated_duration],
      actual_duration: job_data.actual_duration,
      travel_time: job_data[:travel_time],
      crew_id: List.first(job_data.crew_ids || []),
      service_type: job_data.service_type,
      service_area: determine_service_area_from_address(job_data.customer_address),
      customer_address: job_data.customer_address,
      accuracy_score: if(job_data[:estimated_duration] && job_data.actual_duration,
        do: calculate_accuracy_score(job_data.estimated_duration, job_data.actual_duration)),
      created_at: job_data[:completion_timestamp] || DateTime.utc_now()
    }

    %JobPerformance{}
    |> JobPerformance.changeset(performance_attrs)
    |> Repo.insert()
  end

  defp calculate_crew_performance(crew_id, date_range) do
    {start_date, end_date} = normalize_date_range(date_range)

    # Get job performance data for crew
    performance_data = from(jp in JobPerformance,
      where: jp.crew_id == ^crew_id and
             jp.created_at >= ^start_date and
             jp.created_at <= ^end_date and
             not is_nil(jp.actual_duration),
      order_by: [desc: jp.created_at]
    )
    |> Repo.all()

    if Enum.empty?(performance_data) do
      %{
        crew_id: crew_id,
        jobs_completed: 0,
        avg_duration_accuracy: 0,
        avg_customer_satisfaction: 0,
        total_revenue: 0,
        efficiency_score: 0
      }
    else
      %{
        crew_id: crew_id,
        jobs_completed: length(performance_data),
        avg_duration_accuracy: calculate_avg_accuracy(performance_data),
        avg_customer_satisfaction: calculate_avg_satisfaction(performance_data),
        avg_actual_duration: calculate_avg_duration(performance_data),
        on_time_percentage: calculate_on_time_percentage(performance_data),
        efficiency_score: calculate_efficiency_score(performance_data),
        service_areas: Enum.uniq(Enum.map(performance_data, & &1.service_area)),
        date_range: {start_date, end_date}
      }
    end
  end

  defp calculate_territory_analytics(service_area, date_range, metrics) do
    {start_date, end_date} = normalize_date_range(date_range)

    base_analytics = %{
      service_area: service_area,
      date_range: {start_date, end_date}
    }

    # Calculate requested metrics
    if :all in metrics or :bookings in metrics do
      booking_stats = get_booking_statistics(service_area, start_date, end_date)
      base_analytics = Map.merge(base_analytics, booking_stats)
    end

    if :all in metrics or :performance in metrics do
      performance_stats = get_performance_statistics(service_area, start_date, end_date)
      base_analytics = Map.merge(base_analytics, performance_stats)
    end

    if :all in metrics or :crews in metrics do
      crew_stats = get_crew_statistics(service_area, start_date, end_date)
      base_analytics = Map.merge(base_analytics, crew_stats)
    end

    base_analytics
  end

  defp get_booking_statistics(service_area, start_date, end_date) do
    booking_events = from(ae in AuditEvent,
      where: ae.service_area == ^service_area and
             ae.entity_type == "booking" and
             ae.created_at >= ^start_date and
             ae.created_at <= ^end_date
    )
    |> Repo.all()

    %{
      total_bookings: count_events_by_type(booking_events, "created"),
      completed_bookings: count_events_by_type(booking_events, "completed"),
      cancelled_bookings: count_events_by_type(booking_events, "cancelled"),
      booking_conversion_rate: calculate_conversion_rate(booking_events)
    }
  end

  defp get_performance_statistics(service_area, start_date, end_date) do
    performance_data = from(jp in JobPerformance,
      where: jp.service_area == ^service_area and
             jp.created_at >= ^start_date and
             jp.created_at <= ^end_date and
             not is_nil(jp.actual_duration)
    )
    |> Repo.all()

    if Enum.empty?(performance_data) do
      %{avg_job_duration: 0, avg_accuracy_score: 0, total_jobs_completed: 0}
    else
      %{
        avg_job_duration: calculate_avg_duration(performance_data),
        avg_accuracy_score: calculate_avg_accuracy(performance_data),
        total_jobs_completed: length(performance_data),
        revenue_per_job: calculate_avg_revenue_per_job(performance_data)
      }
    end
  end

  defp get_crew_statistics(service_area, start_date, end_date) do
    # Get crew performance from audit events
    crew_events = from(ae in AuditEvent,
      where: ae.service_area == ^service_area and
             ae.entity_type == "crew" and
             ae.created_at >= ^start_date and
             ae.created_at <= ^end_date
    )
    |> Repo.all()

    %{
      active_crews: count_unique_entities(crew_events),
      crew_utilization: calculate_crew_utilization(service_area, start_date, end_date)
    }
  end

  # Utility functions
  defp parse_hcp_timestamp(timestamp_string) when is_binary(timestamp_string) do
    case DateTime.from_iso8601(timestamp_string) do
      {:ok, datetime, _} -> datetime
      _ -> nil
    end
  end
  defp parse_hcp_timestamp(_), do: nil

  defp determine_service_area_from_hcp_job(job_data) do
    if address = job_data["address"] do
      address_string = "#{address["city"]}, #{address["state"]}"
      determine_service_area_from_address(address_string)
    else
      nil
    end
  end

  defp extract_customer_address_from_hcp(job_data) do
    if address = job_data["address"] do
      "#{address["street"] || ""}, #{address["city"] || ""}, #{address["state"] || ""} #{address["zip"] || ""}"
      |> String.trim()
    else
      nil
    end
  end

  defp extract_estimated_duration(job_data) do
    # Try to extract from various HCP fields
    cond do
      duration = job_data["estimated_duration"] -> duration
      total_amount = job_data["total_amount"] -> estimate_duration_from_amount(total_amount)
      true -> nil
    end
  end

  defp extract_crew_id_from_employees(assigned_employees) do
    # Map HCP employee IDs to crew ID
    hcp_employee_ids = Enum.map(assigned_employees, & &1["id"])

    case CrewManagement.find_crew_by_hcp_employees(hcp_employee_ids) do
      {:ok, crew} -> crew.id
      _ -> nil
    end
  end

  defp extract_service_type_from_hcp(job_data) do
    # Extract service type from job description or line items
    cond do
      description = job_data["description"] -> classify_service_type(description)
      line_items = job_data["line_items"] -> classify_from_line_items(line_items)
      true -> "unknown"
    end
  end

  defp classify_service_type(description) when is_binary(description) do
    description_lower = String.downcase(description)
    cond do
      String.contains?(description_lower, "deep clean") -> "whole_house_deep_clean"
      String.contains?(description_lower, "move out") -> "move_out_clean"
      String.contains?(description_lower, "standard") -> "standard_house_clean"
      true -> "general_clean"
    end
  end
  defp classify_service_type(_), do: "unknown"

  defp classify_from_line_items(line_items) when is_list(line_items) do
    # Analyze line items to determine service type
    "general_clean"  # Placeholder implementation
  end
  defp classify_from_line_items(_), do: "unknown"

  defp extract_bedrooms(job_data) do
    # Extract from job fields or description
    job_data["bedrooms"] || extract_number_from_description(job_data["description"], "bedroom")
  end

  defp extract_bathrooms(job_data) do
    job_data["bathrooms"] || extract_number_from_description(job_data["description"], "bathroom")
  end

  defp extract_square_feet(job_data) do
    job_data["square_feet"] || extract_number_from_description(job_data["description"], "sq ft")
  end

  defp extract_number_from_description(description, term) when is_binary(description) do
    # Use regex to extract numbers near specific terms
    regex = ~r/(\d+)\s*#{term}/i
    case Regex.run(regex, description) do
      [_, number] -> String.to_integer(number)
      _ -> nil
    end
  end
  defp extract_number_from_description(_, _), do: nil

  defp calculate_accuracy_score(estimated, actual) when is_number(estimated) and is_number(actual) do
    diff_percentage = abs(estimated - actual) / estimated
    max(0, 1.0 - diff_percentage) |> Decimal.from_float() |> Decimal.round(3)
  end
  defp calculate_accuracy_score(_, _), do: nil

  defp extract_customer_satisfaction(job_data) do
    # Try to extract from ratings or feedback
    job_data["rating"] || job_data["customer_rating"]
  end

  defp extract_route_position(job_data) do
    # Extract route position from metadata if available
    get_in(job_data, ["metadata", "route_position"])
  end

  defp should_trigger_retraining?(performance) do
    # Simple rule: retrain if we have accumulated enough new data
    recent_count = from(jp in JobPerformance,
      where: jp.service_area == ^performance.service_area and
             jp.created_at >= ago(7, "day"),
      select: count(jp.id)
    )
    |> Repo.one()

    recent_count >= 10  # Retrain if we have 10+ new jobs in past week
  end

  defp estimate_duration_from_amount(amount) when is_number(amount) do
    # Rough estimate: $50/hour average
    round(amount / 50 * 60)  # Convert to minutes
  end
  defp estimate_duration_from_amount(_), do: nil

  defp normalize_date_range(nil) do
    # Default to last 30 days
    end_date = DateTime.utc_now()
    start_date = DateTime.add(end_date, -30 * 24 * 3600, :second)
    {start_date, end_date}
  end
  defp normalize_date_range({start_date, end_date}) do
    {start_date, end_date}
  end

  defp hash_date_range(date_range) do
    :crypto.hash(:md5, inspect(date_range)) |> Base.encode16() |> String.slice(0, 8)
  end

  defp calculate_avg_accuracy(performance_data) do
    accuracies = Enum.filter(performance_data, & &1.accuracy_score)
                |> Enum.map(& Decimal.to_float(&1.accuracy_score))

    if Enum.empty?(accuracies) do
      0
    else
      Enum.sum(accuracies) / length(accuracies)
    end
  end

  defp calculate_avg_satisfaction(performance_data) do
    satisfactions = Enum.filter(performance_data, & &1.customer_satisfaction)
                   |> Enum.map(& &1.customer_satisfaction)

    if Enum.empty?(satisfactions) do
      0
    else
      Enum.sum(satisfactions) / length(satisfactions)
    end
  end

  defp calculate_avg_duration(performance_data) do
    durations = Enum.map(performance_data, & &1.actual_duration)
    Enum.sum(durations) / length(durations)
  end

  defp calculate_on_time_percentage(performance_data) do
    # Calculate percentage of jobs completed within estimated time +/- 15%
    on_time_jobs = Enum.count(performance_data, fn job ->
      if job.estimated_duration do
        variance = abs(job.actual_duration - job.estimated_duration) / job.estimated_duration
        variance <= 0.15
      else
        false
      end
    end)

    (on_time_jobs / length(performance_data)) * 100
  end

  defp calculate_efficiency_score(performance_data) do
    # Composite score based on accuracy, satisfaction, and timeliness
    accuracy_score = calculate_avg_accuracy(performance_data)
    satisfaction_score = calculate_avg_satisfaction(performance_data) / 10.0  # Normalize to 0-1
    on_time_score = calculate_on_time_percentage(performance_data) / 100.0    # Normalize to 0-1

    (accuracy_score * 0.4) + (satisfaction_score * 0.4) + (on_time_score * 0.2)
  end

  defp count_events_by_type(events, event_type) do
    Enum.count(events, fn event -> event.event_type == event_type end)
  end

  defp calculate_conversion_rate(booking_events) do
    created_count = count_events_by_type(booking_events, "created")
    completed_count = count_events_by_type(booking_events, "completed")

    if created_count > 0 do
      (completed_count / created_count) * 100
    else
      0
    end
  end

  defp count_unique_entities(events) do
    events |> Enum.map(& &1.entity_id) |> Enum.uniq() |> length()
  end

  defp calculate_crew_utilization(service_area, start_date, end_date) do
    # Calculate crew utilization percentage
    # This would need integration with crew schedules
    0.75  # Placeholder: 75% utilization
  end

  defp calculate_avg_revenue_per_job(performance_data) do
    # Calculate average revenue from job amounts
    # This would need integration with pricing data
    250.0  # Placeholder average
  end

  defp build_booking_timeline(booking_events, job_performance) do
    # Build chronological timeline of booking lifecycle
    all_events = booking_events ++
      Enum.map(job_performance, fn jp ->
        %{
          event_type: "job_completed",
          created_at: jp.created_at,
          data: jp
        }
      end)

    Enum.sort_by(all_events, & &1.created_at)
  end

  defp recalculate_all_metrics(service_area) do
    # Background job to recalculate all cached metrics
    Logger.info("Recalculating performance metrics for #{service_area || "all territories"}")

    %{action: "recalculate_metrics", service_area: service_area}
    |> MetricsCalculationJob.new()
    |> Oban.insert()
  end
end
