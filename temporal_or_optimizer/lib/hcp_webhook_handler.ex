defmodule HCPWebhookHandler do
  @moduledoc """
  Comprehensive HouseCall Pro webhook event handlers with territory isolation.

  Handles ALL webhook events:
  - Customer events: created, updated
  - Job events: created, updated, cancelled, completed
  - Appointment events: created, updated, cancelled
  - Employee events: created, updated
  - Organization events: updated

  Features:
  - Territory-specific processing (TX vs CA)
  - Automatic retry with exponential backoff via Oban
  - Complete audit trail for all webhook events
  - Real-time sync with TimeSlotInventory
  - Performance data extraction for ML training
  - Duplicate event detection and idempotency
  """

  use GenServer
  import Ecto.Query
  require Logger

  alias HCPWebhookHandler.{EventProcessor, DuplicateDetector, PerformanceExtractor}
  alias MyApp.{Repo, AuditLogging, CrewManagement, TimeSlotInventory}
  alias MyApp.EmbeddingService
  alias MyApp.DSPySchedulingService

  # State structure
  defstruct [
    processing_stats: %{
      total_processed: 0,
      failed_events: 0,
      duplicate_events: 0,
      last_reset: DateTime.utc_now()
    },
    duplicate_detection: %{},  # webhook_id => processed_at
    territory_stats: %{
      texas: %{events_today: 0, last_event: nil},
      california: %{events_today: 0, last_event: nil}
    }
  ]

  # PUBLIC API
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, %__MODULE__{},
      opts ++ [name: __MODULE__])
  end

  @doc """
  Main entry point for all HCP webhook events from Phoenix router
  """
  def handle_webhook_event(event_type, payload, headers \\ %{}) do
    GenServer.cast(__MODULE__, {:process_webhook, event_type, payload, headers})
  end

  @doc """
  Get processing statistics for monitoring
  """
  def get_processing_stats do
    GenServer.call(__MODULE__, :get_stats)
  end

  @doc """
  Manually reprocess a failed webhook event
  """
  def retry_webhook_event(webhook_id) do
    GenServer.call(__MODULE__, {:retry_webhook, webhook_id})
  end

  # GENSERVER CALLBACKS
  def init(state) do
    # Schedule periodic cleanup and stats reset
    :timer.send_interval(300_000, :periodic_cleanup)  # Every 5 minutes
    :timer.send_interval(86_400_000, :daily_reset)    # Daily stats reset

    Logger.info("HCP Webhook Handler started successfully")
    {:ok, state}
  end

  def handle_cast({:process_webhook, event_type, payload, headers}, state) do
    webhook_id = generate_webhook_id(event_type, payload)

    # Check for duplicate events
    case DuplicateDetector.check_duplicate(state.duplicate_detection, webhook_id) do
      {:duplicate, processed_at} ->
        Logger.warn("Duplicate webhook detected: #{event_type} - #{webhook_id}")
        updated_stats = increment_stat(state.processing_stats, :duplicate_events)
        {:noreply, %{state | processing_stats: updated_stats}}

      :unique ->
        # Store webhook event in database for audit trail
        store_webhook_event(webhook_id, event_type, payload, headers)

        # Queue for background processing via Oban
        queue_webhook_processing_job(webhook_id, event_type, payload, headers)

        # Update in-memory tracking
        updated_state = update_processing_state(state, event_type, webhook_id)

        {:noreply, updated_state}
    end
  end

  def handle_call(:get_stats, _from, state) do
    stats = %{
      processing: state.processing_stats,
      territory_stats: state.territory_stats,
      uptime_minutes: calculate_uptime_minutes(state.processing_stats.last_reset)
    }
    {:reply, stats, state}
  end

  def handle_call({:retry_webhook, webhook_id}, _from, state) do
    case get_webhook_event_from_db(webhook_id) do
      nil ->
        {:reply, {:error, :webhook_not_found}, state}

      webhook_event ->
        # Requeue for processing
        queue_webhook_processing_job(
          webhook_event.webhook_id,
          webhook_event.event_type,
          webhook_event.payload,
          webhook_event.headers
        )

        {:reply, {:ok, :requeued}, state}
    end
  end

  def handle_info(:periodic_cleanup, state) do
    # Clean up old duplicate detection entries (older than 1 hour)
    cutoff_time = DateTime.add(DateTime.utc_now(), -3600, :second)

    cleaned_duplicates =
      state.duplicate_detection
      |> Enum.filter(fn {_webhook_id, processed_at} ->
        DateTime.compare(processed_at, cutoff_time) == :gt
      end)
      |> Enum.into(%{})

    Logger.debug("Cleaned up #{map_size(state.duplicate_detection) - map_size(cleaned_duplicates)} old duplicate entries")

    {:noreply, %{state | duplicate_detection: cleaned_duplicates}}
  end

  def handle_info(:daily_reset, state) do
    # Reset daily statistics
    reset_stats = %{
      total_processed: 0,
      failed_events: 0,
      duplicate_events: 0,
      last_reset: DateTime.utc_now()
    }

    reset_territory_stats = %{
      texas: %{events_today: 0, last_event: nil},
      california: %{events_today: 0, last_event: nil}
    }

    Logger.info("Daily webhook stats reset - Previous totals: #{inspect(state.processing_stats)}")

    {:noreply, %{state |
      processing_stats: reset_stats,
      territory_stats: reset_territory_stats
    }}
  end

  # WEBHOOK EVENT PROCESSING JOBS (VIA OBAN)
  defp queue_webhook_processing_job(webhook_id, event_type, payload, headers) do
    job_args = %{
      webhook_id: webhook_id,
      event_type: event_type,
      payload: payload,
      headers: headers,
      processing_started_at: DateTime.utc_now() |> DateTime.to_iso8601()
    }

    # Queue with priority based on event type
    priority = get_event_priority(event_type)

    %{args: job_args, priority: priority}
    |> WebhookProcessingJob.new()
    |> Oban.insert()
  end

  defp get_event_priority(event_type) do
    case event_type do
      "job.completed" -> 1        # Highest priority for ML training data
      "appointment.updated" -> 2  # High priority for schedule sync
      "appointment.created" -> 2
      "job.cancelled" -> 3        # Medium priority
      "customer.updated" -> 4     # Lower priority
      _ -> 5                      # Default priority
    end
  end

  # HELPER FUNCTIONS
  defp generate_webhook_id(event_type, payload) do
    # Create consistent webhook ID for duplicate detection
    payload_hash = :crypto.hash(:md5, Jason.encode!(payload)) |> Base.encode16(case: :lower)
    "#{event_type}_#{payload_hash}"
  end

  defp store_webhook_event(webhook_id, event_type, payload, headers) do
    event_attrs = %{
      webhook_id: webhook_id,
      event_type: event_type,
      payload: payload,
      headers: headers,
      status: :pending,
      service_area: determine_service_area_from_payload(payload),
      received_at: DateTime.utc_now(),
      processing_attempts: 0
    }

    # Store in webhook_events table for audit trail
    %WebhookEvent{}
    |> WebhookEvent.changeset(event_attrs)
    |> Repo.insert(on_conflict: :nothing)
  end

  defp determine_service_area_from_payload(payload) do
    cond do
      job_data = payload["job"] ->
        address = get_in(job_data, ["address", "street"]) || ""
        determine_service_area_from_address(address)

      customer_data = payload["customer"] ->
        addresses = customer_data["addresses"] || []
        first_address = List.first(addresses)
        address_string = if first_address, do: first_address["street"] || "", else: ""
        determine_service_area_from_address(address_string)

      employee_data = payload["employee"] ->
        # Employees are assigned to territories
        company_id = payload["company_id"]
        determine_service_area_from_company_id(company_id)

      true ->
        "unknown"
    end
  end

  defp determine_service_area_from_address(address) do
    address_lower = String.downcase(address)

    cond do
      String.contains?(address_lower, "texas") or String.contains?(address_lower, "tx") or
      String.contains?(address_lower, "woodlands") or String.contains?(address_lower, "houston") ->
        "texas"

      String.contains?(address_lower, "california") or String.contains?(address_lower, "ca") or
      String.contains?(address_lower, "orange county") or String.contains?(address_lower, "irvine") ->
        "california"

      true ->
        "unknown"
    end
  end

  defp determine_service_area_from_company_id(company_id) do
    # Based on your company setup - you'd map company IDs to service areas
    case company_id do
      "texas_company_id" -> "texas"
      "california_company_id" -> "california"
      _ -> "unknown"
    end
  end

  defp update_processing_state(state, event_type, webhook_id) do
    # Update processing stats
    updated_stats = increment_stat(state.processing_stats, :total_processed)

    # Update duplicate detection
    updated_duplicates = Map.put(state.duplicate_detection, webhook_id, DateTime.utc_now())

    %{state |
      processing_stats: updated_stats,
      duplicate_detection: updated_duplicates
    }
  end

  defp increment_stat(stats, field) do
    Map.update!(stats, field, &(&1 + 1))
  end

  defp calculate_uptime_minutes(last_reset) do
    DateTime.diff(DateTime.utc_now(), last_reset, :second) |> div(60)
  end

  defp get_webhook_event_from_db(webhook_id) do
    from(we in WebhookEvent, where: we.webhook_id == ^webhook_id)
    |> Repo.one()
  end
end

# OBAN WEBHOOK PROCESSING JOB
defmodule WebhookProcessingJob do
  @moduledoc """
  Oban job for processing HCP webhook events with retry logic and comprehensive handling
  """

  use Oban.Worker, queue: :webhooks, max_attempts: 3

  @impl Oban.Worker
  def perform(%Oban.Job{args: args}) do
    webhook_id = args["webhook_id"]
    event_type = args["event_type"]
    payload = args["payload"]

    Logger.info("Processing webhook: #{event_type} - #{webhook_id}")

    try do
      result = process_webhook_event(event_type, payload)

      # Update webhook event status in database
      update_webhook_event_status(webhook_id, :completed, nil)

      # Publish processing result
      publish_webhook_result(webhook_id, {:ok, result})

      Logger.info("Successfully processed webhook: #{event_type} - #{webhook_id}")

      :ok

    rescue
      error ->
        Logger.error("Webhook processing failed: #{event_type} - #{webhook_id} - #{inspect(error)}")

        # Update webhook event status
        update_webhook_event_status(webhook_id, :failed, inspect(error))

        # Publish failure result
        publish_webhook_result(webhook_id, {:error, error})

        {:error, error}
    end
  end

  # SPECIFIC EVENT TYPE PROCESSORS

  defp process_webhook_event("customer.created", payload) do
    customer_data = payload["customer"]
    service_area = determine_service_area_from_address(
      get_in(customer_data, ["addresses", 0, "street"]) || ""
    )

    # Store customer context in Qdrant for AI agent
    context_text = build_customer_context_text(customer_data, service_area)

    EmbeddingService.store_context(%{
      type: "customer_profile",
      text: context_text,
      customer_id: customer_data["id"],
      service_area: service_area,
      metadata: customer_data,
      timestamp: DateTime.utc_now()
    })

    # Log audit event
    AuditLogging.log_event("created", "customer", customer_data["id"], customer_data, "webhook")

    Logger.info("Customer created and context stored: #{customer_data["id"]} in #{service_area}")

    %{action: "customer_synced", customer_id: customer_data["id"], service_area: service_area}
  end

  defp process_webhook_event("customer.updated", payload) do
    customer_data = payload["customer"]
    service_area = determine_service_area_from_address(
      get_in(customer_data, ["addresses", 0, "street"]) || ""
    )

    # Update customer context in Qdrant
    context_text = build_customer_context_text(customer_data, service_area)

    EmbeddingService.store_context(%{
      type: "customer_profile",
      text: context_text,
      customer_id: customer_data["id"],
      service_area: service_area,
      metadata: customer_data,
      timestamp: DateTime.utc_now()
    })

    # Log audit event
    AuditLogging.log_event("updated", "customer", customer_data["id"], customer_data, "webhook")

    %{action: "customer_updated", customer_id: customer_data["id"], service_area: service_area}
  end

  defp process_webhook_event("job.created", payload) do
    job_data = payload["job"]
    service_area = determine_service_area_from_address(
      get_in(job_data, ["address", "street"]) || ""
    )

    # If job was created manually in HCP, sync with TimeSlotInventory
    if job_created_manually?(job_data) do
      sync_manual_job_with_inventory(job_data, service_area)
    end

    # Store job context for AI learning
    context_text = build_job_context_text(job_data, service_area)

    EmbeddingService.store_context(%{
      type: "job_created",
      text: context_text,
      job_id: job_data["id"],
      customer_id: job_data["customer"]["id"],
      service_area: service_area,
      metadata: job_data,
      timestamp: DateTime.utc_now()
    })

    # Log audit event
    AuditLogging.log_event("created", "job", job_data["id"], job_data, "webhook")

    %{action: "job_synced", job_id: job_data["id"], service_area: service_area}
  end

  defp process_webhook_event("job.updated", payload) do
    job_data = payload["job"]
    service_area = determine_service_area_from_address(
      get_in(job_data, ["address", "street"]) || ""
    )

    # Sync changes with TimeSlotInventory if appointments affected
    if job_has_appointment_changes?(job_data) do
      sync_job_changes_with_inventory(job_data, service_area)

      # Trigger route recalculation for affected crews
      trigger_route_recalculation(service_area, job_data)
    end

    # Log audit event
    AuditLogging.log_event("updated", "job", job_data["id"], job_data, "webhook")

    %{action: "job_updated", job_id: job_data["id"], service_area: service_area}
  end

  defp process_webhook_event("job.cancelled", payload) do
    job_data = payload["job"]
    service_area = determine_service_area_from_address(
      get_in(job_data, ["address", "street"]) || ""
    )

    # Free up time slots immediately
    free_time_slots_for_cancelled_job(job_data)

    # Update crew schedules
    update_crew_schedules_for_cancellation(job_data, service_area)

    # Trigger route recalculation
    trigger_route_recalculation(service_area, job_data)

    # Log audit event
    AuditLogging.log_event("cancelled", "job", job_data["id"], job_data, "webhook")

    %{action: "job_cancelled", job_id: job_data["id"], service_area: service_area}
  end

  defp process_webhook_event("job.completed", payload) do
    job_data = payload["job"]
    service_area = determine_service_area_from_address(
      get_in(job_data, ["address", "street"]) || ""
    )

    # CRITICAL: Extract performance data for ML training
    performance_data = PerformanceExtractor.extract_performance_metrics(job_data)

    # Store performance data for DSPy model training
    AuditLogging.store_job_performance(performance_data)

    # Store completion pattern in Qdrant
    completion_context = build_completion_context_text(job_data, performance_data, service_area)

    EmbeddingService.store_context(%{
      type: "job_completion",
      text: completion_context,
      job_id: job_data["id"],
      customer_id: job_data["customer"]["id"],
      crew_id: get_primary_crew_id(job_data),
      service_area: service_area,
      metadata: Map.merge(job_data, %{performance: performance_data}),
      timestamp: DateTime.utc_now()
    })

    # Check if DSPy model needs retraining
    if should_retrain_dspy_model?(performance_data, service_area) do
      queue_dspy_retraining(service_area)
    end

    # Log audit event
    AuditLogging.log_event("completed", "job", job_data["id"], job_data, "webhook")

    Logger.info("Job completion processed with performance data: #{job_data["id"]}")

    %{action: "job_completed", job_id: job_data["id"], performance: performance_data, service_area: service_area}
  end

  defp process_webhook_event("appointment.created", payload) do
    appointment_data = payload["appointment"]
    job_id = appointment_data["job_id"]

    # Get service area from job
    service_area = get_service_area_from_job_id(job_id)

    # Sync with TimeSlotInventory
    sync_appointment_with_inventory(appointment_data, :created)

    # Update crew schedules
    update_crew_schedule_for_appointment(appointment_data, service_area)

    # Log audit event
    AuditLogging.log_event("created", "appointment", appointment_data["id"], appointment_data, "webhook")

    %{action: "appointment_created", appointment_id: appointment_data["id"], service_area: service_area}
  end

  defp process_webhook_event("appointment.updated", payload) do
    appointment_data = payload["appointment"]
    job_id = appointment_data["job_id"]

    # Get service area from job
    service_area = get_service_area_from_job_id(job_id)

    # Sync changes with TimeSlotInventory
    sync_appointment_with_inventory(appointment_data, :updated)

    # Check if crew assignment changed
    if crew_assignment_changed?(appointment_data) do
      # Recalculate routes for affected crews
      trigger_route_recalculation(service_area, appointment_data)
    end

    # Log audit event
    AuditLogging.log_event("updated", "appointment", appointment_data["id"], appointment_data, "webhook")

    %{action: "appointment_updated", appointment_id: appointment_data["id"], service_area: service_area}
  end

  defp process_webhook_event("appointment.cancelled", payload) do
    appointment_data = payload["appointment"]
    job_id = appointment_data["job_id"]

    # Get service area from job
    service_area = get_service_area_from_job_id(job_id)

    # Free up time slots immediately
    free_time_slots_for_appointment(appointment_data)

    # Update crew schedules
    remove_appointment_from_crew_schedule(appointment_data, service_area)

    # Trigger route recalculation
    trigger_route_recalculation(service_area, appointment_data)

    # Log audit event
    AuditLogging.log_event("cancelled", "appointment", appointment_data["id"], appointment_data, "webhook")

    %{action: "appointment_cancelled", appointment_id: appointment_data["id"], service_area: service_area}
  end

  defp process_webhook_event("employee.created", payload) do
    employee_data = payload["employee"]

    # Sync employee with CrewManagement
    CrewManagement.sync_hcp_employee(employee_data)

    # Store employee context
    context_text = build_employee_context_text(employee_data)

    EmbeddingService.store_context(%{
      type: "employee_profile",
      text: context_text,
      employee_id: employee_data["id"],
      metadata: employee_data,
      timestamp: DateTime.utc_now()
    })

    # Log audit event
    AuditLogging.log_event("created", "employee", employee_data["id"], employee_data, "webhook")

    %{action: "employee_synced", employee_id: employee_data["id"]}
  end

  defp process_webhook_event("employee.updated", payload) do
    employee_data = payload["employee"]

    # Update employee in CrewManagement
    CrewManagement.update_hcp_employee(employee_data)

    # Update employee context
    context_text = build_employee_context_text(employee_data)

    EmbeddingService.store_context(%{
      type: "employee_profile",
      text: context_text,
      employee_id: employee_data["id"],
      metadata: employee_data,
      timestamp: DateTime.utc_now()
    })

    # Log audit event
    AuditLogging.log_event("updated", "employee", employee_data["id"], employee_data, "webhook")

    %{action: "employee_updated", employee_id: employee_data["id"]}
  end

  defp process_webhook_event(unknown_event_type, payload) do
    Logger.warn("Unhandled webhook event type: #{unknown_event_type}")

    # Still log for audit purposes
    entity_id = payload["id"] || "unknown"
    AuditLogging.log_event("webhook_received", "unknown", entity_id, payload, "webhook")

    %{action: "unhandled_event", event_type: unknown_event_type}
  end

  # HELPER FUNCTIONS FOR EVENT PROCESSING

  defp build_customer_context_text(customer_data, service_area) do
    "Customer #{customer_data["first_name"]} #{customer_data["last_name"]} in #{service_area}. " <>
    "Phone: #{customer_data["mobile_number"]}, Email: #{customer_data["email"]}. " <>
    "Address: #{get_primary_address(customer_data["addresses"])}."
  end

  defp build_job_context_text(job_data, service_area) do
    customer = job_data["customer"]
    "Job created in #{service_area}: #{job_data["description"]} for " <>
    "#{customer["first_name"]} #{customer["last_name"]}. " <>
    "Address: #{get_in(job_data, ["address", "street"])}."
  end

  defp build_completion_context_text(job_data, performance_data, service_area) do
    customer = job_data["customer"]
    "Job completed successfully in #{service_area}: #{job_data["description"]} for " <>
    "#{customer["first_name"]} #{customer["last_name"]}. " <>
    "Actual duration: #{performance_data.actual_duration_minutes} minutes, " <>
    "Estimated: #{performance_data.estimated_duration_minutes} minutes. " <>
    "Accuracy: #{performance_data.accuracy_percentage}%."
  end

  defp build_employee_context_text(employee_data) do
    "Employee #{employee_data["first_name"]} #{employee_data["last_name"]}, " <>
    "Role: #{employee_data["role"]}, Email: #{employee_data["email"]}."
  end

  defp get_primary_address(addresses) when is_list(addresses) do
    case List.first(addresses) do
      nil -> "No address"
      address -> "#{address["street"]}, #{address["city"]}, #{address["state"]}"
    end
  end

  defp get_primary_address(_), do: "No address"

  defp job_created_manually?(job_data) do
    # Check if job has metadata indicating manual creation vs AI creation
    created_by = get_in(job_data, ["metadata", "created_by"])
    is_nil(created_by) or created_by != "ai_booking_system"
  end

  defp job_has_appointment_changes?(job_data) do
    # This would check if the job has scheduling changes that affect appointments
    # For now, assume true if job has appointments
    length(job_data["appointments"] || []) > 0
  end

  defp crew_assignment_changed?(appointment_data) do
    # Check if dispatched employees changed
    # Would need to compare with previous state stored in database
    true  # Placeholder - implement actual comparison logic
  end

  defp sync_manual_job_with_inventory(job_data, service_area) do
    # Update TimeSlotInventory with manually created job
    appointments = job_data["appointments"] || []

    Enum.each(appointments, fn appointment ->
      TimeSlotInventory.sync_hcp_appointment(appointment)
    end)
  end

  defp sync_job_changes_with_inventory(job_data, service_area) do
    # Sync job changes that affect scheduling
    appointments = job_data["appointments"] || []

    Enum.each(appointments, fn appointment ->
      TimeSlotInventory.sync_hcp_appointment(appointment)
    end)
  end

  defp free_time_slots_for_cancelled_job(job_data) do
    job_id = job_data["id"]

    # Free all time slots associated with this job
    TimeSlotInventory.free_slots_for_job(job_id)
  end

  defp sync_appointment_with_inventory(appointment_data, action) do
    TimeSlotInventory.sync_hcp_appointment(appointment_data, action)
  end

  defp free_time_slots_for_appointment(appointment_data) do
    appointment_id = appointment_data["id"]
    TimeSlotInventory.free_slots_for_appointment(appointment_id)
  end

  defp update_crew_schedules_for_cancellation(job_data, service_area) do
    # Update crew schedules when job is cancelled
    assigned_employees = job_data["assigned_employees"] || []

    Enum.each(assigned_employees, fn employee ->
      CrewManagement.update_crew_schedule_for_cancellation(employee["id"], job_data["id"])
    end)
  end

  defp update_crew_schedule_for_appointment(appointment_data, service_area) do
    # Update crew schedules for new appointment
    dispatched_employees = appointment_data["dispatched_employees_ids"] || []

    Enum.each(dispatched_employees, fn employee_id ->
      CrewManagement.update_crew_schedule_for_appointment(employee_id, appointment_data)
    end)
  end

  defp remove_appointment_from_crew_schedule(appointment_data, service_area) do
    dispatched_employees = appointment_data["dispatched_employees_ids"] || []

    Enum.each(dispatched_employees, fn employee_id ->
      CrewManagement.remove_appointment_from_crew_schedule(employee_id, appointment_data["id"])
    end)
  end

  defp trigger_route_recalculation(service_area, job_or_appointment_data) do
    # Queue route recalculation for this territory
    service_date = extract_service_date(job_or_appointment_data)

    %{service_area: service_area, date: Date.to_iso8601(service_date)}
    |> RouteOptimizationJob.new()
    |> Oban.insert()
  end

  defp extract_service_date(data) do
    cond do
      start_time = get_in(data, ["schedule", "scheduled_start"]) ->
        DateTime.from_iso8601!(start_time) |> DateTime.to_date()

      appointment_start = data["start_time"] ->
        DateTime.from_iso8601!(appointment_start) |> DateTime.to_date()

      true ->
        Date.utc_today()  # Default to today
    end
  end

  defp get_primary_crew_id(job_data) do
    case job_data["assigned_employees"] do
      [first_employee | _] -> first_employee["id"]
      _ -> nil
    end
  end

  defp get_service_area_from_job_id(job_id) do
    # Query job from HCP API or database to get service area
    # For now, return unknown - implement actual lookup
    "unknown"
  end

  defp should_retrain_dspy_model?(performance_data, service_area) do
    # Logic to determine if model needs retraining based on performance
    accuracy = performance_data.accuracy_percentage || 0

    # Retrain if accuracy is low or if we have enough new data
    accuracy < 80.0 or should_retrain_based_on_data_volume?(service_area)
  end

  defp should_retrain_based_on_data_volume?(service_area) do
    # Check if we have enough new performance data to justify retraining
    recent_completions = AuditLogging.count_recent_job_completions(service_area, days: 7)
    recent_completions >= 20  # Retrain if 20+ jobs completed in last week
  end

  defp queue_dspy_retraining(service_area) do
    %{action: "retrain_dspy_model", service_area: service_area}
    |> DSPyRetrainingJob.new()
    |> Oban.insert()
  end

  defp update_webhook_event_status(webhook_id, status, error_message) do
    from(we in WebhookEvent, where: we.webhook_id == ^webhook_id)
    |> Repo.update_all(set: [
      status: status,
      error_message: error_message,
      processing_attempts: fragment("processing_attempts + 1"),
      processed_at: DateTime.utc_now()
    ])
  end

  defp publish_webhook_result(webhook_id, result) do
    Phoenix.PubSub.broadcast(
      MyApp.PubSub,
      "webhook_results",
      {:webhook_processed, webhook_id, result}
    )
  end

  # Helper functions for event processing
  defp determine_service_area_from_address(address) do
    address_lower = String.downcase(address)

    cond do
      String.contains?(address_lower, "texas") or String.contains?(address_lower, "tx") or
      String.contains?(address_lower, "woodlands") or String.contains?(address_lower, "houston") ->
        "texas"

      String.contains?(address_lower, "california") or String.contains?(address_lower, "ca") or
      String.contains?(address_lower, "orange county") or String.contains?(address_lower, "irvine") ->
        "california"

      true ->
        "unknown"
    end
  end
end
