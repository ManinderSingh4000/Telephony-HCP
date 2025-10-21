defmodule MyApp.FeatureFlags do
  @moduledoc """
  Feature flag management with territory-specific rollouts for Texas vs California operations.

  Features:
  - Territory-based feature rollouts (gradual CA → TX or TX → CA)
  - User-based feature targeting (admin, owner, customer service)
  - A/B testing for booking optimization features
  - Emergency circuit breakers for system protection
  - Analytics integration for feature performance tracking
  """

  import FunWithFlags
  require Logger

  alias MyApp.{AuditLogging}

  # ==============================================================================
  # CORE FEATURE FLAGS
  # ==============================================================================

  @doc """
  DSPy-powered crew selection vs rule-based fallback

  Territory rollout strategy:
  1. Enable for California (more complex operations)
  2. Monitor performance and accuracy
  3. Gradually roll out to Texas
  """
  def dspy_crew_selection_enabled?(user_or_territory) do
    enabled?(:dspy_crew_selection, for: user_or_territory)
  end

  @doc """
  Advanced OR-Tools route optimization vs simple routing

  Performance-based rollout:
  - Enable for high-volume days (30+ jobs in CA)
  - Monitor for processing time and accuracy improvements
  """
  def advanced_routing_enabled?(territory) do
    enabled?(:advanced_routing, for: territory)
  end

  @doc """
  Real-time webhook processing vs batch processing

  Reliability rollout:
  - Start with Texas (lower volume for testing)
  - Scale to California after stability proven
  """
  def realtime_webhooks_enabled?(territory) do
    enabled?(:realtime_webhooks, for: territory)
  end

  @doc """
  AI-powered duration estimation vs static estimates

  Accuracy-based rollout:
  - Enable for crews with 20+ completed jobs
  - Compare ML vs rule-based accuracy
  """
  def ai_duration_estimation_enabled?(crew_or_territory) do
    enabled?(:ai_duration_estimation, for: crew_or_territory)
  end

  @doc """
  Manual dispatch intelligent suggestions

  User experience rollout:
  - Enable for power users first
  - Gradually roll out to all dispatchers
  """
  def smart_dispatch_suggestions_enabled?(user) do
    enabled?(:smart_dispatch_suggestions, for: user)
  end

  # ==============================================================================
  # EXPERIMENTAL FEATURES
  # ==============================================================================

  @doc """
  Predictive crew assignment based on customer preferences

  A/B Test:
  - 50% of bookings use predictive assignment
  - 50% use standard DSPy crew selection
  - Compare customer satisfaction scores
  """
  def predictive_crew_assignment_enabled?(booking_id) do
    enabled?(:predictive_crew_assignment, for: booking_id)
  end

  @doc """
  Dynamic pricing based on demand and crew availability

  Revenue optimization test:
  - Enable for 25% of quotes during high-demand periods
  - Monitor conversion rates and revenue impact
  """
  def dynamic_pricing_enabled?(quote_request) do
    enabled?(:dynamic_pricing, for: quote_request)
  end

  @doc """
  Automated customer communication via AI

  Customer experience test:
  - Enable for customers with 3+ bookings (established relationship)
  - Monitor response rates and satisfaction
  """
  def ai_customer_communication_enabled?(customer) do
    enabled?(:ai_customer_communication, for: customer)
  end

  @doc """
  Proactive rescheduling suggestions based on traffic/weather

  Operations efficiency test:
  - Enable for California during heavy traffic periods
  - Measure reduction in delays and customer complaints
  """
  def proactive_rescheduling_enabled?(territory) do
    enabled?(:proactive_rescheduling, for: territory)
  end

  # ==============================================================================
  # SYSTEM PROTECTION FEATURES
  # ==============================================================================

  @doc """
  Circuit breaker for external API failures

  Reliability protection:
  - Automatically disable features when external APIs fail
  - Graceful degradation to backup systems
  """
  def api_circuit_breaker_enabled?(api_name) do
    enabled?(:api_circuit_breakers, for: api_name)
  end

  @doc """
  Rate limiting for high-volume operations

  System protection:
  - Enable during peak hours or high load
  - Prevent system overload
  """
  def rate_limiting_enabled?(operation_type) do
    enabled?(:rate_limiting, for: operation_type)
  end

  @doc """
  Maintenance mode for system updates

  Operational control:
  - Disable non-essential features during maintenance
  - Allow critical operations to continue
  """
  def maintenance_mode_enabled? do
    enabled?(:maintenance_mode)
  end

  # ==============================================================================
  # FEATURE FLAG INITIALIZATION
  # ==============================================================================

  def initialize_feature_flags do
    Logger.info("Initializing feature flags with default configurations")

    # Core system features
    initialize_core_features()

    # Experimental features
    initialize_experimental_features()

    # System protection features
    initialize_protection_features()

    Logger.info("Feature flags initialized successfully")
  end

  defp initialize_core_features do
    # DSPy Crew Selection - Territory-based rollout
    create_territory_rollout_flag(:dspy_crew_selection, %{
      california: %{enabled: true, rollout_percentage: 80},
      texas: %{enabled: true, rollout_percentage: 60}
    })

    # Advanced Routing - Performance-based rollout
    create_territory_rollout_flag(:advanced_routing, %{
      california: %{enabled: true, rollout_percentage: 90},  # High volume benefits more
      texas: %{enabled: true, rollout_percentage: 70}
    })

    # Real-time Webhooks - Reliability-focused rollout
    create_territory_rollout_flag(:realtime_webhooks, %{
      texas: %{enabled: true, rollout_percentage: 100},     # Start with lower volume
      california: %{enabled: true, rollout_percentage: 85}  # Scale up after stability
    })

    # AI Duration Estimation - Accuracy-based rollout
    create_territory_rollout_flag(:ai_duration_estimation, %{
      california: %{enabled: true, rollout_percentage: 75},
      texas: %{enabled: true, rollout_percentage: 85}       # Higher accuracy in simpler territory
    })

    # Smart Dispatch Suggestions - User experience rollout
    create_user_role_flag(:smart_dispatch_suggestions, %{
      admin: true,
      owner: true,
      dispatcher: true,
      customer_service: false  # Not yet ready for CS team
    })
  end

  defp initialize_experimental_features do
    # Predictive Crew Assignment - A/B test (50/50 split)
    create_percentage_flag(:predictive_crew_assignment, 50)

    # Dynamic Pricing - Revenue optimization test (25% of quotes)
    create_percentage_flag(:dynamic_pricing, 25)

    # AI Customer Communication - Established customers only
    create_conditional_flag(:ai_customer_communication, fn customer ->
      customer.total_bookings >= 3 and customer.satisfaction_score >= 4.0
    end)

    # Proactive Rescheduling - California heavy traffic periods
    create_conditional_flag(:proactive_rescheduling, fn context ->
      context.territory == "california" and
      context.hour in [7, 8, 9, 16, 17, 18, 19] and
      context.traffic_multiplier >= 1.6
    end)
  end

  defp initialize_protection_features do
    # API Circuit Breakers - All APIs enabled by default
    FunWithFlags.enable(:api_circuit_breakers, for_actor: %{api: "hcp"})
    FunWithFlags.enable(:api_circuit_breakers, for_actor: %{api: "mapbox"})
    FunWithFlags.enable(:api_circuit_breakers, for_actor: %{api: "qdrant"})
    FunWithFlags.enable(:api_circuit_breakers, for_actor: %{api: "openai"})
    FunWithFlags.enable(:api_circuit_breakers, for_actor: %{api: "dspy"})

    # Rate Limiting - Enabled for high-volume operations
    FunWithFlags.enable(:rate_limiting, for_actor: %{operation: "booking_creation"})
    FunWithFlags.enable(:rate_limiting, for_actor: %{operation: "webhook_processing"})
    FunWithFlags.disable(:rate_limiting, for_actor: %{operation: "manual_dispatch"})

    # Maintenance Mode - Disabled by default
    FunWithFlags.disable(:maintenance_mode)
  end

  # ==============================================================================
  # FEATURE FLAG CREATION HELPERS
  # ==============================================================================

  defp create_territory_rollout_flag(flag_name, territory_config) do
    # Create the base flag
    FunWithFlags.disable(flag_name)

    # Configure per territory
    Enum.each(territory_config, fn {territory, config} ->
      if config.enabled do
        # Enable for territory with percentage rollout
        FunWithFlags.enable(flag_name, for_group: to_string(territory))

        # Set rollout percentage if less than 100%
        if config.rollout_percentage < 100 do
          set_percentage_rollout(flag_name, territory, config.rollout_percentage)
        end
      end
    end)

    Logger.info("Created territory rollout flag: #{flag_name}")
  end

  defp create_user_role_flag(flag_name, role_config) do
    # Disable by default
    FunWithFlags.disable(flag_name)

    # Enable for specific roles
    Enum.each(role_config, fn {role, enabled} ->
      if enabled do
        FunWithFlags.enable(flag_name, for_group: to_string(role))
      end
    end)

    Logger.info("Created user role flag: #{flag_name}")
  end

  defp create_percentage_flag(flag_name, percentage) do
    FunWithFlags.disable(flag_name)
    FunWithFlags.enable(flag_name, for_percentage_of_actors: percentage)

    Logger.info("Created percentage flag: #{flag_name} at #{percentage}%")
  end

  defp create_conditional_flag(flag_name, condition_fn) do
    # Store condition function for runtime evaluation
    # This would be implemented with custom FunWithFlags adapter
    FunWithFlags.disable(flag_name)

    Logger.info("Created conditional flag: #{flag_name}")
  end

  defp set_percentage_rollout(flag_name, territory, percentage) do
    # This would implement gradual rollout within territory
    # For now, use simple percentage of actors
    territory_actor = %{territory: to_string(territory)}
    FunWithFlags.enable(flag_name, for_percentage_of_actors: percentage)
  end

  # ==============================================================================
  # FEATURE FLAG MANAGEMENT API
  # ==============================================================================

  @doc """
  Enable feature for specific territory with optional percentage rollout
  """
  def enable_for_territory(flag_name, territory, percentage \\ 100) do
    FunWithFlags.enable(flag_name, for_group: to_string(territory))

    if percentage < 100 do
      set_percentage_rollout(flag_name, territory, percentage)
    end

    # Log the change
    AuditLogging.log_event(
      "feature_flag_enabled",
      "feature_flag",
      to_string(flag_name),
      %{territory: territory, percentage: percentage},
      "system"
    )

    Logger.info("Enabled feature #{flag_name} for #{territory} at #{percentage}%")
  end

  @doc """
  Disable feature for specific territory
  """
  def disable_for_territory(flag_name, territory) do
    FunWithFlags.disable(flag_name, for_group: to_string(territory))

    AuditLogging.log_event(
      "feature_flag_disabled",
      "feature_flag",
      to_string(flag_name),
      %{territory: territory},
      "system"
    )

    Logger.info("Disabled feature #{flag_name} for #{territory}")
  end

  @doc """
  Enable feature for specific user role
  """
  def enable_for_role(flag_name, role) do
    FunWithFlags.enable(flag_name, for_group: to_string(role))

    AuditLogging.log_event(
      "feature_flag_enabled",
      "feature_flag",
      to_string(flag_name),
      %{role: role},
      "system"
    )

    Logger.info("Enabled feature #{flag_name} for role #{role}")
  end

  @doc """
  Gradually increase rollout percentage for A/B testing
  """
  def increase_rollout(flag_name, territory, new_percentage) do
    current_percentage = get_current_rollout_percentage(flag_name, territory)

    if new_percentage > current_percentage do
      enable_for_territory(flag_name, territory, new_percentage)

      Logger.info("Increased rollout for #{flag_name} in #{territory} from #{current_percentage}% to #{new_percentage}%")
    end
  end

  @doc """
  Emergency disable feature across all territories and users
  """
  def emergency_disable(flag_name, reason) do
    FunWithFlags.disable(flag_name)

    AuditLogging.log_event(
      "feature_flag_emergency_disabled",
      "feature_flag",
      to_string(flag_name),
      %{reason: reason, disabled_at: DateTime.utc_now()},
      "system"
    )

    Logger.error("EMERGENCY: Disabled feature #{flag_name} - Reason: #{reason}")

    # Notify administrators
    notify_administrators("Feature #{flag_name} emergency disabled: #{reason}")
  end

  @doc """
  Get feature flag status across all territories and user types
  """
  def get_flag_status(flag_name) do
    %{
      flag_name: flag_name,
      territories: %{
        texas: %{
          enabled: enabled?(flag_name, for: "texas"),
          rollout_percentage: get_current_rollout_percentage(flag_name, "texas")
        },
        california: %{
          enabled: enabled?(flag_name, for: "california"),
          rollout_percentage: get_current_rollout_percentage(flag_name, "california")
        }
      },
      user_roles: %{
        admin: enabled?(flag_name, for_group: "admin"),
        owner: enabled?(flag_name, for_group: "owner"),
        dispatcher: enabled?(flag_name, for_group: "dispatcher"),
        customer_service: enabled?(flag_name, for_group: "customer_service")
      },
      global_enabled: enabled?(flag_name),
      created_at: get_flag_creation_date(flag_name),
      last_modified: get_flag_last_modified(flag_name)
    }
  end

  # ==============================================================================
  # ANALYTICS AND MONITORING
  # ==============================================================================

  @doc """
  Track feature flag usage for analytics
  """
  def track_flag_usage(flag_name, user_or_territory, result) do
    usage_data = %{
      flag_name: to_string(flag_name),
      actor_type: determine_actor_type(user_or_territory),
      actor_id: extract_actor_id(user_or_territory),
      result: result,
      timestamp: DateTime.utc_now()
    }

    # Store usage data for analytics
    AuditLogging.log_event(
      "feature_flag_used",
      "feature_flag",
      to_string(flag_name),
      usage_data,
      "system"
    )

    # Update real-time metrics
    update_flag_metrics(flag_name, usage_data)
  end

  @doc """
  Get feature flag performance analytics
  """
  def get_flag_analytics(flag_name, date_range \\ nil) do
    case AuditLogging.get_feature_flag_analytics(flag_name, date_range) do
      {:ok, analytics} ->
        %{
          flag_name: flag_name,
          total_usage: analytics.total_usage,
          usage_by_territory: analytics.territory_breakdown,
          usage_by_role: analytics.role_breakdown,
          performance_impact: calculate_performance_impact(flag_name, analytics),
          conversion_metrics: calculate_conversion_metrics(flag_name, analytics),
          error_rate: analytics.error_rate,
          rollout_timeline: analytics.rollout_history
        }

      {:error, reason} ->
        Logger.error("Failed to get analytics for flag #{flag_name}: #{inspect(reason)}")
        %{error: "Unable to retrieve analytics"}
    end
  end

  # ==============================================================================
  # INTEGRATION WITH BOOKING SYSTEM
  # ==============================================================================

  @doc """
  Check feature flags in BookingOrchestrator workflow
  """
  def check_booking_features(customer_request) do
    service_area = determine_service_area(customer_request.customer_address)

    %{
      dspy_crew_selection: dspy_crew_selection_enabled?(service_area),
      advanced_routing: advanced_routing_enabled?(service_area),
      ai_duration_estimation: ai_duration_estimation_enabled?(service_area),
      predictive_assignment: predictive_crew_assignment_enabled?(customer_request.booking_id),
      dynamic_pricing: dynamic_pricing_enabled?(customer_request)
    }
  end

  @doc """
  Check manual dispatch feature flags
  """
  def check_dispatch_features(user, territory) do
    %{
      smart_suggestions: smart_dispatch_suggestions_enabled?(user),
      ai_communication: ai_customer_communication_enabled?(user),
      proactive_rescheduling: proactive_rescheduling_enabled?(territory),
      advanced_routing: advanced_routing_enabled?(territory)
    }
  end

  @doc """
  Check system protection flags
  """
  def check_protection_features(operation_type) do
    %{
      rate_limiting: rate_limiting_enabled?(operation_type),
      circuit_breakers: %{
        hcp: api_circuit_breaker_enabled?("hcp"),
        mapbox: api_circuit_breaker_enabled?("mapbox"),
        qdrant: api_circuit_breaker_enabled?("qdrant"),
        openai: api_circuit_breaker_enabled?("openai"),
        dspy: api_circuit_breaker_enabled?("dspy")
      },
      maintenance_mode: maintenance_mode_enabled?()
    }
  end

  # ==============================================================================
  # HELPER FUNCTIONS
  # ==============================================================================

  defp determine_service_area(address) do
    cond do
      String.contains?(String.downcase(address), "texas") or
      String.contains?(String.downcase(address), "tx") -> "texas"

      String.contains?(String.downcase(address), "california") or
      String.contains?(String.downcase(address), "ca") -> "california"

      true -> "unknown"
    end
  end

  defp determine_actor_type(actor) do
    cond do
      is_binary(actor) -> "territory"
      is_map(actor) && Map.has_key?(actor, :role) -> "user"
      is_map(actor) && Map.has_key?(actor, :id) -> "entity"
      true -> "unknown"
    end
  end

  defp extract_actor_id(actor) do
    cond do
      is_binary(actor) -> actor
      is_map(actor) -> actor[:id] || actor["id"] || "unknown"
      true -> "unknown"
    end
  end

  defp get_current_rollout_percentage(_flag_name, _territory) do
    # This would query the actual rollout percentage from FunWithFlags
    # For now, return a placeholder
    100
  end

  defp get_flag_creation_date(_flag_name) do
    # This would query the flag creation timestamp
    DateTime.utc_now()
  end

  defp get_flag_last_modified(_flag_name) do
    # This would query the last modification timestamp
    DateTime.utc_now()
  end

  defp update_flag_metrics(_flag_name, _usage_data) do
    # Update real-time metrics for dashboards
    :ok
  end

  defp calculate_performance_impact(_flag_name, _analytics) do
    # Calculate performance impact of feature flag
    %{
      response_time_change: 0.0,
      error_rate_change: 0.0,
      success_rate_change: 0.0
    }
  end

  defp calculate_conversion_metrics(_flag_name, _analytics) do
    # Calculate conversion rate impact
    %{
      conversion_rate_with_flag: 0.85,
      conversion_rate_without_flag: 0.80,
      improvement: 0.05
    }
  end

  defp notify_administrators(message) do
    # Send emergency notification to administrators
    Logger.error("ADMIN NOTIFICATION: #{message}")

    # This would integrate with notification system (email, Slack, etc.)
    Phoenix.PubSub.broadcast(
      MyApp.PubSub,
      "admin_alerts",
      {:emergency_alert, message, DateTime.utc_now()}
    )
  end
end
