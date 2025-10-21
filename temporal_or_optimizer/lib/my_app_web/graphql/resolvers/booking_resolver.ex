defmodule MyAppWeb.GraphQL.Resolvers.BookingResolver do
  @moduledoc """
  GraphQL resolvers for booking operations with territory isolation and AI optimization.

  Features:
  - AI-powered booking creation with DSPy integration
  - Territory-specific crew filtering (TX vs CA)
  - Real-time booking progress tracking
  - Intelligent fallback mechanisms
  """

  require Logger
  # import Absinthe.Resolution.Helpers, only: [on_load: 2]

  alias BookingOrchestrator
  alias ManualDispatch
  alias AuditLogging
  alias MyApp.Bookings

  # ==============================================================================
  # QUERY RESOLVERS
  # ==============================================================================

  def list_bookings(_parent, args, %{context: %{current_user: user}}) do
    # Apply territory filtering based on user permissions
    service_area = get_user_service_area(user, args[:service_area])

    filters = build_booking_filters(args[:filter], service_area)
    pagination = build_pagination(args[:limit], args[:offset])

    case Bookings.list_bookings(filters, pagination) do
      {:ok, bookings} ->
        # Load associations efficiently with dataloader
        {:ok, bookings}

      {:error, reason} ->
        Logger.error("Failed to list bookings: #{inspect(reason)}")
        {:error, "Unable to retrieve bookings"}
    end
  end

  def get_booking(_parent, %{id: booking_id}, %{context: %{current_user: user}}) do
    case Bookings.get_booking_with_associations(booking_id) do
      nil ->
        {:error, "Booking not found"}

      booking ->
        # Check user has access to this booking's territory
        if user_can_access_booking?(user, booking) do
          {:ok, booking}
        else
          {:error, "Access denied"}
        end
    end
  end

  def get_booking_progress(_parent, %{booking_id: booking_id}, _resolution) do
    case BookingOrchestrator.get_booking_progress(booking_id) do
      {:ok, progress} ->
        {:ok, progress}

      {:error, :not_found} ->
        {:error, "Booking workflow not found"}

      {:error, reason} ->
        Logger.error("Failed to get booking progress: #{inspect(reason)}")
        {:error, "Unable to retrieve booking progress"}
    end
  end

  # ==============================================================================
  # MUTATION RESOLVERS
  # ==============================================================================

  def create_booking(_parent, %{input: booking_input}, %{context: %{current_user: user}}) do
    # Validate service area access
    service_area = determine_service_area_from_input(booking_input)

    unless user_can_access_territory?(user, to_string(service_area)) do
      {:error, "Access denied for territory: #{service_area}"}
    end

    # Build customer request for BookingOrchestrator
    customer_request = build_customer_request(booking_input, user)

    Logger.info("Creating AI booking for #{service_area} by user #{user.id}")

    case BookingOrchestrator.create_booking(customer_request) do
      {:ok, booking_result} ->
        # Log successful booking
        AuditLogging.log_event(
          "booking_created",
          "booking",
          booking_result.booking_id,
          %{
            service_area: service_area,
            method: "ai_booking",
            crew_id: booking_result.crew_assigned.id,
            confidence_score: booking_result.ai_metadata.confidence_score
          },
          user.id
        )

        # Publish real-time update
        publish_booking_created(booking_result, service_area)

        {:ok, %{
          success: true,
          booking: format_booking_result(booking_result),
          errors: [],
          workflow_id: booking_result.workflow_id
        }}

      {:error, reason} ->
        Logger.error("AI booking creation failed: #{inspect(reason)}")

        # Log failed attempt
        AuditLogging.log_event(
          "booking_failed",
          "booking",
          "unknown",
          %{error: reason, service_area: service_area, method: "ai_booking"},
          user.id
        )

        {:ok, %{
          success: false,
          booking: nil,
          errors: [format_booking_error(reason)],
          workflow_id: nil
        }}
    end
  end

  def create_manual_booking(_parent, %{input: manual_input}, %{context: %{current_user: user}}) do
    service_area = determine_service_area_from_input(manual_input)

    unless user_can_access_territory?(user, to_string(service_area)) do
      {:error, "Access denied for territory: #{service_area}"}
    end

    # Use ManualDispatch for human-created bookings
    case ManualDispatch.create_manual_job(manual_input) do
      {:ok, manual_result} ->
        AuditLogging.log_event(
          "manual_booking_created",
          "booking",
          manual_result.booking_id,
          %{
            service_area: service_area,
            method: "manual_dispatch",
            crew_id: manual_input.crew_id,
            override_ai: manual_input.override_ai_suggestions || false
          },
          user.id
        )

        publish_booking_created(manual_result, service_area)

        {:ok, %{
          success: true,
          booking: format_manual_booking_result(manual_result),
          errors: []
        }}

      {:error, reason} ->
        {:ok, %{
          success: false,
          booking: nil,
          errors: [format_booking_error(reason)]
        }}
    end
  end

  def reschedule_booking(_parent, args, %{context: %{current_user: user}}) do
    %{booking_id: booking_id, new_datetime: new_datetime} = args
    reason = args[:reason]
    notify_customer = args[:notify_customer] || true

    case BookingOrchestrator.reschedule_booking(booking_id, %{
      new_datetime: new_datetime,
      reason: reason,
      notify_customer: notify_customer,
      rescheduled_by: user.id
    }) do
      {:ok, reschedule_result} ->
        AuditLogging.log_event(
          "booking_rescheduled",
          "booking",
          booking_id,
          %{
            old_datetime: reschedule_result.old_datetime,
            new_datetime: new_datetime,
            reason: reason
          },
          user.id
        )

        publish_booking_rescheduled(booking_id, reschedule_result)

        {:ok, %{
          success: true,
          booking: reschedule_result.updated_booking,
          errors: []
        }}

      {:error, reason} ->
        {:ok, %{
          success: false,
          booking: nil,
          errors: [format_booking_error(reason)]
        }}
    end
  end

  def cancel_booking(_parent, args, %{context: %{current_user: user}}) do
    %{booking_id: booking_id, reason: reason} = args
    refund_amount = args[:refund_amount]
    notify_customer = args[:notify_customer] || true

    case BookingOrchestrator.cancel_booking(booking_id, %{
      reason: reason,
      refund_amount: refund_amount,
      notify_customer: notify_customer,
      cancelled_by: user.id
    }) do
      {:ok, cancellation_result} ->
        AuditLogging.log_event(
          "booking_cancelled",
          "booking",
          booking_id,
          %{reason: reason, refund_amount: refund_amount},
          user.id
        )

        publish_booking_cancelled(booking_id, cancellation_result)

        {:ok, %{
          success: true,
          booking: cancellation_result.cancelled_booking,
          errors: []
        }}

      {:error, reason} ->
        {:ok, %{
          success: false,
          booking: nil,
          errors: [format_booking_error(reason)]
        }}
    end
  end

  # ==============================================================================
  # HELPER FUNCTIONS
  # ==============================================================================

  defp get_user_service_area(user, requested_area) do
    cond do
      requested_area && user_can_access_territory?(user, to_string(requested_area)) ->
        to_string(requested_area)

      user.service_areas && length(user.service_areas) == 1 ->
        List.first(user.service_areas)

      true ->
        nil  # Return all areas user can access
    end
  end

  defp build_booking_filters(filter, service_area) do
    base_filters = %{}

    base_filters = if service_area, do: Map.put(base_filters, :service_area, service_area), else: base_filters
    base_filters = if filter[:status], do: Map.put(base_filters, :status, filter.status), else: base_filters
    base_filters = if filter[:crew_id], do: Map.put(base_filters, :crew_id, filter.crew_id), else: base_filters
    base_filters = if filter[:date_from], do: Map.put(base_filters, :date_from, filter.date_from), else: base_filters
    base_filters = if filter[:date_to], do: Map.put(base_filters, :date_to, filter.date_to), else: base_filters

    base_filters
  end

  defp build_pagination(limit, offset) do
    %{
      limit: min(limit || 50, 100),  # Max 100 results
      offset: offset || 0
    }
  end

  defp user_can_access_booking?(user, booking) do
    booking.service_area in (user.service_areas || [])
  end

  defp user_can_access_territory?(user, territory) do
    territory in (user.service_areas || [])
  end

  defp determine_service_area_from_input(input) do
    address = get_in(input, [:customer, :address, :street]) || ""

    cond do
      String.contains?(String.downcase(address), "texas") or String.contains?(String.downcase(address), "tx") ->
        "texas"
      String.contains?(String.downcase(address), "california") or String.contains?(String.downcase(address), "ca") ->
        "california"
      true ->
        "unknown"
    end
  end

  defp build_customer_request(booking_input, user) do
    %{
      customer: %{
        name: "#{booking_input.customer.first_name} #{booking_input.customer.last_name}",
        phone: booking_input.customer.phone,
        email: booking_input.customer.email,
        address: format_address(booking_input.customer.address)
      },
      service_type: booking_input.service_type,
      preferred_datetime: booking_input.preferred_datetime,
      special_requirements: booking_input.special_requirements || [],
      duration_override: booking_input.duration_override,
      crew_preference: booking_input.crew_preference,
      created_by: user.id
    }
  end

  defp format_address(address_input) do
    "#{address_input.street}, #{address_input.city}, #{address_input.state} #{address_input.zip}"
  end

  defp format_booking_result(booking_result) do
    %{
      id: booking_result.booking_id,
      booking_id: booking_result.booking_id,
      status: :confirmed,
      service_area: determine_service_area_from_booking(booking_result),
      crew: booking_result.crew_assigned,
      service_details: %{
        service_type: booking_result.service_type,
        description: booking_result.description,
        estimated_duration: booking_result.estimated_duration_minutes
      },
      scheduling: %{
        scheduled_datetime: booking_result.scheduled_datetime,
        arrival_window_start: booking_result.eta_window.start,
        arrival_window_end: booking_result.eta_window.end
      },
      ai_metadata: booking_result.ai_metadata,
      created_at: DateTime.utc_now(),
      updated_at: DateTime.utc_now()
    }
  end

  defp format_manual_booking_result(manual_result) do
    %{
      id: manual_result.booking_id,
      booking_id: manual_result.booking_id,
      status: :confirmed,
      service_area: manual_result.service_area,
      crew: manual_result.assigned_crew,
      service_details: %{
        service_type: manual_result.service_type,
        description: manual_result.description,
        estimated_duration: manual_result.duration_minutes
      },
      scheduling: %{
        scheduled_datetime: manual_result.scheduled_datetime,
        arrival_window_start: manual_result.eta_window.start,
        arrival_window_end: manual_result.eta_window.end
      },
      created_at: DateTime.utc_now(),
      updated_at: DateTime.utc_now()
    }
  end

  defp format_booking_error(reason) when is_atom(reason) do
    %{
      field: nil,
      message: format_error_message(reason),
      code: to_string(reason)
    }
  end

  defp format_booking_error({:validation_error, field, message}) do
    %{
      field: to_string(field),
      message: message,
      code: "validation_error"
    }
  end

  defp format_booking_error(_reason) do
    %{
      field: nil,
      message: "An unexpected error occurred",
      code: "unknown_error"
    }
  end

  defp format_error_message(:no_available_crews), do: "No crews available for the requested time"
  defp format_error_message(:invalid_service_area), do: "Invalid service area"
  defp format_error_message(:booking_conflict), do: "Scheduling conflict detected"
  defp format_error_message(:hcp_api_error), do: "External booking service temporarily unavailable"
  defp format_error_message(_), do: "Booking could not be completed"

  # Real-time event publishing
  defp publish_booking_created(booking_result, service_area) do
    Absinthe.Subscription.publish(
      MyAppWeb.Endpoint,
      booking_result,
      booking_updates: booking_result.booking_id
    )

    Absinthe.Subscription.publish(
      MyAppWeb.Endpoint,
      %{booking: booking_result, event: :created},
      territory_updates: service_area
    )
  end

  defp publish_booking_rescheduled(booking_id, reschedule_result) do
    Absinthe.Subscription.publish(
      MyAppWeb.Endpoint,
      reschedule_result,
      booking_updates: booking_id
    )
  end

  defp publish_booking_cancelled(booking_id, cancellation_result) do
    Absinthe.Subscription.publish(
      MyAppWeb.Endpoint,
      cancellation_result,
      booking_updates: booking_id
    )
  end

  defp determine_service_area_from_booking(booking_result) do
    # Extract service area from booking result
    booking_result.service_area || "unknown"
  end
end
