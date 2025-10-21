defmodule MyApp.FeatureFlagsTest do
  use ExUnit.Case, async: false
  use FunWithFlags.TestUtils

  alias MyApp.FeatureFlags

  setup do
    # Clear all feature flags before each test
    clear_all_flags()
    :ok
  end

  describe "core feature flags" do
    test "dspy_crew_selection_enabled?/1" do
      # Test disabled by default
      refute FeatureFlags.dspy_crew_selection_enabled?("texas")
      refute FeatureFlags.dspy_crew_selection_enabled?("california")

      # Test enabling for territory
      FeatureFlags.enable_for_territory(:dspy_crew_selection, "texas")
      assert FeatureFlags.dspy_crew_selection_enabled?("texas")
      refute FeatureFlags.dspy_crew_selection_enabled?("california")

      # Test enabling for California
      FeatureFlags.enable_for_territory(:dspy_crew_selection, "california")
      assert FeatureFlags.dspy_crew_selection_enabled?("california")
    end

    test "advanced_routing_enabled?/1" do
      refute FeatureFlags.advanced_routing_enabled?("texas")

      FeatureFlags.enable_for_territory(:advanced_routing, "texas")
      assert FeatureFlags.advanced_routing_enabled?("texas")
    end

    test "realtime_webhooks_enabled?/1" do
      refute FeatureFlags.realtime_webhooks_enabled?("texas")

      FeatureFlags.enable_for_territory(:realtime_webhooks, "texas")
      assert FeatureFlags.realtime_webhooks_enabled?("texas")
    end

    test "ai_duration_estimation_enabled?/1" do
      refute FeatureFlags.ai_duration_estimation_enabled?("texas")

      FeatureFlags.enable_for_territory(:ai_duration_estimation, "texas")
      assert FeatureFlags.ai_duration_estimation_enabled?("texas")
    end

    test "smart_dispatch_suggestions_enabled?/1" do
      user = %{role: "dispatcher"}
      refute FeatureFlags.smart_dispatch_suggestions_enabled?(user)

      FeatureFlags.enable_for_role(:smart_dispatch_suggestions, "dispatcher")
      assert FeatureFlags.smart_dispatch_suggestions_enabled?(user)
    end
  end

  describe "experimental feature flags" do
    test "predictive_crew_assignment_enabled?/1" do
      # Test percentage-based flag (50% by default)
      booking_id = "test_booking_123"

      # Since it's 50%, we need to test both possibilities
      # For testing, we'll enable it explicitly
      FunWithFlags.enable(:predictive_crew_assignment)
      assert FeatureFlags.predictive_crew_assignment_enabled?(booking_id)
    end

    test "dynamic_pricing_enabled?/1" do
      quote_request = %{service_type: "deep_clean"}
      FunWithFlags.enable(:dynamic_pricing)
      assert FeatureFlags.dynamic_pricing_enabled?(quote_request)
    end

    test "ai_customer_communication_enabled?/1" do
      customer = %{total_bookings: 5, satisfaction_score: 4.5}
      FunWithFlags.enable(:ai_customer_communication)
      assert FeatureFlags.ai_customer_communication_enabled?(customer)
    end

    test "proactive_rescheduling_enabled?/1" do
      territory = "california"
      FunWithFlags.enable(:proactive_rescheduling)
      assert FeatureFlags.proactive_rescheduling_enabled?(territory)
    end
  end

  describe "system protection flags" do
    test "api_circuit_breaker_enabled?/1" do
      refute FeatureFlags.api_circuit_breaker_enabled?("hcp")

      FunWithFlags.enable(:api_circuit_breakers, for_actor: %{api: "hcp"})
      assert FeatureFlags.api_circuit_breaker_enabled?("hcp")
    end

    test "rate_limiting_enabled?/1" do
      refute FeatureFlags.rate_limiting_enabled?("booking_creation")

      FunWithFlags.enable(:rate_limiting, for_actor: %{operation: "booking_creation"})
      assert FeatureFlags.rate_limiting_enabled?("booking_creation")
    end

    test "maintenance_mode_enabled?/0" do
      refute FeatureFlags.maintenance_mode_enabled?()

      FunWithFlags.enable(:maintenance_mode)
      assert FeatureFlags.maintenance_mode_enabled?()
    end
  end

  describe "feature flag management" do
    test "enable_for_territory/3" do
      FeatureFlags.enable_for_territory(:test_flag, "texas", 75)
      assert FeatureFlags.enabled?(:test_flag, for: "texas")
    end

    test "disable_for_territory/2" do
      FeatureFlags.enable_for_territory(:test_flag, "texas")
      assert FeatureFlags.enabled?(:test_flag, for: "texas")

      FeatureFlags.disable_for_territory(:test_flag, "texas")
      refute FeatureFlags.enabled?(:test_flag, for: "texas")
    end

    test "enable_for_role/2" do
      FeatureFlags.enable_for_role(:test_flag, "admin")
      assert FeatureFlags.enabled?(:test_flag, for_group: "admin")
    end

    test "emergency_disable/2" do
      FunWithFlags.enable(:test_flag)
      assert FeatureFlags.enabled?(:test_flag)

      FeatureFlags.emergency_disable(:test_flag, "Critical bug discovered")
      refute FeatureFlags.enabled?(:test_flag)
    end

    test "get_flag_status/1" do
      FeatureFlags.enable_for_territory(:test_flag, "texas", 60)
      FeatureFlags.enable_for_territory(:test_flag, "california", 80)

      status = FeatureFlags.get_flag_status(:test_flag)

      assert status.flag_name == :test_flag
      assert status.territories.texas.enabled == true
      assert status.territories.texas.rollout_percentage == 60
      assert status.territories.california.enabled == true
      assert status.territories.california.rollout_percentage == 80
    end
  end

  describe "integration with booking system" do
    test "check_booking_features/1" do
      customer_request = %{
        customer_address: "123 Main St, Austin, TX",
        booking_id: "test_booking_456"
      }

      # Enable some features
      FeatureFlags.enable_for_territory(:dspy_crew_selection, "texas")
      FunWithFlags.enable(:predictive_crew_assignment)

      features = FeatureFlags.check_booking_features(customer_request)

      assert is_map(features)
      assert Map.has_key?(features, :dspy_crew_selection)
      assert Map.has_key?(features, :advanced_routing)
      assert Map.has_key?(features, :ai_duration_estimation)
      assert Map.has_key?(features, :predictive_assignment)
      assert Map.has_key?(features, :dynamic_pricing)
    end

    test "check_dispatch_features/2" do
      user = %{role: "dispatcher"}
      territory = "texas"

      FeatureFlags.enable_for_role(:smart_dispatch_suggestions, "dispatcher")
      FeatureFlags.enable_for_territory(:advanced_routing, "texas")

      features = FeatureFlags.check_dispatch_features(user, territory)

      assert is_map(features)
      assert Map.has_key?(features, :smart_suggestions)
      assert Map.has_key?(features, :ai_communication)
      assert Map.has_key?(features, :proactive_rescheduling)
      assert Map.has_key?(features, :advanced_routing)
    end

    test "check_protection_features/1" do
      operation_type = "booking_creation"

      FunWithFlags.enable(:rate_limiting, for_actor: %{operation: "booking_creation"})
      FunWithFlags.enable(:api_circuit_breakers, for_actor: %{api: "hcp"})

      protection = FeatureFlags.check_protection_features(operation_type)

      assert is_map(protection)
      assert Map.has_key?(protection, :rate_limiting)
      assert Map.has_key?(protection, :circuit_breakers)
      assert Map.has_key?(protection, :maintenance_mode)

      assert protection.rate_limiting == true
      assert protection.circuit_breakers.hcp == true
    end
  end

  describe "feature flag initialization" do
    test "initialize_feature_flags/0" do
      # This should not raise any errors
      assert :ok == FeatureFlags.initialize_feature_flags()

      # Verify some default flags are set
      assert FeatureFlags.dspy_crew_selection_enabled?("california") == true
      assert FeatureFlags.dspy_crew_selection_enabled?("texas") == true
    end
  end

  describe "analytics and monitoring" do
    test "track_flag_usage/3" do
      # This should not raise any errors
      assert :ok == FeatureFlags.track_flag_usage(:test_flag, "texas", true)
      assert :ok == FeatureFlags.track_flag_usage(:test_flag, "california", false)
    end

    test "get_flag_analytics/2" do
      # Test with no analytics data
      analytics = FeatureFlags.get_flag_analytics(:test_flag)

      assert is_map(analytics)
      assert Map.has_key?(analytics, :flag_name)
      assert Map.has_key?(analytics, :total_usage)
      assert Map.has_key?(analytics, :usage_by_territory)
      assert Map.has_key?(analytics, :usage_by_role)
    end
  end

  describe "helper functions" do
    test "determine_service_area/1" do
      assert FeatureFlags.determine_service_area("123 Main St, Austin, TX") == "texas"
      assert FeatureFlags.determine_service_area("456 Oak Ave, Los Angeles, CA") == "california"
      assert FeatureFlags.determine_service_area("789 Pine St, Seattle, WA") == "unknown"
    end

    test "determine_actor_type/1" do
      assert FeatureFlags.determine_actor_type("texas") == "territory"
      assert FeatureFlags.determine_actor_type(%{role: "admin"}) == "user"
      assert FeatureFlags.determine_actor_type(%{id: "user123"}) == "entity"
      assert FeatureFlags.determine_actor_type(123) == "unknown"
    end

    test "extract_actor_id/1" do
      assert FeatureFlags.extract_actor_id("texas") == "texas"
      assert FeatureFlags.extract_actor_id(%{id: "user123"}) == "user123"
      assert FeatureFlags.extract_actor_id(%{"id" => "user456"}) == "user456"
      assert FeatureFlags.extract_actor_id(nil) == "unknown"
    end
  end

  # Helper function to clear all flags for testing
  defp clear_all_flags do
    flags = [
      :dspy_crew_selection,
      :advanced_routing,
      :realtime_webhooks,
      :ai_duration_estimation,
      :smart_dispatch_suggestions,
      :predictive_crew_assignment,
      :dynamic_pricing,
      :ai_customer_communication,
      :proactive_rescheduling,
      :api_circuit_breakers,
      :rate_limiting,
      :maintenance_mode,
      :test_flag
    ]

    Enum.each(flags, fn flag ->
      FunWithFlags.disable(flag)
    end)
  end
end
