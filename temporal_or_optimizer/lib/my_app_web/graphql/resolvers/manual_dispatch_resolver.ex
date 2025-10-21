defmodule MyAppWeb.GraphQL.Resolvers.ManualDispatchResolver do
  @moduledoc """
  GraphQL resolvers for manual dispatch operations with intelligent suggestions.
  """

  require Logger
  alias ManualDispatch
  alias DSPySchedulingService
  alias AuditLogging

  # ==============================================================================
  # QUERY RESOLVERS
  # ==============================================================================

  def suggest_crews(_parent, args, %{context: %{current_user: user}}) do
    %{
      territory: territory,
      customer_address: customer_address,
      service_type: service_type,
      preferred_datetime: preferred_datetime,
      duration_minutes: duration_minutes
    } = args

    max_suggestions = args[:max_suggestions] || 5
    territory_string = to_string(territory)

    unless user_can_access_territory?(user, territory_string) do
      {:error, "Access denied for territory"}
    end

    Logger.info("Getting crew suggestions for #{territory_string} manual dispatch")

    case ManualDispatch.suggest_crew_for_timeslot(
      territory_string,
      preferred_datetime,
      duration_minutes
    ) do
      {:ok, suggestions} ->
        # Enhance suggestions with additional context
        enhanced_suggestions = Enum.take(suggestions, max_suggestions)
        |> Enum.map(&enhance_crew_suggestion(&1, customer_address, service_type))

        {:ok, enhanced_suggestions}

      {:error, reason} ->
        Logger.error("Failed to get crew suggestions: #{inspect(reason)}")
        {:error, format_error_message(reason)}
    end
  end

  def suggest_timeslots(_parent, args, %{context: %{current_user: user}}) do
    %{
      crew_id: crew_id,
      date: date,
      duration_minutes: duration_minutes
    } = args

    preferred_time_range = args[:preferred_time_range]

    # Verify user can access this crew
    case CrewManagement.get_crew(crew_id) do
      nil ->
        {:error, "Crew not found"}

      crew ->
        unless user_can_access_territory?(user, crew.service_area) do
          {:error, "Access denied"}
        end

        case ManualDispatch.suggest_timeslots_for_crew(
          crew_id,
          date,
          duration_minutes,
          preferred_time_range
        ) do
          {:ok, suggestions} ->
            {:ok, suggestions}

          {:error, reason} ->
            Logger.error("Failed to get timeslot suggestions: #{inspect(reason)}")
            {:error, format_error_message(reason)}
        end
    end
  end

  def get_customer_with_context(_parent, args, %{context: %{current_user: user}}) do
    cond do
      args[:customer_id] ->
        get_customer_by_id(args.customer_id, user)

      args[:phone] ->
        get_customer_by_phone(args.phone, user)

      args[:email] ->
        get_customer_by_email(args.email, user)

      true ->
        {:error, "Must provide customer_id, phone, or email"}
    end
  end

  def calculate_eta(_parent, args, %{context: %{current_user: user}}) do
    %{
      crew_id: crew_id,
      customer_address: customer_address,
      appointment_time: appointment_time
    } = args

    # Verify user can access this crew
    case CrewManagement.get_crew(crew_id) do
      nil ->
        {:error, "Crew not found"}

      crew ->
        unless user_can_access_territory?(user, crew.service_area) do
          {:error, "Access denied"}
        end

        case ManualDispatch.calculate_eta_window(
          crew_id,
          customer_address,
          appointment_time
        ) do
          {:ok, eta_calculation} ->
            {:ok, eta_calculation}

          {:error, reason} ->
            Logger.error("Failed to calculate ETA: #{inspect(reason)}")
            {:error, format_error_message(reason)}
        end
    end
  end

  # ==============================================================================
  # MUTATION RESOLVERS
  # ==============================================================================

  def create_manual_job(_parent, %{input: manual_input}, %{context: %{current_user: user}}) do
    service_area = determine_service_area_from_manual_input(manual_input)

    unless user_can_access_territory?(user, service_area) do
      {:error, "Access denied for territory"}
    end

    # Add user context to manual input
    enhanced_input = Map.merge(manual_input, %{
      created_by: user.id,
      creation_method: "manual_dispatch",
      service_area: service_area
    })

    Logger.info("Creating manual job for #{service_area} by user #{user.id}")

    case ManualDispatch.create_manual_job(enhanced_input) do
      {:ok, job_result} ->
        AuditLogging.log_event(
          "manual_job_created",
          "job",
          job_result.job_id,
          %{
            service_area: service_area,
            crew_id: manual_input.crew_id,
            service_type: manual_input.service_type,
            manual_dispatch: true
          },
          user.id
        )

        # Publish real-time update
        publish_manual_job_created(job_result, service_area)

        {:ok, %{
          success: true,
          job: format_manual_job_result(job_result),
          errors: []
        }}

      {:error, reason} ->
        Logger.error("Manual job creation failed: #{inspect(reason)}")

        {:ok, %{
          success: false,
          job: nil,
          errors: [format_manual_job_error(reason)]
        }}
    end
  end

  def assign_crew_to_job(_parent, args, %{context: %{current_user: user}}) do
    %{
      job_id: hcp_job_id,
      crew_id: crew_id,
      scheduled_start: scheduled_start,
      estimated_duration: estimated_duration
    } = args

    # Verify user can access this crew's territory
    case CrewManagement.get_crew(crew_id) do
      nil ->
        {:error, "Crew not found"}

      crew ->
        unless user_can_access_territory?(user, crew.service_area) do
      {:error, "Access denied"}
        end

        case ManualDispatch.assign_crew_to_existing_job(
          hcp_job_id,
          crew_id,
          scheduled_start,
          estimated_duration,
          user.id
        ) do
          {:ok, assignment_result} ->
            AuditLogging.log_event(
              "crew_assigned_to_job",
              "job",
              hcp_job_id,
              %{
                crew_id: crew_id,
                scheduled_start: scheduled_start,
                estimated_duration: estimated_duration,
                assigned_by: user.id
              },
              user.id
            )

            {:ok, %{
              success: true,
              assignment: assignment_result,
              errors: []
            }}

          {:error, reason} ->
            {:ok, %{
              success: false,
              assignment: nil,
              errors: [format_assignment_error(reason)]
            }}
        end
    end
  end

  # ==============================================================================
  # HELPER FUNCTIONS
  # ==============================================================================

  defp enhance_crew_suggestion(suggestion, customer_address, service_type) do
    # Add additional context to crew suggestions
    crew = suggestion.crew

    # Get recent performance for this service type
    recent_performance = get_crew_service_performance(crew.id, service_type)

    # Calculate drive time estimate
    drive_time = estimate_drive_time(crew.home_address, customer_address, crew.service_area)

    Map.merge(suggestion, %{
      recent_performance: recent_performance,
      estimated_drive_time: drive_time,
      service_type_experience: get_service_type_experience(crew.id, service_type)
    })
  end

  defp get_customer_by_id(customer_id, user) do
    case ManualDispatch.get_customer_with_history(customer_id) do
      {:ok, customer_context} ->
        # Verify user can access customer's territory
        if customer_in_accessible_territory?(customer_context.customer, user) do
          {:ok, customer_context}
        else
          {:error, "Access denied"}
        end

      {:error, reason} ->
        {:error, format_error_message(reason)}
    end
  end

  defp get_customer_by_phone(phone, user) do
    case ManualDispatch.find_customer_by_phone(phone) do
      {:ok, customer_context} ->
        if customer_in_accessible_territory?(customer_context.customer, user) do
          {:ok, customer_context}
        else
          {:error, "Access denied"}
        end

      {:error, :not_found} ->
        # Return empty context for new customer
        {:ok, %{
          customer: nil,
          booking_history: [],
          preferences: %{},
          ai_context: %{},
          total_bookings: 0
        }}

      {:error, reason} ->
        {:error, format_error_message(reason)}
    end
  end

  defp get_customer_by_email(email, user) do
    case ManualDispatch.find_customer_by_email(email) do
      {:ok, customer_context} ->
        if customer_in_accessible_territory?(customer_context.customer, user) do
          {:ok, customer_context}
        else
          {:error, "Access denied"}
        end

      {:error, :not_found} ->
        {:ok, %{
          customer: nil,
          booking_history: [],
          preferences: %{},
          ai_context: %{},
          total_bookings: 0
        }}

      {:error, reason} ->
        {:error, format_error_message(reason)}
    end
  end

  defp customer_in_accessible_territory?(customer, user) do
    if customer && customer.addresses do
      customer_territories = Enum.map(customer.addresses, &determine_address_territory/1)
      Enum.any?(customer_territories, &(&1 in (user.service_areas || [])))
    else
      true  # Allow access if no specific territory determined
    end
  end

  defp determine_address_territory(address) do
    address_string = "#{address.street} #{address.city} #{address.state}"

    cond do
      String.contains?(String.downcase(address_string), "texas") or
      String.contains?(String.downcase(address_string), "tx") -> "texas"

      String.contains?(String.downcase(address_string), "california") or
      String.contains?(String.downcase(address_string), "ca") -> "california"

      true -> "unknown"
    end
  end

  defp determine_service_area_from_manual_input(manual_input) do
    address = get_in(manual_input, [:customer, :address])

    if address do
      address_string = "#{address.street} #{address.city} #{address.state}"
      determine_address_territory(address)
    else
      "unknown"
    end
  end

  defp get_crew_service_performance(crew_id, service_type) do
    # Get recent performance data for this crew and service type
    case AuditLogging.get_crew_service_performance(crew_id, service_type, days: 30) do
      {:ok, performance} -> performance
      _ -> %{avg_duration: nil, completion_rate: nil, satisfaction: nil}
    end
  end

  defp estimate_drive_time(_from_address, _to_address, service_area) do
    # Simplified drive time estimation based on service area
    base_time = case service_area do
      "california" -> 25  # Heavy traffic baseline
      "texas" -> 15       # Light traffic baseline
      _ -> 20
    end

    # Add some variation
    base_time + :rand.uniform(10)
  end

  defp get_service_type_experience(crew_id, service_type) do
    case AuditLogging.get_crew_service_type_stats(crew_id, service_type) do
      {:ok, stats} ->
        %{
          jobs_completed: stats.total_jobs,
          avg_rating: stats.avg_customer_rating,
          expertise_level: calculate_expertise_level(stats.total_jobs)
        }

      _ ->
        %{jobs_completed: 0, avg_rating: nil, expertise_level: "beginner"}
    end
  end

  defp calculate_expertise_level(job_count) do
    cond do
      job_count >= 50 -> "expert"
      job_count >= 20 -> "experienced"
      job_count >= 5 -> "competent"
      true -> "beginner"
    end
  end

  defp format_manual_job_result(job_result) do
    %{
      job_id: job_result.job_id,
      hcp_job_id: job_result.hcp_job_id,
      service_area: job_result.service_area,
      assigned_crew: job_result.assigned_crew,
      customer: job_result.customer,
      service_type: job_result.service_type,
      scheduled_datetime: job_result.scheduled_datetime,
      estimated_duration: job_result.estimated_duration,
      eta_window: job_result.eta_window,
      created_at: DateTime.utc_now()
    }
  end

  defp format_manual_job_error(reason) do
    %{
      field: nil,
      message: format_error_message(reason),
      code: to_string(reason)
    }
  end

  defp format_assignment_error(reason) do
    %{
      field: nil,
      message: format_error_message(reason),
      code: to_string(reason)
    }
  end

  defp format_error_message(:no_available_crews), do: "No crews available for the requested time"
  defp format_error_message(:invalid_address), do: "Unable to process the provided address"
  defp format_error_message(:crew_not_available), do: "Selected crew is not available"
  defp format_error_message(:scheduling_conflict), do: "Scheduling conflict detected"
  defp format_error_message(:customer_not_found), do: "Customer not found"
  defp format_error_message(:job_not_found), do: "Job not found"
  defp format_error_message(_), do: "An error occurred processing the request"

  defp publish_manual_job_created(job_result, service_area) do
    Absinthe.Subscription.publish(
      MyAppWeb.Endpoint,
      %{job: job_result, event: :manual_created},
      territory_updates: service_area
    )
  end

  defp user_can_access_territory?(user, territory) do
    territory in (user.service_areas || [])
  end
end
