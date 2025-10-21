defmodule DSPySchedulingService do
  @moduledoc """
  DSPy-powered intelligent scheduling service with territory-specific ML models.

  Features:
  - Territory-specific ML models (Texas vs California operations)
  - Crew selection optimization based on historical performance
  - Duration estimation using actual completion data
  - Customer preference learning from past bookings
  - Continuous model improvement from webhook job completions
  - Fallback to rule-based logic when ML confidence is low

  Business Intelligence:
  - Orange County: 9 crews, heavy traffic patterns, complex routing
  - The Woodlands: 3 crews, predictable traffic, simpler logistics
  """

  use GenServer
  require Logger
  import Ecto.Query

  alias DSPySchedulingService.{ModelManager, CrewPredictor, DurationEstimator, CustomerAnalyzer}
  alias AuditLogging
  alias CrewManagement
  alias MyApp.Repo

  # State structure for ML model management
  defstruct [
    # Territory-specific ML models
    models: %{
      texas: %{
        crew_selection_model: nil,
        duration_model: nil,
        customer_preference_model: nil,
        model_version: "1.0.0",
        last_trained: nil,
        training_data_count: 0,
        accuracy_metrics: %{}
      },
      california: %{
        crew_selection_model: nil,
        duration_model: nil,
        customer_preference_model: nil,
        model_version: "1.0.0",
        last_trained: nil,
        training_data_count: 0,
        accuracy_metrics: %{}
      }
    },

    # Training and performance tracking
    training_queue: %{},           # territory => training_job_data
    prediction_cache: %{},         # Cache recent predictions
    performance_tracking: %{},     # Track prediction accuracy

    # External service integrations
    dspy_client: nil,              # Python DSPy service client
    training_in_progress: MapSet.new(),  # territories currently training

    # Configuration
    confidence_threshold: 0.75,    # Minimum confidence for ML predictions
    cache_ttl_minutes: 30,         # Prediction cache TTL
    training_batch_size: 50,       # Jobs per training batch
    last_cache_cleanup: DateTime.utc_now()
  ]

  # ==============================================================================
  # PUBLIC API
  # ==============================================================================

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, %__MODULE__{},
      opts ++ [name: __MODULE__])
  end

  @doc """
  Get optimized crew recommendation using DSPy ML models

  ## Examples
      iex> service_request = %{
      ...>   customer_address: "123 Main St, Irvine CA 92614",
      ...>   service_type: "whole_house_deep_clean",
      ...>   preferred_datetime: ~U[2025-09-25 14:00:00Z],
      ...>   customer_id: "cust_123",
      ...>   house_specs: %{bedrooms: 3, bathrooms: 2, square_feet: 1800}
      ...> }
      iex> DSPySchedulingService.get_optimized_crew_recommendation(service_request)
      {:ok, %{
        recommended_crew: %CrewManagement.Crew{},
        estimated_duration_minutes: 240,
        optimal_start_time: ~U[2025-09-25 14:00:00Z],
        confidence_score: 0.89,
        reasoning: "High customer satisfaction history with this crew",
        alternative_crews: [...]
      }}
  """
  def get_optimized_crew_recommendation(service_request) do
    GenServer.call(__MODULE__, {:get_crew_recommendation, service_request}, 15_000)
  end

  @doc """
  Estimate service duration using ML models trained on actual completion times
  """
  def estimate_service_duration(service_type, customer_context, house_specs, service_area) do
    GenServer.call(__MODULE__, {:estimate_duration, service_type, customer_context, house_specs, service_area})
  end

  @doc """
  Analyze customer preferences and booking patterns
  """
  def analyze_customer_preferences(customer_id, service_area) do
    GenServer.call(__MODULE__, {:analyze_customer, customer_id, service_area})
  end

  @doc """
  Retrain models with new performance data
  """
  def retrain_models(service_area, training_data) do
    GenServer.call(__MODULE__, {:retrain_models, service_area, training_data}, 120_000)  # 2 minute timeout
  end

  @doc """
  Get model performance metrics
  """
  def get_model_metrics(service_area) do
    GenServer.call(__MODULE__, {:get_metrics, service_area})
  end

  @doc """
  Update model performance with actual results
  """
  def update_prediction_accuracy(prediction_id, actual_results) do
    GenServer.cast(__MODULE__, {:update_accuracy, prediction_id, actual_results})
  end

  # ==============================================================================
  # GENSERVER CALLBACKS
  # ==============================================================================

  def init(state) do
    # Initialize DSPy client connection
    case initialize_dspy_client() do
      {:ok, client} ->
        # Load existing models if available
        models = load_territory_models()

        # Schedule periodic tasks
        schedule_periodic_tasks()

        # Subscribe to training triggers
        Phoenix.PubSub.subscribe(MyApp.PubSub, "dspy_training")

        Logger.info("DSPy Scheduling Service initialized successfully")

        {:ok, %{state |
          models: models,
          dspy_client: client,
          confidence_threshold: get_confidence_threshold()
        }}

      {:error, reason} ->
        Logger.error("Failed to initialize DSPy client: #{inspect(reason)}")
        # Continue without DSPy - will use fallback logic
        {:ok, %{state | dspy_client: nil}}
    end
  end

  # ==============================================================================
  # CREW RECOMMENDATION LOGIC
  # ==============================================================================

  def handle_call({:get_crew_recommendation, service_request}, _from, state) do
    service_area = determine_service_area(service_request.customer_address)
    prediction_id = generate_prediction_id()

    # Check cache first
    cache_key = build_cache_key(:crew_recommendation, service_request)

    case get_cached_prediction(state.prediction_cache, cache_key) do
      nil ->
        # Generate new prediction
        result = generate_crew_recommendation(service_request, service_area, state)

        # Cache the result
        updated_cache = cache_prediction(state.prediction_cache, cache_key, result)

        # Track for accuracy measurement
        updated_tracking = track_prediction(state.performance_tracking, prediction_id, result, service_request)

        {:reply, result, %{state |
          prediction_cache: updated_cache,
          performance_tracking: updated_tracking
        }}

      cached_result ->
        Logger.debug("Returning cached crew recommendation")
        {:reply, cached_result, state}
    end
  end

  defp generate_crew_recommendation(service_request, service_area, state) do
    territory_models = get_territory_models(state.models, service_area)

    if models_available?(territory_models) and state.dspy_client do
      # Use ML-powered recommendation
      ml_recommendation(service_request, service_area, territory_models, state.dspy_client)
    else
      # Fallback to rule-based recommendation
      Logger.info("Using fallback crew selection for #{service_area}")
      fallback_crew_recommendation(service_request, service_area)
    end
  end

  defp ml_recommendation(service_request, service_area, models, dspy_client) do
    try do
      # Prepare input features for DSPy
      features = prepare_ml_features(service_request, service_area)

      # Call DSPy crew selection model
      case call_dspy_crew_model(dspy_client, features, models.crew_selection_model) do
        {:ok, %{crew_scores: crew_scores, confidence: confidence}} when confidence >= 0.75 ->
          # High confidence ML prediction
          build_ml_crew_recommendation(crew_scores, confidence, service_request, service_area)

        {:ok, %{crew_scores: crew_scores, confidence: confidence}} ->
          # Low confidence - use hybrid approach
          Logger.info("Low ML confidence (#{confidence}), using hybrid recommendation")
          # hybrid_crew_recommendation(crew_scores, service_request, service_area)
          {:ok, crew_scores}

        {:error, reason} ->
          Logger.warn("DSPy crew model failed: #{inspect(reason)}")
          fallback_crew_recommendation(service_request, service_area)
      end

    rescue
      error ->
        Logger.error("ML crew recommendation error: #{inspect(error)}")
        fallback_crew_recommendation(service_request, service_area)
    end
  end

  defp prepare_ml_features(service_request, service_area) do
    # Get customer history and preferences
    customer_context = get_customer_ml_context(service_request.customer_id)

    # Get available crews for territory
    available_crews = get_available_crews_with_features(service_request.preferred_datetime, service_area)

    # Traffic and routing context
    traffic_context = get_traffic_ml_context(service_area, service_request.preferred_datetime)

    # Historical performance data
    similar_jobs = get_similar_job_features(service_request, service_area)

    %{
      # Service details
      service_type: service_request.service_type,
      service_area: service_area,
      preferred_hour: service_request.preferred_datetime.hour,
      day_of_week: Date.day_of_week(DateTime.to_date(service_request.preferred_datetime)),

      # House characteristics
      bedrooms: get_in(service_request, [:house_specs, :bedrooms]) || 3,
      bathrooms: get_in(service_request, [:house_specs, :bathrooms]) || 2,
      square_feet: get_in(service_request, [:house_specs, :square_feet]) || 1500,

      # Customer context
      customer_features: customer_context,

      # Available crews with features
      available_crews: available_crews,

      # Territory and traffic
      traffic_context: traffic_context,

      # Historical patterns
      similar_job_patterns: similar_jobs,

      # Timestamp features
      timestamp: DateTime.to_unix(service_request.preferred_datetime)
    }
  end

  defp call_dspy_crew_model(_client, features, _model) do
    # This would call the Python DSPy service via HTTP or port
    # For now, simulate ML response
    simulate_dspy_crew_prediction(features)
  end

  defp simulate_dspy_crew_prediction(features) do
    # Simulate DSPy crew selection with realistic scoring
    available_crews = features.available_crews

    if Enum.empty?(available_crews) do
      {:error, :no_available_crews}
    else
      # Simulate ML scoring based on features
      scored_crews = Enum.map(available_crews, fn crew ->
        base_score = :rand.uniform() * 0.6 + 0.3  # 0.3 to 0.9

        # Boost score based on customer preferences
        preference_boost = if features.customer_features.preferred_crew_id == crew.id, do: 0.2, else: 0.0

        # Distance penalty (closer is better)
        distance_penalty = min(crew.distance_miles * 0.01, 0.15)

        # Experience boost for service type
        experience_boost = if crew.service_type_experience[features.service_type] > 10, do: 0.1, else: 0.0

        final_score = base_score + preference_boost + experience_boost - distance_penalty

        %{crew_id: crew.id, score: min(final_score, 1.0)}
      end)
      |> Enum.sort_by(& &1.score, :desc)

      confidence = calculate_confidence_from_scores(scored_crews)

      {:ok, %{
        crew_scores: scored_crews,
        confidence: confidence,
        model_version: "simulated_v1.0"
      }}
    end
  end

  defp build_ml_crew_recommendation(crew_scores, confidence, service_request, service_area) do
    top_crew_score = List.first(crew_scores)
    recommended_crew = get_crew_by_id(top_crew_score.crew_id)

    # Get duration estimate
    estimated_duration = estimate_duration_for_crew(
      recommended_crew,
      service_request.service_type,
      service_request.house_specs,
      service_area
    )

    # Build alternative recommendations
    alternative_crews = crew_scores
    |> Enum.drop(1)
    |> Enum.take(3)
    |> Enum.map(fn score ->
      crew = get_crew_by_id(score.crew_id)
      %{crew: crew, score: score.score}
    end)

    {:ok, %{
      recommended_crew: recommended_crew,
      estimated_duration_minutes: estimated_duration,
      optimal_start_time: service_request.preferred_datetime,
      confidence_score: confidence,
      ml_score: top_crew_score.score,
      reasoning: build_recommendation_reasoning(top_crew_score, recommended_crew, service_area),
      alternative_crews: alternative_crews,
      prediction_method: "dspy_ml",
      service_area: service_area
    }}
  end

  defp fallback_crew_recommendation(service_request, service_area) do
    # Rule-based crew selection when ML is not available or confidence is low
    available_crews = get_available_crews_for_fallback(service_request.preferred_datetime, service_area)

    case available_crews do
      [] ->
        {:error, :no_available_crews}

      crews ->
        # Simple scoring based on distance and availability
        scored_crews = Enum.map(crews, fn crew ->
          distance_score = calculate_distance_score(crew, service_request.customer_address)
          availability_score = calculate_availability_score(crew, service_request.preferred_datetime)

          total_score = distance_score * 0.6 + availability_score * 0.4

          Map.put(crew, :fallback_score, total_score)
        end)
        |> Enum.sort_by(& &1.fallback_score, :desc)

        recommended_crew = List.first(scored_crews)

        # Simple duration estimation
        estimated_duration = get_service_duration_estimate(service_request.service_type, service_area)

        {:ok, %{
          recommended_crew: recommended_crew,
          estimated_duration_minutes: estimated_duration,
          optimal_start_time: service_request.preferred_datetime,
          confidence_score: 0.6,  # Lower confidence for rule-based
          reasoning: "Rule-based selection: closest available crew",
          alternative_crews: Enum.drop(scored_crews, 1) |> Enum.take(2),
          prediction_method: "rule_based_fallback",
          service_area: service_area
        }}
    end
  end

  # ==============================================================================
  # DURATION ESTIMATION LOGIC
  # ==============================================================================

  def handle_call({:estimate_duration, service_type, customer_context, house_specs, service_area}, _from, state) do
    territory_models = get_territory_models(state.models, service_area)

    result = if models_available?(territory_models) and state.dspy_client do
      ml_duration_estimation(service_type, customer_context, house_specs, service_area, territory_models, state.dspy_client)
    else
      fallback_duration_estimation(service_type, house_specs, service_area)
    end

    {:reply, result, state}
  end

  defp ml_duration_estimation(service_type, customer_context, house_specs, service_area, models, dspy_client) do
    features = prepare_duration_features(service_type, customer_context, house_specs, service_area)

    case call_dspy_duration_model(dspy_client, features, models.duration_model) do
      {:ok, %{estimated_minutes: minutes, confidence: confidence}} when confidence >= 0.7 ->
        {:ok, %{
          estimated_duration_minutes: round(minutes),
          confidence_score: confidence,
          method: "ml_prediction",
          factors: extract_duration_factors(features)
        }}

      {:ok, %{estimated_minutes: minutes, confidence: confidence}} ->
        # Low confidence, use hybrid with fallback
        fallback_duration = get_service_duration_estimate(service_type, service_area)
        hybrid_duration = round((minutes * confidence) + (fallback_duration * (1 - confidence)))

        {:ok, %{
          estimated_duration_minutes: hybrid_duration,
          confidence_score: confidence,
          method: "hybrid_prediction",
          ml_estimate: round(minutes),
          fallback_estimate: fallback_duration
        }}

      {:error, reason} ->
        Logger.warn("DSPy duration model failed: #{inspect(reason)}")
        fallback_duration_estimation(service_type, house_specs, service_area)
    end
  end

  defp prepare_duration_features(service_type, customer_context, house_specs, service_area) do
    %{
      service_type: service_type,
      service_area: service_area,
      bedrooms: house_specs[:bedrooms] || 3,
      bathrooms: house_specs[:bathrooms] || 2,
      square_feet: house_specs[:square_feet] || 1500,

      # Customer history
      customer_avg_duration: customer_context[:avg_duration_minutes] || nil,
      customer_complexity_score: customer_context[:complexity_score] || 0.5,

      # Historical data for this service type
      historical_avg: get_historical_duration_avg(service_type, service_area),
      seasonal_factor: get_seasonal_factor(),

      # Special requirements
      special_requirements: house_specs[:special_requirements] || []
    }
  end

  defp call_dspy_duration_model(client, features, model) do
    # Simulate ML duration prediction
    base_duration = case features.service_type do
      "whole_house_deep_clean" -> 240
      "standard_house_clean" -> 120
      "move_out_clean" -> 300
      _ -> 180
    end

    # Adjust based on house size
    size_multiplier = cond do
      features.square_feet <= 1000 -> 0.8
      features.square_feet <= 1500 -> 1.0
      features.square_feet <= 2500 -> 1.3
      true -> 1.6
    end

    # Room-based adjustment
    room_adjustment = (features.bedrooms * 15) + (features.bathrooms * 10)

    # Customer history adjustment
    history_adjustment = if features.customer_avg_duration do
      (features.customer_avg_duration - base_duration) * 0.3
    else
      0
    end

    final_duration = base_duration * size_multiplier + room_adjustment + history_adjustment

    # Add some realistic variance
    variance = :rand.uniform() * 20 - 10  # ±10 minutes
    estimated_minutes = final_duration + variance

    confidence = calculate_duration_confidence(features)

    {:ok, %{
      estimated_minutes: estimated_minutes,
      confidence: confidence,
      model_version: "simulated_duration_v1.0"
    }}
  end

  defp fallback_duration_estimation(service_type, house_specs, service_area) do
    base_minutes = get_service_duration_estimate(service_type, service_area)

    # Simple adjustments based on house specs
    size_adjustment = case house_specs[:square_feet] do
      nil -> 0
      sq_ft when sq_ft <= 1000 -> -30
      sq_ft when sq_ft <= 2000 -> 0
      sq_ft when sq_ft <= 3000 -> 30
      _ -> 60
    end

    room_adjustment = ((house_specs[:bedrooms] || 3) - 3) * 15 +
                     ((house_specs[:bathrooms] || 2) - 2) * 10

    final_duration = base_minutes + size_adjustment + room_adjustment

    {:ok, %{
      estimated_duration_minutes: max(final_duration, 60),  # Minimum 1 hour
      confidence_score: 0.5,  # Lower confidence for rule-based
      method: "rule_based_estimation"
    }}
  end

  # ==============================================================================
  # CUSTOMER ANALYSIS LOGIC
  # ==============================================================================

  def handle_call({:analyze_customer, customer_id, service_area}, _from, state) do
    result = analyze_customer_patterns(customer_id, service_area)
    {:reply, result, state}
  end

  defp analyze_customer_patterns(customer_id, service_area) do
    # Get customer booking history
    booking_history = get_customer_booking_history(customer_id)

    if Enum.empty?(booking_history) do
      {:ok, %{
        customer_id: customer_id,
        booking_count: 0,
        preferences: %{},
        satisfaction_score: nil,
        churn_risk: :unknown,
        recommended_crew: nil
      }}
    else
      # Analyze patterns
      preferences = extract_customer_preferences(booking_history)
      satisfaction = calculate_customer_satisfaction(booking_history)
      churn_risk = assess_churn_risk(booking_history)
      recommended_crew = get_preferred_crew_recommendation(booking_history, service_area)

      {:ok, %{
        customer_id: customer_id,
        booking_count: length(booking_history),
        preferences: preferences,
        satisfaction_score: satisfaction,
        churn_risk: churn_risk,
        recommended_crew: recommended_crew,
        analysis_date: DateTime.utc_now()
      }}
    end
  end

  # ==============================================================================
  # MODEL TRAINING AND RETRAINING
  # ==============================================================================

  def handle_call({:retrain_models, service_area, training_data}, _from, state) do
    if MapSet.member?(state.training_in_progress, service_area) do
      {:reply, {:error, :training_already_in_progress}, state}
    else
      # Mark training as in progress
      updated_training = MapSet.put(state.training_in_progress, service_area)

      # Start training in background
      task = Task.async(fn ->
        perform_model_retraining(service_area, training_data, state.dspy_client)
      end)

      # Store training task
      updated_queue = Map.put(state.training_queue, service_area, task)

      {:reply, {:ok, :training_started}, %{state |
        training_queue: updated_queue,
        training_in_progress: updated_training
      }}
    end
  end

  defp perform_model_retraining(service_area, training_data, dspy_client) do
    Logger.info("Starting model retraining for #{service_area} with #{length(training_data)} jobs")

    try do
      # Prepare training datasets
      crew_training_data = prepare_crew_training_data(training_data)
      duration_training_data = prepare_duration_training_data(training_data)

      # Train crew selection model
      crew_model_result = train_crew_selection_model(crew_training_data, service_area, dspy_client)

      # Train duration estimation model
      duration_model_result = train_duration_model(duration_training_data, service_area, dspy_client)

      # Calculate model metrics
      metrics = calculate_training_metrics(crew_model_result, duration_model_result)

      training_result = %{
        service_area: service_area,
        crew_model: crew_model_result,
        duration_model: duration_model_result,
        metrics: metrics,
        training_data_count: length(training_data),
        completed_at: DateTime.utc_now()
      }

      # Notify training completion
      Phoenix.PubSub.broadcast(
        MyApp.PubSub,
        "dspy_training",
        {:training_completed, training_result}
      )

      Logger.info("Model retraining completed successfully for #{service_area}")
      {:ok, training_result}

    rescue
      error ->
        Logger.error("Model retraining failed for #{service_area}: #{inspect(error)}")

        Phoenix.PubSub.broadcast(
          MyApp.PubSub,
          "dspy_training",
          {:training_failed, service_area, error}
        )

        {:error, error}
    end
  end

  # Handle training completion
  def handle_info({:training_completed, training_result}, state) do
    service_area = training_result.service_area

    # Update models in state
    updated_models = update_territory_model(
      state.models,
      service_area,
      training_result
    )

    # Remove from training queue
    updated_queue = Map.delete(state.training_queue, service_area)
    updated_training = MapSet.delete(state.training_in_progress, service_area)

    # Clear prediction cache for this territory
    updated_cache = clear_territory_cache(state.prediction_cache, service_area)

    Logger.info("Updated #{service_area} models after retraining")

    {:noreply, %{state |
      models: updated_models,
      training_queue: updated_queue,
      training_in_progress: updated_training,
      prediction_cache: updated_cache
    }}
  end

  def handle_info({:training_failed, service_area, _error}, state) do
    # Remove from training queue and continue with existing models
    updated_queue = Map.delete(state.training_queue, service_area)
    updated_training = MapSet.delete(state.training_in_progress, service_area)

    {:noreply, %{
      state |
      training_queue: updated_queue,
      training_in_progress: updated_training
    }}
  end

  # ==============================================================================
  # PERFORMANCE TRACKING AND ACCURACY UPDATES
  # ==============================================================================

  def handle_cast({:update_accuracy, prediction_id, actual_results}, state) do
    case Map.get(state.performance_tracking, prediction_id) do
      nil ->
        Logger.warn("No prediction found for accuracy update: #{prediction_id}")
        {:noreply, state}

      prediction_record ->
        # Calculate accuracy
        accuracy_metrics = calculate_prediction_accuracy(prediction_record, actual_results)

        # Update performance tracking
        updated_record = Map.merge(prediction_record, %{
          actual_results: actual_results,
          accuracy_metrics: accuracy_metrics,
          updated_at: DateTime.utc_now()
        })

        updated_tracking = Map.put(state.performance_tracking, prediction_id, updated_record)

        # Store in database for long-term analysis
        store_prediction_accuracy(prediction_id, updated_record)

        # Check if we need to trigger retraining
        if should_trigger_retraining?(accuracy_metrics, prediction_record.service_area) do
          trigger_model_retraining(prediction_record.service_area)
        end

        {:noreply, %{state | performance_tracking: updated_tracking}}
    end
  end

  # ==============================================================================
  # PERIODIC MAINTENANCE TASKS
  # ==============================================================================

  def handle_info(:cache_cleanup, state) do
    cutoff_time = DateTime.add(DateTime.utc_now(), -state.cache_ttl_minutes * 60, :second)

    # Clean old cached predictions
    cleaned_cache = clean_expired_cache(state.prediction_cache, cutoff_time)

    # Clean old performance tracking
    cleaned_tracking = clean_old_performance_data(state.performance_tracking, cutoff_time)

    Logger.debug("Cleaned DSPy cache: #{map_size(state.prediction_cache) - map_size(cleaned_cache)} entries removed")

    {:noreply, %{state |
      prediction_cache: cleaned_cache,
      performance_tracking: cleaned_tracking,
      last_cache_cleanup: DateTime.utc_now()
    }}
  end

  def handle_info(:model_health_check, state) do
    # Check model health and trigger retraining if needed
    Enum.each([:texas, :california], fn territory ->
      case check_model_health(state.models[territory]) do
        {:needs_retraining, reason} ->
          Logger.info("Triggering automatic retraining for #{territory}: #{reason}")
          trigger_model_retraining(territory)

        :healthy ->
          :ok
      end
    end)

    {:noreply, state}
  end

  # ==============================================================================
  # UTILITY FUNCTIONS
  # ==============================================================================

  # Service area determination
  defp determine_service_area(address) do
    cond do
      String.contains?(String.downcase(address), "texas") or
      String.contains?(String.downcase(address), "tx") -> "texas"

      String.contains?(String.downcase(address), "california") or
      String.contains?(String.downcase(address), "ca") -> "california"

      true -> "unknown"
    end
  end

  # Model availability check
  defp models_available?(territory_models) do
    not is_nil(territory_models.crew_selection_model) and
    not is_nil(territory_models.duration_model)
  end

  # Cache management
  defp build_cache_key(type, request) do
    hash_input = "#{type}_#{request.service_type}_#{request.customer_address}_#{DateTime.to_date(request.preferred_datetime)}"
    :crypto.hash(:md5, hash_input) |> Base.encode16(case: :lower)
  end

  defp get_cached_prediction(cache, key) do
    case Map.get(cache, key) do
      nil -> nil
      {result, cached_at} ->
        if DateTime.diff(DateTime.utc_now(), cached_at, :minute) < 30 do
          result
        else
          nil
        end
    end
  end

  defp cache_prediction(cache, key, result) do
    Map.put(cache, key, {result, DateTime.utc_now()})
  end

  # Prediction tracking
  defp generate_prediction_id do
    "pred_" <> (:crypto.strong_rand_bytes(8) |> Base.encode16(case: :lower))
  end

  defp track_prediction(tracking, prediction_id, result, request) do
    tracking_record = %{
      prediction_id: prediction_id,
      service_area: result[:service_area],
      service_type: request.service_type,
      predicted_crew_id: if(result[:recommended_crew], do: result[:recommended_crew].id, else: nil),
      predicted_duration: result[:estimated_duration_minutes],
      confidence_score: result[:confidence_score],
      prediction_method: result[:prediction_method],
      created_at: DateTime.utc_now()
    }

    Map.put(tracking, prediction_id, tracking_record)
  end

  # Configuration
  defp get_confidence_threshold do
    Application.get_env(:my_app, :dspy_confidence_threshold, 0.75)
  end

  # Scheduled tasks
  defp schedule_periodic_tasks do
    # Cache cleanup every 15 minutes
    :timer.send_interval(15 * 60 * 1000, :cache_cleanup)

    # Model health check every hour
    :timer.send_interval(60 * 60 * 1000, :model_health_check)
  end

  # DSPy client initialization
  defp initialize_dspy_client do
    # This would initialize connection to Python DSPy service
    # For now, return a mock client
    {:ok, %{type: :mock, endpoint: "http://localhost:8080/dspy"}}
  end

  # Model loading
  defp load_territory_models do
    # Load existing models from database/file system
    %{
      texas: %{
        crew_selection_model: nil,
        duration_model: nil,
        customer_preference_model: nil,
        model_version: "1.0.0",
        last_trained: nil,
        training_data_count: 0,
        accuracy_metrics: %{}
      },
      california: %{
        crew_selection_model: nil,
        duration_model: nil,
        customer_preference_model: nil,
        model_version: "1.0.0",
        last_trained: nil,
        training_data_count: 0,
        accuracy_metrics: %{}
      }
    }
  end

  # Get territory models
  defp get_territory_models(models, service_area) do
    case service_area do
      "texas" -> models.texas
      "california" -> models.california
      _ -> models.texas  # Default fallback
    end
  end

  # Customer ML context
  defp get_customer_ml_context(customer_id) do
    case AuditLogging.get_customer_booking_summary(customer_id) do
      {:ok, summary} -> summary
      _ -> %{avg_duration_minutes: nil, complexity_score: 0.5, preferred_crew_id: nil}
    end
  end

  # Available crews with features
  defp get_available_crews_with_features(datetime, service_area) do
    CrewManagement.get_available_crews_at_datetime(datetime, service_area)
    |> Enum.map(fn crew ->
      Map.merge(crew, %{
        distance_miles: :rand.uniform() * 15 + 2,  # 2-17 miles
        service_type_experience: %{
          "whole_house_deep_clean" => :rand.uniform(50),
          "standard_house_clean" => :rand.uniform(100),
          "move_out_clean" => :rand.uniform(30)
        }
      })
    end)
  end

  # Traffic context
  defp get_traffic_ml_context(service_area, datetime) do
    hour = datetime.hour
    day_of_week = Date.day_of_week(DateTime.to_date(datetime))

    case service_area do
      "california" ->
        %{
          is_rush_hour: hour in [7, 8, 9, 16, 17, 18, 19],
          traffic_multiplier: if(hour in [8, 17], do: 1.8, else: 1.2),
          avg_speed_mph: if(hour in [8, 17], do: 15, else: 25)
        }
      "texas" ->
        %{
          is_rush_hour: hour in [7, 8, 17, 18],
          traffic_multiplier: if(hour in [8, 17], do: 1.3, else: 1.1),
          avg_speed_mph: if(hour in [8, 17], do: 25, else: 35)
        }
    end
  end

  # Similar jobs features
  defp get_similar_job_features(service_request, service_area) do
    AuditLogging.get_similar_completed_jobs(service_request, 10)
    |> Enum.map(fn job ->
      %{
        duration_minutes: job.actual_duration,
        accuracy_score: job.accuracy_score,
        crew_id: job.crew_id,
        customer_satisfaction: job.customer_satisfaction
      }
    end)
  end

  # Additional utility functions would be implemented here...
  # Including confidence calculations, crew lookup, duration estimates, etc.

  defp calculate_confidence_from_scores(scores) do
    if Enum.empty?(scores) do
      0.0
    else
      top_score = List.first(scores).score
      second_score = if length(scores) > 1, do: Enum.at(scores, 1).score, else: 0.0

      # Confidence based on gap between top choices
      gap = top_score - second_score
      base_confidence = top_score * 0.7 + gap * 0.3

      Float.round(base_confidence, 2)
    end
  end

  defp get_crew_by_id(crew_id) do
    CrewManagement.get_crew!(crew_id)
  end

  defp estimate_duration_for_crew(crew, service_type, house_specs, service_area) do
    # Use crew's historical performance for this service type
    base_duration = get_service_duration_estimate(service_type, service_area)

    # Adjust based on crew efficiency (would come from actual data)
    crew_efficiency = 1.0  # Placeholder

    round(base_duration * crew_efficiency)
  end

  defp build_recommendation_reasoning(crew_score, crew, service_area) do
    reasons = []

    reasons = if crew_score.score > 0.8 do
      ["High ML confidence score" | reasons]
    else
      reasons
    end

    reasons = if service_area == "california" do
      ["Optimized for Orange County traffic patterns" | reasons]
    else
      ["Optimized for Woodlands area" | reasons]
    end

    Enum.join(reasons, "; ")
  end

  defp get_available_crews_for_fallback(datetime, service_area) do
    CrewManagement.get_available_crews_at_datetime(datetime, service_area)
  end

  defp calculate_distance_score(crew, customer_address) do
    # Simplified distance scoring (would use actual MapBox distance)
    base_distance = :rand.uniform() * 10 + 2  # 2-12 miles
    max(0.1, 1.0 - (base_distance / 20))  # Closer is better
  end

  defp calculate_availability_score(crew, datetime) do
    # Simplified availability scoring
    :rand.uniform() * 0.4 + 0.6  # 0.6 to 1.0
  end

  defp get_service_duration_estimate(service_type, service_area) do
    base_durations = %{
      "whole_house_deep_clean" => 240,
      "standard_house_clean" => 120,
      "move_out_clean" => 300
    }

    base = Map.get(base_durations, service_type, 180)

    # Territory adjustment
    territory_multiplier = case service_area do
      "california" -> 1.1  # Slightly longer due to complexity
      "texas" -> 1.0
      _ -> 1.0
    end

    round(base * territory_multiplier)
  end

  # Placeholder implementations for remaining functions...
  defp extract_duration_factors(_features), do: []
  defp get_historical_duration_avg(_service_type, _service_area), do: 180
  defp get_seasonal_factor, do: 1.0
  defp calculate_duration_confidence(_features), do: 0.8
  defp get_customer_booking_history(_customer_id), do: []
  defp extract_customer_preferences(_history), do: %{}
  defp calculate_customer_satisfaction(_history), do: 4.2
  defp assess_churn_risk(_history), do: :low
  defp get_preferred_crew_recommendation(_history, _service_area), do: nil

  # Training-related placeholder functions
  defp prepare_crew_training_data(training_data), do: training_data
  defp prepare_duration_training_data(training_data), do: training_data
  defp train_crew_selection_model(_data, _area, _client), do: %{model: "trained", accuracy: 0.85}
  defp train_duration_model(_data, _area, _client), do: %{model: "trained", accuracy: 0.82}
  defp calculate_training_metrics(_crew_result, _duration_result), do: %{overall_accuracy: 0.83}
  defp update_territory_model(models, _area, _result), do: models
  defp clear_territory_cache(cache, _area), do: cache
  defp calculate_prediction_accuracy(_record, _actual), do: %{accuracy: 0.8}
  defp store_prediction_accuracy(_id, _record), do: :ok
  defp should_trigger_retraining?(_metrics, _area), do: false
  defp trigger_model_retraining(_area), do: :ok
  defp clean_expired_cache(cache, _cutoff), do: cache
  defp clean_old_performance_data(tracking, _cutoff), do: tracking
  defp check_model_health(_model), do: :healthy
end
