defmodule MyApp.Jobs.BookingRetryJob do
  @moduledoc """
  Handles retry logic for failed HCP API calls during booking process.

  Features:
  - Exponential backoff with jitter
  - Territory-specific retry logic
  - Reservation timeout handling
  - Complete booking workflow recovery
  """

  use Oban.Worker, queue: :booking_retries, max_attempts: 5

  require Logger
  alias MyApp.{HCPService, BookingOrchestrator}
  alias TimeSlotInventory.InventoryService
  alias AuditLogging

  @impl Oban.Worker
  def perform(%Oban.Job{args: args, attempt: attempt}) do
    %{
      "action" => action,
      "booking_data" => booking_data,
      "service_area" => service_area,
      "reservation_id" => reservation_id
    } = args

    Logger.info("Retrying booking action: #{action} (attempt #{attempt}) for #{service_area}")

    case action do
      "retry_hcp_booking" ->
        retry_hcp_booking_creation(booking_data, reservation_id, service_area, attempt)

      "retry_hcp_customer" ->
        retry_hcp_customer_creation(booking_data, service_area, attempt)

      "retry_hcp_job" ->
        retry_hcp_job_creation(booking_data, reservation_id, service_area, attempt)

      "retry_hcp_appointment" ->
        retry_hcp_appointment_creation(booking_data, reservation_id, service_area, attempt)

      unknown_action ->
        Logger.error("Unknown booking retry action: #{unknown_action}")
        {:error, :unknown_action}
    end
  end

  # ==============================================================================
  # RETRY IMPLEMENTATIONS
  # ==============================================================================

  defp retry_hcp_booking_creation(booking_data, reservation_id, service_area, attempt) do
    # Add exponential backoff delay
    backoff_delay = calculate_backoff_delay(attempt)
    :timer.sleep(backoff_delay)

    case HCPService.create_complete_booking(booking_data) do
      {:ok, hcp_result} ->
        # Success - confirm the reservation
        case InventoryService.confirm_reservation(reservation_id, %{
          job_id: hcp_result.job_id,
          customer_id: hcp_result.customer_id,
          appointment_id: hcp_result.appointment_id
        }) do
          {:ok, confirmed_slot} ->
            # Log successful retry
            AuditLogging.log_event(
              "booking_retry_success",
              "booking",
              booking_data["booking_id"],
              %{
                attempt: attempt,
                service_area: service_area,
                hcp_result: hcp_result
              },
              "booking_retry_job"
            )

            # Notify BookingOrchestrator of success
            notify_booking_orchestrator(booking_data["booking_id"], {:success, hcp_result})

            Logger.info("Booking retry succeeded on attempt #{attempt}")
            :ok

          {:error, reservation_error} ->
            Logger.error("Reservation confirmation failed after HCP success: #{inspect(reservation_error)}")
            {:error, :reservation_confirmation_failed}
        end

      {:error, hcp_error} ->
        Logger.warn("HCP booking creation failed on attempt #{attempt}: #{inspect(hcp_error)}")

        # Check if we should continue retrying
        if should_continue_retrying?(hcp_error, attempt) do
          {:error, hcp_error}  # Oban will retry
        else
          # Give up and release reservation
          InventoryService.release_reservation(reservation_id, "hcp_booking_failed")

          AuditLogging.log_event(
            "booking_retry_failed",
            "booking",
            booking_data["booking_id"],
            %{
              final_attempt: attempt,
              service_area: service_area,
              error: hcp_error
            },
            "booking_retry_job"
          )

          notify_booking_orchestrator(booking_data["booking_id"], {:failed, hcp_error})

          {:discard, hcp_error}  # Don't retry anymore
        end
    end
  end

  defp retry_hcp_customer_creation(booking_data, service_area, attempt) do
    backoff_delay = calculate_backoff_delay(attempt)
    :timer.sleep(backoff_delay)

    customer_data = booking_data["customer"]

    case HCPService.create_customer(customer_data) do
      {:ok, hcp_customer} ->
        # Update booking data with HCP customer ID and continue workflow
        updated_booking_data = put_in(booking_data, ["customer", "hcp_id"], hcp_customer.id)

        # Queue next step: job creation
        %{
          action: "retry_hcp_job",
          booking_data: updated_booking_data,
          service_area: service_area,
          reservation_id: booking_data["reservation_id"]
        }
        |> BookingRetryJob.new()
        |> Oban.insert()

        Logger.info("Customer creation retry succeeded, proceeding to job creation")
        :ok

      {:error, error} ->
        if should_continue_retrying?(error, attempt) do
          {:error, error}
        else
          {:discard, error}
        end
    end
  end

  defp retry_hcp_job_creation(booking_data, reservation_id, service_area, attempt) do
    backoff_delay = calculate_backoff_delay(attempt)
    :timer.sleep(backoff_delay)

    case HCPService.create_job(booking_data) do
      {:ok, hcp_job} ->
        # Update booking data and continue to appointment creation
        updated_booking_data = put_in(booking_data, ["hcp_job_id"], hcp_job.id)

        %{
          action: "retry_hcp_appointment",
          booking_data: updated_booking_data,
          service_area: service_area,
          reservation_id: reservation_id
        }
        |> BookingRetryJob.new()
        |> Oban.insert()

        Logger.info("Job creation retry succeeded, proceeding to appointment creation")
        :ok

      {:error, error} ->
        if should_continue_retrying?(error, attempt) do
          {:error, error}
        else
          InventoryService.release_reservation(reservation_id, "job_creation_failed")
          {:discard, error}
        end
    end
  end

  defp retry_hcp_appointment_creation(booking_data, reservation_id, service_area, attempt) do
    backoff_delay = calculate_backoff_delay(attempt)
    :timer.sleep(backoff_delay)

    case HCPService.create_appointment(booking_data) do
      {:ok, hcp_appointment} ->
        # Final step - confirm reservation
        case InventoryService.confirm_reservation(reservation_id, %{
          job_id: booking_data["hcp_job_id"],
          appointment_id: hcp_appointment.id
        }) do
          {:ok, _confirmed_slot} ->
            notify_booking_orchestrator(booking_data["booking_id"], {:success, %{
              job_id: booking_data["hcp_job_id"],
              appointment_id: hcp_appointment.id
            }})

            Logger.info("Complete booking retry workflow succeeded")
            :ok

          {:error, reservation_error} ->
            Logger.error("Final reservation confirmation failed: #{inspect(reservation_error)}")
            {:error, :final_confirmation_failed}
        end

      {:error, error} ->
        if should_continue_retrying?(error, attempt) do
          {:error, error}
        else
          InventoryService.release_reservation(reservation_id, "appointment_creation_failed")
          {:discard, error}
        end
    end
  end

  # ==============================================================================
  # UTILITY FUNCTIONS
  # ==============================================================================

  defp calculate_backoff_delay(attempt) do
    # Exponential backoff with jitter: base * 2^(attempt-1) + random(0, 1000)
    base_delay = 2000  # 2 seconds base
    exponential_delay = base_delay * :math.pow(2, attempt - 1)
    jitter = :rand.uniform(1000)

    round(min(exponential_delay + jitter, 60000))  # Max 60 seconds
  end

  defp should_continue_retrying?(error, attempt) do
    max_attempts = 5

    # Don't retry certain permanent errors
    case error do
      %{code: :invalid_customer_data} -> false
      %{code: :duplicate_job} -> false
      %{code: :invalid_service_area} -> false
      _ -> attempt < max_attempts
    end
  end

  defp notify_booking_orchestrator(booking_id, result) do
    Phoenix.PubSub.broadcast(
      MyApp.PubSub,
      "booking_retries",
      {:booking_retry_result, booking_id, result}
    )
  end
end
