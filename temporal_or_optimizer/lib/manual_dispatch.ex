defmodule ManualDispatch do
  @moduledoc """
  Human-In-The-Loop manual job creation with intelligent AI suggestions.

  Features:
  - Customer lookup with historical context from Qdrant
  - Intelligent crew suggestions based on location, skills, and history
  - Territory-specific ETA calculations (CA heavy traffic vs TX light traffic)
  - Real-time availability checking with conflict warnings
  - GraphQL mutations for frontend integration
  - Complete audit trail for manual bookings
  """

  use GenServer
  import Ecto.Query
  require Logger

  alias ManualDispatch.{CustomerLookup, CrewSuggestion, ETACalculation}
  alias TimeSlotInventory.InventoryService
  alias CrewManagement
  alias QdrantEmbeddingService
  alias BookingOrchestrator
  alias AuditLogging

  # State structure for caching and performance
  defstruct [
    # Caches for fast lookups
    customer_cache: %{},           # customer_id => customer_data_with_history
    crew_suggestions_cache: %{},   # territory+datetime => [suggested_crews]
    eta_calculations_cache: %{},    # crew_id+address => eta_data

    # Territory-specific settings
    territory_settings: %{
      texas: %{
        default_eta_window: 35,    # 30-45 minute windows
        traffic_buffer: 1.2,       # 20% traffic buffer
        service_radius_miles: 25
      },
      california: %{
        default_eta_window: 52,    # 45-60 minute windows
        traffic_buffer: 1.5,       # 50% traffic buffer for heavy traffic
        service_radius_miles: 20   # Smaller radius due to density
      }
    },

    # Active manual bookings tracking
    active_manual_bookings: %{},   # booking_id => booking_state
    last_cache_refresh: nil
  ]

  # ==========================================================================
  # PUBLIC API
  # ==========================================================================

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, %__MODULE__{},
      opts ++ [name: __MODULE__])
  end

  @doc """
  Get customer with complete historical context for manual dispatch

  ## Examples
      iex> ManualDispatch.get_customer_with_history("cust_123")
      {:ok, %{customer: %{...}, history: [...], preferences: [...], suggested_service: "deep_clean"}}
  """
  def get_customer_with_history(customer_id) do
    GenServer.call(__MODULE__, {:get_customer_with_history, customer_id})
  end

  @doc """
  Create new customer and get intelligent crew suggestions
  """
  def create_customer_and_suggest_crew(customer_data) do
    GenServer.call(__MODULE__, {:create_customer_and_suggest_crew, customer_data})
  end

  @doc """
  Get intelligent crew suggestions for specific territory, time, and service

  ## Examples
      iex> ManualDispatch.suggest_crew_for_timeslot("california", ~U[2025-09-25 14:00:00Z], 180)
      {:ok, [%{crew: %{...}, availability_score: 0.9, eta_window: "2:00 PM - 3:00 PM", distance_miles: 5.2}]}
  """
  def suggest_crew_for_timeslot(territory, datetime, service_duration_minutes) do
    GenServer.call(__MODULE__, {:suggest_crew_for_timeslot, territory, datetime, service_duration_minutes})
  end

  @doc """
  Get available time slots for specific crew with intelligent suggestions
  """
  def suggest_timeslots_for_crew(crew_id, date, service_duration_minutes) do
    GenServer.call(__MODULE__, {:suggest_timeslots_for_crew, crew_id, date, service_duration_minutes})
  end

  @doc """
  Calculate accurate ETA window for crew at customer address
  Territory-specific: CA 45-60min windows, TX 30-45min windows
  """
  def calculate_eta_window(crew_id, customer_address, appointment_time) do
    GenServer.call(__MODULE__, {:calculate_eta_window, crew_id, customer_address, appointment_time})
  end

  @doc """
  Create manual job with full validation and intelligent defaults
  """
  def create_manual_job(manual_job_params, opts \\ []) do
    GenServer.call(__MODULE__, {:create_manual_job, manual_job_params, opts}, 30_000)
  end

  @doc """
  Quick crew availability check for manual scheduling
  """
  def check_crew_quick_availability(crew_id, date_range) do
    GenServer.call(__MODULE__, {:check_crew_quick_availability, crew_id, date_range})
  end

  @doc """
  Get territory capacity and utilization for manual dispatch planning
  """
  def get_territory_capacity_overview(territory, date_range) do
    GenServer.call(__MODULE__, {:get_territory_capacity_overview, territory, date_range})
  end

  @doc """
  Search customers by name, phone, or address with fuzzy matching
  """
  def search_customers(search_query, territory \\ nil) do
    GenServer.call(__MODULE__, {:search_customers, search_query, territory})
  end

  # ==========================================================================
  # GENSERVER CALLBACKS
  # ==========================================================================

  def init(state) do
    # Schedule periodic cache refresh
    :timer.send_interval(300_000, :refresh_caches)  # Every 5 minutes

    # Subscribe to booking events for cache invalidation
    Phoenix.PubSub.subscribe(MyApp.PubSub, "booking_events")
    Phoenix.PubSub.subscribe(MyApp.PubSub, "crew_events")
    Phoenix.PubSub.subscribe(MyApp.PubSub, "inventory_events")

    Logger.info("ManualDispatch service started with territory-specific ETA calculations")

    {:ok, state}
  end

  def handle_call({:get_customer_with_history, customer_id}, _from, state) do
    # Check cache first
    case Map.get(state.customer_cache, customer_id) do
      nil ->
        # Load customer with full context
        customer_result = load_customer_with_complete_context(customer_id)

        case customer_result do
          {:ok, customer_data} ->
            # Cache the result
            updated_cache = Map.put(state.customer_cache, customer_id, customer_data)
            {:reply, {:ok, customer_data}, %{state | customer_cache: updated_cache}}

          error ->
            {:reply, error, state}
        end

      cached_customer ->
        {:reply, {:ok, cached_customer}, state}
    end
  end

  def handle_call({:create_customer_and_suggest_crew, customer_data}, _from, state) do
    # Determine territory from address
    territory = determine_territory_from_address(customer_data.address)

    result = MyApp.Repo.transaction(fn ->
      # Create customer in HCP
      case HCPService.create_customer(customer_data) do
        {:ok, hcp_customer} ->
          # Get intelligent crew suggestions for this customer
          crew_suggestions = get_intelligent_crew_suggestions_for_new_customer(
            customer_data,
            territory,
            state.territory_settings
          )

          # Store customer context in Qdrant for future reference
          store_new_customer_context(hcp_customer, territory)

          %{
            customer: hcp_customer,
            territory: territory,
            suggested_crews: crew_suggestions,
            service_area_info: get_territory_info(territory),
            next_available_slots: get_next_available_slots_for_territory(territory, 5)
          }

        {:error, reason} ->
          MyApp.Repo.rollback(reason)
      end
    end)

    case result do
      {:ok, creation_result} ->
        # Log manual customer creation
        AuditLogging.log_event(
          "created",
          "customer",
          creation_result.customer.id,
          %{
            customer_data: customer_data,
            territory: territory,
            created_via: "manual_dispatch"
          },
          "manual_dispatcher"
        )

        {:reply, {:ok, creation_result}, state}

      {:error, error} ->
        {:reply, {:error, error}, state}
    end
  end

  def handle_call({:suggest_crew_for_timeslot, territory, datetime, service_duration_minutes}, _from, state) do
    # Check suggestions cache
    cache_key = build_suggestion_cache_key(territory, datetime, service_duration_minutes)

    case Map.get(state.crew_suggestions_cache, cache_key) do
      nil ->
        # Generate fresh suggestions
        suggestions = generate_crew_suggestions_for_timeslot(
          territory,
          datetime,
          service_duration_minutes,
          state.territory_settings
        )

        # Cache suggestions (valid for 10 minutes)
        cached_suggestion = %{
          suggestions: suggestions,
          cached_at: DateTime.utc_now()
        }

        updated_cache = Map.put(state.crew_suggestions_cache, cache_key, cached_suggestion)
        {:reply, {:ok, suggestions}, %{state | crew_suggestions_cache: updated_cache}}

      cached_data ->
        # Check if cache is still fresh (10 minutes)
        if DateTime.diff(DateTime.utc_now(), cached_data.cached_at, :second) < 600 do
          {:reply, {:ok, cached_data.suggestions}, state}
        else
          # Cache expired, generate fresh suggestions
          suggestions = generate_crew_suggestions_for_timeslot(
            territory,
            datetime,
            service_duration_minutes,
            state.territory_settings
          )

          cached_suggestion = %{
            suggestions: suggestions,
            cached_at: DateTime.utc_now()
          }

          updated_cache = Map.put(state.crew_suggestions_cache, cache_key, cached_suggestion)
          {:reply, {:ok, suggestions}, %{state | crew_suggestions_cache: updated_cache}}
        end
    end
  end

  def handle_call({:suggest_timeslots_for_crew, crew_id, date, service_duration_minutes}, _from, state) do
    territory = determine_crew_territory(crew_id)

    # Get crew's availability for the entire day
    case InventoryService.get_employee_schedule(crew_id, date) do
      {:ok, schedule} ->
        # Find available time slots
        available_slots = find_available_timeslots_in_schedule(
          schedule.time_slots,
          service_duration_minutes
        )

        # Enhance with intelligent suggestions
        enhanced_suggestions = enhance_timeslot_suggestions(
          available_slots,
          crew_id,
          territory,
          state.territory_settings
        )

        {:reply, {:ok, enhanced_suggestions}, state}

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  def handle_call({:calculate_eta_window, crew_id, customer_address, appointment_time}, _from, state) do
    territory = determine_crew_territory(crew_id)
    territory_settings = Map.get(state.territory_settings, String.to_atom(territory))

    # Check ETA cache
    eta_cache_key = "#{crew_id}_#{customer_address}_#{DateTime.to_date(appointment_time)}"

    case Map.get(state.eta_calculations_cache, eta_cache_key) do
      nil ->
        # Calculate fresh ETA
        eta_result = calculate_territory_specific_eta(
          crew_id,
          customer_address,
          appointment_time,
          territory,
          territory_settings
        )

        case eta_result do
          {:ok, eta_data} ->
            # Cache ETA calculation (valid for 2 hours)
            cached_eta = %{
              eta_data: eta_data,
              cached_at: DateTime.utc_now()
            }

            updated_cache = Map.put(state.eta_calculations_cache, eta_cache_key, cached_eta)
            {:reply, {:ok, eta_data}, %{state | eta_calculations_cache: updated_cache}}

          error ->
            {:reply, error, state}
        end

      cached_eta ->
        # Check if cache is still fresh (2 hours)
        if DateTime.diff(DateTime.utc_now(), cached_eta.cached_at, :second) < 7200 do
          {:reply, {:ok, cached_eta.eta_data}, state}
        else
          # Recalculate ETA
          eta_result = calculate_territory_specific_eta(
            crew_id,
            customer_address,
            appointment_time,
            territory,
            territory_settings
          )

          case eta_result do
            {:ok, eta_data} ->
              cached_eta = %{
                eta_data: eta_data,
                cached_at: DateTime.utc_now()
              }

              updated_cache = Map.put(state.eta_calculations_cache, eta_cache_key, cached_eta)
              {:reply, {:ok, eta_data}, %{state | eta_calculations_cache: updated_cache}}

            error ->
              {:reply, error, state}
          end
        end
    end
  end

  def handle_call({:create_manual_job, manual_job_params, opts}, _from, state) do
    booking_id = generate_manual_booking_id()

    # Track manual booking
    booking_state = %{
      id: booking_id,
      params: manual_job_params,
      status: :validating,
      created_by: Keyword.get(opts, :created_by, "manual_dispatcher"),
      started_at: DateTime.utc_now(),
      steps_completed: []
    }

    updated_state = put_in(state.active_manual_bookings[booking_id], booking_state)

    # Execute manual booking workflow
    spawn_link(fn ->
      execute_manual_booking_workflow(booking_id, manual_job_params, opts)
    end)

    {:reply, {:ok, %{booking_id: booking_id, status: :processing}}, updated_state}
  end

  def handle_call({:check_crew_quick_availability, crew_id, date_range}, _from, state) do
    {start_date, end_date} = normalize_date_range(date_range)
    territory = determine_crew_territory(crew_id)

    # Quick availability check across date range
    availability_summary = check_crew_availability_summary(crew_id, start_date, end_date)

    # Enhance with territory-specific insights
    enhanced_summary = %{
      crew_id: crew_id,
      territory: territory,
      date_range: {start_date, end_date},
      availability_summary: availability_summary,
      utilization_percentage: calculate_crew_utilization(availability_summary),
      recommended_slots: get_recommended_booking_slots(availability_summary, territory),
      conflicts: identify_potential_conflicts(availability_summary),
      time_off_periods: get_crew_time_off_in_range(crew_id, start_date, end_date)
    }

    {:reply, {:ok, enhanced_summary}, state}
  end

  def handle_call({:get_territory_capacity_overview, territory, date_range}, _from, state) do
    {start_date, end_date} = normalize_date_range(date_range)
    territory_settings = Map.get(state.territory_settings, String.to_atom(territory))

    # Get territory capacity data
    capacity_overview = calculate_territory_capacity_overview(territory, start_date, end_date, territory_settings)

    {:reply, {:ok, capacity_overview}, state}
  end

  def handle_call({:search_customers, search_query, territory}, _from, state) do
    # Search customers with fuzzy matching
    search_results = search_customers_with_context(search_query, territory)

    {:reply, {:ok, search_results}, state}
  end

  # Handle cache invalidation events
  def handle_info({:booking_completed, event_data}, state) do
    # Invalidate relevant caches
    updated_state = invalidate_caches_for_territory(state, event_data.service_area)
    {:noreply, updated_state}
  end

  def handle_info({:crew_updated, event_data}, state) do
    # Clear crew-specific caches
    updated_state = clear_crew_caches(state, event_data.crew_id)
    {:noreply, updated_state}
  end

  # Periodic cache refresh
  def handle_info(:refresh_caches, state) do
    # Clean expired cache entries
    now = DateTime.utc_now()

    # Clean customer cache (keep entries for 1 hour)
    updated_customer_cache = Enum.filter(state.customer_cache, fn {_key, customer_data} ->
      DateTime.diff(now, customer_data.cached_at, :second) < 3600
    end) |> Enum.into(%{})

    # Clean suggestions cache (keep entries for 10 minutes)
    updated_suggestions_cache = Enum.filter(state.crew_suggestions_cache, fn {_key, cached_data} ->
      DateTime.diff(now, cached_data.cached_at, :second) < 600
    end) |> Enum.into(%{})

    # Clean ETA cache (keep entries for 2 hours)
    updated_eta_cache = Enum.filter(state.eta_calculations_cache, fn {_key, cached_eta} ->
      DateTime.diff(now, cached_eta.cached_at, :second) < 7200
    end) |> Enum.into(%{})

    {:noreply, %{
      state |
      customer_cache: updated_customer_cache,
      crew_suggestions_cache: updated_suggestions_cache,
      eta_calculations_cache: updated_eta_cache,
      last_cache_refresh: now
    }}
  end

  # ==========================================================================
  # CUSTOMER CONTEXT AND HISTORY FUNCTIONS
  # ==========================================================================

  defp load_customer_with_complete_context(customer_id) do
    # Load customer from HCP
    case HCPService.get_customer(customer_id) do
      {:ok, hcp_customer} ->
        # Get historical context from Qdrant
        customer_context = QdrantEmbeddingService.find_customer_context(
          hcp_customer.mobile_number,
          hcp_customer.email
        )

        case customer_context do
          {:ok, context} ->
            # Combine HCP data with AI context
            complete_customer = %{
              customer: hcp_customer,
              history: context.history,
              preferences: context.preferences,
              notes: context.notes,
              suggested_service: suggest_service_from_history(context.history),
              last_service_date: extract_last_service_date(context.history),
              preferred_crew: extract_preferred_crew(context.history),
              special_instructions: extract_special_instructions(context.notes),
              territory: determine_territory_from_address(hcp_customer.address),
              cached_at: DateTime.utc_now()
            }

            {:ok, complete_customer}

          {:error, _} ->
            # No AI context available, return basic customer data
            basic_customer = %{
              customer: hcp_customer,
              history: [],
              preferences: [],
              notes: [],
              suggested_service: "standard_house_clean",
              territory: determine_territory_from_address(hcp_customer.address),
              cached_at: DateTime.utc_now()
            }

            {:ok, basic_customer}
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp suggest_service_from_history([]), do: "standard_house_clean"
  defp suggest_service_from_history(history) do
    # Analyze history to suggest most appropriate service
    recent_services = history
                     |> Enum.take(3)  # Last 3 services
                     |> Enum.map(& &1.service_type)

    # Find most common service type
    recent_services
    |> Enum.frequencies()
    |> Enum.max_by(fn {_service, count} -> count end, fn -> {"standard_house_clean", 1} end)
    |> elem(0)
  end

  defp extract_last_service_date([]), do: nil
  defp extract_last_service_date(history) do
    history
    |> List.first()
    |> Map.get(:booking_date)
  end

  defp extract_preferred_crew([]), do: nil
  defp extract_preferred_crew(history) do
    # Find most frequently used crew
    history
    |> Enum.map(& &1.crew_id)
    |> Enum.frequencies()
    |> Enum.max_by(fn {_crew, count} -> count end, fn -> {nil, 0} end)
    |> case do
      {nil, 0} -> nil
      {crew_id, _count} -> crew_id
    end
  end

  defp extract_special_instructions(notes) do
    # Extract important notes/instructions
    notes
    |> Enum.filter(fn note -> String.length(note) > 10 end)  # Filter out short notes
    |> Enum.take(3)  # Keep top 3 most important
  end

  defp store_new_customer_context(hcp_customer, territory) do
    # Store new customer in Qdrant for future context
    context_text = "New customer in #{territory}: #{hcp_customer.first_name} #{hcp_customer.last_name} at #{hcp_customer.address}"

    QdrantEmbeddingService.store_context(%{
      type: "new_customer",
      customer_id: hcp_customer.id,
      customer_phone: hcp_customer.mobile_number,
      customer_email: hcp_customer.email,
      territory: territory,
      text: context_text,
      metadata: %{
        customer_data: hcp_customer,
        created_via: "manual_dispatch"
      },
      timestamp: DateTime.utc_now()
    })
  end

  # ==========================================================================
  # INTELLIGENT CREW SUGGESTION FUNCTIONS
  # ==========================================================================

  defp get_intelligent_crew_suggestions_for_new_customer(customer_data, territory, territory_settings) do
    # Get all active crews in territory
    available_crews = CrewManagement.get_crews_by_service_area(territory)

    # Score crews based on multiple factors
    Enum.map(available_crews, fn crew ->
      distance_score = calculate_distance_score_for_crew(crew, customer_data.address, territory)
      availability_score = calculate_crew_current_availability(crew.id)
      specialization_score = calculate_crew_specialization_score(crew, "standard_house_clean")

      total_score = (distance_score * 0.4) + (availability_score * 0.4) + (specialization_score * 0.2)

      %{
        crew: crew,
        total_score: total_score,
        distance_miles: get_estimated_distance(crew, customer_data.address),
        current_availability: availability_score,
        specialization_match: specialization_score,
        recommended_slots: get_crew_recommended_slots(crew.id, territory_settings)
      }
    end)
    |> Enum.sort_by(& &1.total_score, :desc)
    |> Enum.take(5)  # Top 5 suggestions
  end

  defp generate_crew_suggestions_for_timeslot(territory, datetime, service_duration_minutes, territory_settings) do
    available_crews = CrewManagement.get_crews_by_service_area(territory)

    # Filter crews by availability at the requested time
    available_at_time = Enum.filter(available_crews, fn crew ->
      case InventoryService.check_availability(crew.id, datetime, service_duration_minutes) do
        {:available, _} -> true
        _ -> false
      end
    end)

    # Score and enhance with territory-specific data
    Enum.map(available_at_time, fn crew ->
      availability_score = calculate_detailed_availability_score(crew.id, datetime)
      efficiency_score = calculate_crew_efficiency_score(crew.id, territory)

      %{
        crew: crew,
        availability_score: availability_score,
        efficiency_score: efficiency_score,
        estimated_travel_time: get_estimated_travel_time_to_territory_center(crew, territory),
        current_jobs_today: get_crew_jobs_count_for_date(crew.id, DateTime.to_date(datetime)),
        recommended_eta_window: calculate_recommended_eta_window(crew.id, datetime, territory_settings)
      }
    end)
    |> Enum.sort_by(fn suggestion ->
      suggestion.availability_score + suggestion.efficiency_score
    end, :desc)
    |> Enum.take(8)  # Top 8 suggestions for manual selection
  end

  defp enhance_timeslot_suggestions(available_slots, crew_id, territory, territory_settings) do
    Enum.map(available_slots, fn slot ->
      # Calculate ETA window for this slot
      eta_window = calculate_slot_eta_window(slot, territory_settings)

      # Determine slot quality score
      quality_score = calculate_timeslot_quality_score(slot, crew_id, territory)

      # Get crew context for this time
      crew_context = get_crew_context_for_timeslot(crew_id, slot.start_time)

      %{
        time_slot: slot,
        eta_window: eta_window,
        quality_score: quality_score,
        recommended: quality_score > 0.7,
        crew_context: crew_context,
        territory_notes: get_territory_notes_for_timeslot(slot, territory)
      }
    end)
    |> Enum.sort_by(& &1.quality_score, :desc)
  end

  # ==========================================================================
  # TERRITORY-SPECIFIC ETA CALCULATION FUNCTIONS
  # ==========================================================================

  defp calculate_territory_specific_eta(crew_id, customer_address, appointment_time, territory, territory_settings) do
    # Get crew's current or previous location
    crew_location = get_crew_location_for_time(crew_id, appointment_time)

    # Calculate base travel time using MapBox
    case MapBoxService.calculate_distance_and_time(crew_location, customer_address) do
      {:ok, travel_data} ->
        base_travel_minutes = travel_data.duration_minutes

        # Apply territory-specific adjustments
        adjusted_travel_time = apply_territory_traffic_adjustments(
          base_travel_minutes,
          appointment_time,
          territory,
          territory_settings
        )

        # Calculate ETA window
        eta_window_minutes = territory_settings.default_eta_window
        earliest_eta = DateTime.add(appointment_time, adjusted_travel_time * 60, :second)
        latest_eta = DateTime.add(earliest_eta, eta_window_minutes * 60, :second)

        eta_data = %{
          base_travel_minutes: base_travel_minutes,
          adjusted_travel_minutes: adjusted_travel_time,
          eta_window_minutes: eta_window_minutes,
          earliest_arrival: earliest_eta,
          latest_arrival: latest_eta,
          confidence_level: calculate_eta_confidence(territory, appointment_time),
          territory_factors: %{
            traffic_buffer: territory_settings.traffic_buffer,
            peak_hours: is_peak_hours?(appointment_time, territory),
            weather_impact: get_weather_impact(appointment_time, territory)
          }
        }

        {:ok, eta_data}

      {:error, reason} ->
        # Fallback ETA calculation
        fallback_eta_data = calculate_fallback_eta(crew_id, customer_address, appointment_time, territory_settings)
        {:ok, fallback_eta_data}
    end
  end

  defp apply_territory_traffic_adjustments(base_minutes, appointment_time, territory, territory_settings) do
    hour = appointment_time.hour

    # Territory-specific peak hours and multipliers
    {peak_hours, peak_multiplier} = case territory do
      "california" -> {[7, 8, 9, 16, 17, 18, 19], 1.8}  # Heavy CA traffic
      "texas" -> {[7, 8, 17, 18], 1.3}                   # Moderate TX traffic
    end

    traffic_multiplier = if hour in peak_hours do
      peak_multiplier
    else
      territory_settings.traffic_buffer
    end

    round(base_minutes * traffic_multiplier)
  end

  defp calculate_fallback_eta(crew_id, customer_address, appointment_time, territory_settings) do
    # Simple fallback when MapBox fails
    estimated_travel_minutes = round(territory_settings.default_eta_window * 0.6)

    %{
      base_travel_minutes: estimated_travel_minutes,
      adjusted_travel_minutes: estimated_travel_minutes,
      eta_window_minutes: territory_settings.default_eta_window,
      earliest_arrival: DateTime.add(appointment_time, estimated_travel_minutes * 60, :second),
      latest_arrival: DateTime.add(appointment_time, territory_settings.default_eta_window * 60, :second),
      confidence_level: 0.6,  # Lower confidence for fallback
      fallback_used: true
    }
  end

  # ==========================================================================
  # MANUAL BOOKING WORKFLOW EXECUTION
  # ==========================================================================

  defp execute_manual_booking_workflow(booking_id, manual_job_params, opts) do
    Logger.info("Starting manual booking workflow for #{booking_id}")

    try do
      # Step 1: Validate parameters
      update_manual_booking_step(booking_id, :validating_params)
      validated_params = validate_manual_job_params(manual_job_params)

      # Step 2: Check availability
      update_manual_booking_step(booking_id, :checking_availability)
      case InventoryService.check_availability(
        validated_params.crew_id,
        validated_params.appointment_time,
        validated_params.service_duration
      ) do
        {:available, _slots} -> :ok
        {:unavailable, reason} -> throw({:error, {:availability_conflict, reason}})
      end

      # Step 3: Generate quote if needed
      update_manual_booking_step(booking_id, :generating_quote)
      quote = if validated_params.custom_pricing do
        validated_params.quote
      else
        generate_manual_booking_quote(validated_params)
      end

      # Step 4: Reserve time slot
      update_manual_booking_step(booking_id, :reserving_slot)
      {:ok, reservation} = InventoryService.reserve_time_slot(
        validated_params.crew_id,
        validated_params.appointment_time,
        validated_params.service_duration,
        customer_address: validated_params.customer_address,
        service_type: validated_params.service_type,
        expires_in_seconds: 1200,  # 20 minutes for manual booking
        created_by: "manual_dispatch"
      )

      # Step 5: Create HCP job
      update_manual_booking_step(booking_id, :creating_hcp_job)
      case create_hcp_job_from_manual_params(validated_params, quote) do
        {:ok, hcp_job} ->
          # Step 6: Confirm reservation
          update_manual_booking_step(booking_id, :confirming_booking)
          {:ok, _confirmed_slot} = InventoryService.confirm_reservation(
            reservation.id,
            %{
              job_id: hcp_job.id,
              customer_id: validated_params.customer_id,
              appointment_id: hcp_job.appointment_id
            }
          )

          # Step 7: Store manual booking context
          update_manual_booking_step(booking_id, :storing_context)
          store_manual_booking_context(booking_id, validated_params, hcp_job)

          # Success result
          result = {:ok, %{
            booking_id: booking_id,
            hcp_job_id: hcp_job.id,
            appointment_id: hcp_job.appointment_id,
            customer_id: validated_params.customer_id,
            crew_id: validated_params.crew_id,
            total_price: quote.final_price,
            created_via: "manual_dispatch"
          }}

          complete_manual_booking_workflow(booking_id, result)

        {:error, reason} ->
          # Cancel reservation on HCP failure
          InventoryService.cancel_reservation(reservation.id, "hcp_creation_failed")
          throw({:error, {:hcp_creation_failed, reason}})
      end

    rescue
      error ->
        Logger.error("Manual booking workflow failed for #{booking_id}: #{inspect(error)}")
        result = {:error, %{reason: error, booking_id: booking_id}}
        complete_manual_booking_workflow(booking_id, result)

    catch
      {level, reason} ->
        Logger.error("Manual booking workflow #{level} for #{booking_id}: #{inspect(reason)}")
        result = {level, %{reason: reason, booking_id: booking_id}}
        complete_manual_booking_workflow(booking_id, result)
    end
  end

  defp validate_manual_job_params(params) do
    # Comprehensive validation of manual job parameters
    required_fields = [:customer_id, :crew_id, :appointment_time, :service_duration, :service_type]

    Enum.each(required_fields, fn field ->
      unless Map.has_key?(params, field) do
        throw({:error, {:missing_field, field}})
      end
    end)

    # Additional validations
    if params.service_duration < 30 or params.service_duration > 480 do
      throw({:error, {:invalid_duration, "Duration must be between 30 and 480 minutes"}})
    end

    if DateTime.compare(params.appointment_time, DateTime.utc_now()) != :gt do
      throw({:error, {:invalid_time, "Appointment must be in the future"}})
    end

    params
  end

  defp generate_manual_booking_quote(params) do
    # Generate quote for manual booking
    territory = determine_crew_territory(params.crew_id)

    Quoting.calculate_quote(%{
      service_type: params.service_type,
      service_duration: params.service_duration,
      customer_address: params.customer_address,
      crew_id: params.crew_id,
      manual_booking: true
    }, territory)
  end

  defp create_hcp_job_from_manual_params(params, quote) do
    # Create HCP job with all required fields for manual booking
    job_data = %{
      customer_id: params.customer_id,
      description: build_manual_job_description(params),
      service_type: params.service_type,
      estimated_duration: params.service_duration,
      total_amount: quote.final_price,
      notes: params.notes || "Created via manual dispatch"
    }

    appointment_data = %{
      start_time: params.appointment_time,
      end_time: DateTime.add(params.appointment_time, params.service_duration * 60, :second),
      assigned_employee_ids: get_crew_hcp_employee_ids(params.crew_id),
      notes: "Manual dispatch booking"
    }

    HCPService.create_job_with_appointment(job_data, appointment_data)
  end

  defp build_manual_job_description(params) do
    base_description = "#{params.service_type} - Duration: #{params.service_duration} minutes"

    if params.special_instructions do
      "#{base_description} - Special Instructions: #{params.special_instructions}"
    else
      base_description
    end
  end

  defp store_manual_booking_context(booking_id, params, hcp_job) do
    # Store context in Qdrant for future learning
    context_text = "Manual booking created: #{params.service_type} for customer #{params.customer_id} with crew #{params.crew_id}"

    QdrantEmbeddingService.store_context(%{
      type: "manual_booking",
      booking_id: booking_id,
      hcp_job_id: hcp_job.id,
      customer_id: params.customer_id,
      crew_id: params.crew_id,
      text: context_text,
      metadata: params,
      timestamp: DateTime.utc_now()
    })
  end

  # ==========================================================================
  # HELPER FUNCTIONS
  # ==========================================================================

  defp determine_territory_from_address(address) when is_binary(address) do
    address_lower = String.downcase(address)
    cond do
      String.contains?(address_lower, "texas") or String.contains?(address_lower, " tx ") -> "texas"
      String.contains?(address_lower, "california") or String.contains?(address_lower, " ca ") -> "california"
      String.contains?(address_lower, "woodlands") -> "texas"
      String.contains?(address_lower, "orange county") -> "california"
      true -> "texas"  # Default fallback
    end
  end
  defp determine_territory_from_address(_), do: "texas"

  defp determine_crew_territory(crew_id) do
    case CrewManagement.get_crew_service_area(crew_id) do
      {:ok, service_area} -> service_area
      _ -> "texas"  # Default fallback
    end
  end

  defp build_suggestion_cache_key(territory, datetime, service_duration) do
    key_data = "#{territory}_#{DateTime.to_date(datetime)}_#{datetime.hour}_#{service_duration}"
    :crypto.hash(:md5, key_data) |> Base.encode16() |> String.slice(0, 16)
  end

  defp normalize_date_range({start_date, end_date}), do: {start_date, end_date}
  defp normalize_date_range(date) when is_struct(date, Date), do: {date, date}
  defp normalize_date_range(_), do: {Date.utc_today(), Date.utc_today()}

  defp generate_manual_booking_id do
    "manual_" <> (:crypto.strong_rand_bytes(8) |> Base.encode16(case: :lower))
  end

  defp update_manual_booking_step(booking_id, step) do
    GenServer.cast(__MODULE__, {:update_manual_booking_step, booking_id, step})
  end

  defp complete_manual_booking_workflow(booking_id, result) do
    GenServer.cast(__MODULE__, {:complete_manual_booking, booking_id, result})
  end

  # Placeholder implementations for complex helper functions
  defp find_available_timeslots_in_schedule(time_slots, duration), do: []
  defp calculate_distance_score_for_crew(crew, address, territory), do: 0.8
  defp calculate_crew_current_availability(crew_id), do: 0.7
  defp calculate_crew_specialization_score(crew, service_type), do: 0.6
  defp get_estimated_distance(crew, address), do: 8.5
  defp get_crew_recommended_slots(crew_id, territory_settings), do: []
  defp calculate_detailed_availability_score(crew_id, datetime), do: 0.8
  defp calculate_crew_efficiency_score(crew_id, territory), do: 0.7
  defp get_estimated_travel_time_to_territory_center(crew, territory), do: 25
  defp get_crew_jobs_count_for_date(crew_id, date), do: 2
  defp calculate_recommended_eta_window(crew_id, datetime, territory_settings), do: "2:00 PM - 3:00 PM"
  defp calculate_slot_eta_window(slot, territory_settings), do: "TBD"
  defp calculate_timeslot_quality_score(slot, crew_id, territory), do: 0.8
  defp get_crew_context_for_timeslot(crew_id, time), do: %{}
  defp get_territory_notes_for_timeslot(slot, territory), do: ""
  defp get_crew_location_for_time(crew_id, time), do: %{latitude: 30.0, longitude: -97.0}
  defp calculate_eta_confidence(territory, time), do: 0.85
  defp is_peak_hours?(datetime, territory), do: datetime.hour in [8, 17]
  defp get_weather_impact(datetime, territory), do: 1.0
  defp check_crew_availability_summary(crew_id, start_date, end_date), do: %{}
  defp calculate_crew_utilization(summary), do: 0.75
  defp get_recommended_booking_slots(summary, territory), do: []
  defp identify_potential_conflicts(summary), do: []
  defp get_crew_time_off_in_range(crew_id, start_date, end_date), do: []
  defp calculate_territory_capacity_overview(territory, start_date, end_date, settings), do: %{}
  defp search_customers_with_context(query, territory), do: []
  defp get_territory_info(territory), do: %{}
  defp get_next_available_slots_for_territory(territory, count), do: []
  defp get_crew_hcp_employee_ids(crew_id), do: []
  defp invalidate_caches_for_territory(state, territory), do: state
  defp clear_crew_caches(state, crew_id), do: state
end
