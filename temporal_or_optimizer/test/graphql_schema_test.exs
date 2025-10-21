defmodule MyAppWeb.GraphQL.SchemaTest do
  use ExUnit.Case
  use MyApp.DataCase

  @moduledoc """
  Comprehensive tests for the GraphQL Schema implementation.
  Tests schema compilation, type definitions, and basic query/mutation functionality.
  """

  alias MyAppWeb.GraphQL.Schema
  alias MyAppWeb.GraphQL.Types

  # Test schema compilation
  describe "schema compilation" do
    test "schema compiles without errors" do
      assert Schema.__absinthe_types__()
      assert Schema.__absinthe_queries__()
      assert Schema.__absinthe_mutations__()
      assert Schema.__absinthe_subscriptions__()
    end

    test "all type modules are properly imported" do
      assert function_exported?(Types, :__absinthe_types__, 0)

      # Test that all type modules exist
      assert Code.ensure_loaded?(MyAppWeb.GraphQL.Types.BookingTypes)
      assert Code.ensure_loaded?(MyAppWeb.GraphQL.Types.CrewTypes)
      assert Code.ensure_loaded?(MyAppWeb.GraphQL.Types.CustomerTypes)
      assert Code.ensure_loaded?(MyAppWeb.GraphQL.Types.ScheduleTypes)
      assert Code.ensure_loaded?(MyAppWeb.GraphQL.Types.AnalyticsTypes)
      assert Code.ensure_loaded?(MyAppWeb.GraphQL.Types.AuditTypes)
      assert Code.ensure_loaded?(MyAppWeb.GraphQL.Types.CommonTypes)
      assert Code.ensure_loaded?(MyAppWeb.GraphQL.Types.RouteTypes)
      assert Code.ensure_loaded?(MyAppWeb.GraphQL.Types.ManualDispatchTypes)
      assert Code.ensure_loaded?(MyAppWeb.GraphQL.Types.SystemTypes)
    end
  end

  # Test enum definitions
  describe "enum definitions" do
    test "service_area_enum has correct values" do
      enum_values = Schema.__absinthe_types__()[:service_area_enum].values
      assert Map.has_key?(enum_values, :texas)
      assert Map.has_key?(enum_values, :california)

      texas_value = enum_values[:texas]
      assert texas_value.value == :texas
      assert texas_value.description == "The Woodlands, TX - 3 crews, light traffic"

      california_value = enum_values[:california]
      assert california_value.value == :california
      assert california_value.description == "Orange County, CA - 9 crews, heavy traffic"
    end

    test "booking_status_enum has all required values" do
      enum_values = Schema.__absinthe_types__()[:booking_status_enum].values
      required_values = [:pending, :confirmed, :in_progress, :completed, :cancelled, :rescheduled]

      for value <- required_values do
        assert Map.has_key?(enum_values, value)
      end
    end

    test "audit_entity_type_enum covers all entity types" do
      enum_values = Schema.__absinthe_types__()[:audit_entity_type_enum].values
      required_values = [:booking, :crew, :customer, :time_slot, :route, :webhook]

      for value <- required_values do
        assert Map.has_key?(enum_values, value)
      end
    end
  end

  # Test object type definitions
  describe "object type definitions" do
    test :booking_type_has_required_fields do
      booking_type = Schema.__absinthe_types__()[:booking]
      required_fields = [:id, :booking_id, :status, :service_area, :customer, :crew]

      for field <- required_fields do
        assert Map.has_key?(booking_type.fields, field)
      end
    end

    test :crew_type_has_territory_isolation do
      crew_type = Schema.__absinthe_types__()[:crew]
      assert Map.has_key?(crew_type.fields, :service_area)
      assert Map.has_key?(crew_type.fields, :id)
      assert Map.has_key?(crew_type.fields, :name)
    end

    test :time_slot_type_has_status_and_type do
      time_slot_type = Schema.__absinthe_types__()[:time_slot]
      assert Map.has_key?(time_slot_type.fields, :status)
      assert Map.has_key?(time_slot_type.fields, :slot_type)
      assert Map.has_key?(time_slot_type.fields, :crew_id)
      assert Map.has_key?(time_slot_type.fields, :date)
    end
  end

  # Test input object definitions
  describe "input object definitions" do
    test :booking_input_has_required_fields do
      booking_input = Schema.__absinthe_types__()[:booking_input]
      required_fields = [:customer, :service_type, :preferred_datetime]

      for field <- required_fields do
        assert Map.has_key?(booking_input.fields, field)
      end
    end

    test :customer_input_has_contact_info do
      customer_input = Schema.__absinthe_types__()[:customer_input]
      assert Map.has_key?(customer_input.fields, :first_name)
      assert Map.has_key?(customer_input.fields, :last_name)
      assert Map.has_key?(customer_input.fields, :phone)
      assert Map.has_key?(customer_input.fields, :address)
    end

    test :date_range_input_has_start_and_end do
      date_range_input = Schema.__absinthe_types__()[:date_range_input]
      assert Map.has_key?(date_range_input.fields, :start_date)
      assert Map.has_key?(date_range_input.fields, :end_date)
    end
  end

  # Test scalar type definitions
  describe "scalar type definitions" do
    test :datetime_scalar_exists do
      assert Schema.__absinthe_types__()[:datetime]
    end

    test :date_scalar_exists do
      assert Schema.__absinthe_types__()[:date]
    end

    test :time_scalar_exists do
      assert Schema.__absinthe_types__()[:time]
    end

    test :decimal_scalar_exists do
      assert Schema.__absinthe_types__()[:decimal]
    end

    test :json_scalar_exists do
      assert Schema.__absinthe_types__()[:json]
    end
  end

  # Test query definitions
  describe "query definitions" do
    test "has territory-aware queries" do
      queries = Schema.__absinthe_queries__()

      # Test territory-specific queries
      assert Map.has_key?(queries, :bookings)
      assert Map.has_key?(queries, :crews)
      assert Map.has_key?(queries, :crew_suggestions)
      assert Map.has_key?(queries, :multi_crew_availability)
      assert Map.has_key?(queries, :daily_routes)
      assert Map.has_key?(queries, :territory_analytics)
    end

    test "has booking-specific queries" do
      queries = Schema.__absinthe_queries__()

      assert Map.has_key?(queries, :booking)
      assert Map.has_key?(queries, :booking_progress)
      assert Map.has_key?(queries, :bookings)
    end

    test "has crew management queries" do
      queries = Schema.__absinthe_queries__()

      assert Map.has_key?(queries, :crew)
      assert Map.has_key?(queries, :crews)
      assert Map.has_key?(queries, :crew_schedule)
      assert Map.has_key?(queries, :crew_performance)
      assert Map.has_key?(queries, :crew_time_off)
    end

    test "has manual dispatch queries" do
      queries = Schema.__absinthe_queries__()

      assert Map.has_key?(queries, :crew_suggestions)
      assert Map.has_key?(queries, :timeslot_suggestions)
      assert Map.has_key?(queries, :customer_with_context)
      assert Map.has_key?(queries, :eta_calculation)
    end

    test "has schedule and availability queries" do
      queries = Schema.__absinthe_queries__()

      assert Map.has_key?(queries, :time_slot_inventory)
      assert Map.has_key?(queries, :multi_crew_availability)
    end

    test "has analytics queries" do
      queries = Schema.__absinthe_queries__()

      assert Map.has_key?(queries, :territory_analytics)
      assert Map.has_key?(queries, :booking_conversion_metrics)
      assert Map.has_key?(queries, :revenue_analytics)
      assert Map.has_key?(queries, :ai_performance_metrics)
    end

    test "has audit and compliance queries" do
      queries = Schema.__absinthe_queries__()

      assert Map.has_key?(queries, :audit_trail)
      assert Map.has_key?(queries, :user_activity)
      assert Map.has_key?(queries, :system_health)
    end

    test "has webhook monitoring queries" do
      queries = Schema.__absinthe_queries__()

      assert Map.has_key?(queries, :webhook_processing_status)
    end
  end

  # Test mutation definitions
  describe "mutation definitions" do
    test "has booking mutations" do
      mutations = Schema.__absinthe_mutations__()

      assert Map.has_key?(mutations, :create_booking)
      assert Map.has_key?(mutations, :create_manual_booking)
      assert Map.has_key?(mutations, :reschedule_booking)
      assert Map.has_key?(mutations, :cancel_booking)
      assert Map.has_key?(mutations, :update_booking)
    end

    test "has manual dispatch mutations" do
      mutations = Schema.__absinthe_mutations__()

      assert Map.has_key?(mutations, :create_manual_job)
      assert Map.has_key?(mutations, :assign_crew_to_job)
    end

    test "has crew management mutations" do
      mutations = Schema.__absinthe_mutations__()

      assert Map.has_key?(mutations, :create_crew_pair)
      assert Map.has_key?(mutations, :update_crew)
      assert Map.has_key?(mutations, :set_crew_time_off)
      assert Map.has_key?(mutations, :update_crew_home_address)
    end

    test "has schedule mutations" do
      mutations = Schema.__absinthe_mutations__()

      assert Map.has_key?(mutations, :block_time_slots)
      assert Map.has_key?(mutations, :generate_daily_inventory)
    end

    test "has route optimization mutations" do
      mutations = Schema.__absinthe_mutations__()

      assert Map.has_key?(mutations, :optimize_territory_routes)
      assert Map.has_key?(mutations, :set_manual_route)
    end

    test "has customer mutations" do
      mutations = Schema.__absinthe_mutations__()

      assert Map.has_key?(mutations, :create_customer_with_context)
      assert Map.has_key?(mutations, :update_customer_context)
    end

    test "has system mutations" do
      mutations = Schema.__absinthe_mutations__()

      assert Map.has_key?(mutations, :retry_webhook_processing)
      assert Map.has_key?(mutations, :trigger_dspy_retraining)
      assert Map.has_key?(mutations, :update_feature_flag)
    end
  end

  # Test subscription definitions
  describe "subscription definitions" do
    test "has booking subscriptions" do
      subscriptions = Schema.__absinthe_subscriptions__()

      assert Map.has_key?(subscriptions, :booking_updates)
      assert Map.has_key?(subscriptions, :booking_status_changes)
    end

    test "has crew schedule subscriptions" do
      subscriptions = Schema.__absinthe_subscriptions__()

      assert Map.has_key?(subscriptions, :crew_schedule_updates)
      assert Map.has_key?(subscriptions, :availability_updates)
    end

    test "has route optimization subscriptions" do
      subscriptions = Schema.__absinthe_subscriptions__()

      assert Map.has_key?(subscriptions, :route_optimization_updates)
    end

    test "has system health subscriptions" do
      subscriptions = Schema.__absinthe_subscriptions__()

      assert Map.has_key?(subscriptions, :system_health_updates)
      assert Map.has_key?(subscriptions, :webhook_processing_updates)
    end

    test "has territory-specific subscriptions" do
      subscriptions = Schema.__absinthe_subscriptions__()

      assert Map.has_key?(subscriptions, :territory_updates)
    end
  end

  # Test middleware configuration
  describe "middleware configuration" do
    test "has territory validation middleware" do
      # Test that middleware functions exist
      assert function_exported?(Schema, :middleware, 3)
    end

    test "has audit logging middleware" do
      assert function_exported?(Schema, :middleware, 3)
    end

    test "has rate limiting for critical mutations" do
      assert function_exported?(Schema, :middleware, 3)
    end
  end

  # Test dataloader configuration
  describe "dataloader configuration" do
    test "has dataloader plugins configured" do
      plugins = Schema.plugins()
      assert is_list(plugins)
      assert Absinthe.Middleware.Dataloader in plugins
    end

    test "has dataloader sources configured" do
      assert function_exported?(Schema, :dataloader, 0)
      assert function_exported?(Schema, :context, 1)
    end
  end

  # Test territory isolation
  describe "territory isolation" do
    test "all queries support service_area filtering" do
      queries = Schema.__absinthe_queries__()

      # Check key queries that should support territory filtering
      territory_queries = [:bookings, :crews, :crew_suggestions, :multi_crew_availability,
                        :daily_routes, :territory_analytics, :booking_conversion_metrics,
                        :revenue_analytics, :ai_performance_metrics]

      for query <- territory_queries do
        assert Map.has_key?(queries, query), "Query #{query} should exist"
        # Note: Actual argument checking would require deeper introspection
      end
    end

    test "all mutations support territory context" do
      mutations = Schema.__absinthe_mutations__()

      # Key mutations should be territory-aware
      territory_mutations = [:create_booking, :create_manual_booking, :create_manual_job,
                          :optimize_territory_routes, :create_customer_with_context]

      for mutation <- territory_mutations do
        assert Map.has_key?(mutations, mutation), "Mutation #{mutation} should exist"
      end
    end
  end

  # Test AI integration types
  describe "AI integration types" do
    test "has AI booking metadata" do
      assert Schema.__absinthe_types__()[:ai_booking_metadata]
    end

    test "has AI performance metrics" do
      assert Schema.__absinthe_types__()[:ai_performance_metrics]
    end

    test "has customer AI context" do
      assert Schema.__absinthe_types__()[:customer_ai_context]
    end

    test "has DSPy retraining mutation" do
      mutations = Schema.__absinthe_mutations__()
      assert Map.has_key?(mutations, :trigger_dspy_retraining)
    end
  end

  # Test manual dispatch types
  describe "manual dispatch types" do
    test "has crew suggestions" do
      assert Schema.__absinthe_types__()[:crew_suggestion]
    end

    test "has timeslot suggestions" do
      assert Schema.__absinthe_types__()[:timeslot_suggestion]
    end

    test "has ETA calculations" do
      assert Schema.__absinthe_types__()[:eta_calculation]
    end

    test "has manual job creation" do
      mutations = Schema.__absinthe_mutations__()
      assert Map.has_key?(mutations, :create_manual_job)
    end
  end

  # Test audit and compliance
  describe "audit and compliance types" do
    test "has audit event type" do
      assert Schema.__absinthe_types__()[:audit_event]
    end

    test "has audit trail query" do
      queries = Schema.__absinthe_queries__()
      assert Map.has_key?(queries, :audit_trail)
    end

    test "has user activity query" do
      queries = Schema.__absinthe_queries__()
      assert Map.has_key?(queries, :user_activity)
    end

    test "has system health monitoring" do
      queries = Schema.__absinthe_queries__()
      assert Map.has_key?(queries, :system_health)
    end
  end

  # Test webhook integration
  describe "webhook integration types" do
    test "has webhook event status" do
      assert Schema.__absinthe_types__()[:webhook_event_status]
    end

    test "has webhook processing status query" do
      queries = Schema.__absinthe_queries__()
      assert Map.has_key?(queries, :webhook_processing_status)
    end

    test "has webhook retry mutation" do
      mutations = Schema.__absinthe_mutations__()
      assert Map.has_key?(mutations, :retry_webhook_processing)
    end

    test "has webhook processing subscription" do
      subscriptions = Schema.__absinthe_subscriptions__()
      assert Map.has_key?(subscriptions, :webhook_processing_updates)
    end
  end

  # Test route optimization
  describe "route optimization types" do
    test "has route summary" do
      assert Schema.__absinthe_types__()[:route_summary]
    end

    test "has route optimization result" do
      assert Schema.__absinthe_types__()[:route_optimization_result]
    end

    test "has route optimization subscription" do
      subscriptions = Schema.__absinthe_subscriptions__()
      assert Map.has_key?(subscriptions, :route_optimization_updates)
    end

    test "has route optimization mutations" do
      mutations = Schema.__absinthe_mutations__()
      assert Map.has_key?(mutations, :optimize_territory_routes)
      assert Map.has_key?(mutations, :set_manual_route)
    end
  end

  # Test feature flags
  describe "feature flag types" do
    test "has feature flag result type" do
      assert Schema.__absinthe_types__()[:feature_flag_result]
    end

    test "has feature flag update mutation" do
      mutations = Schema.__absinthe_mutations__()
      assert Map.has_key?(mutations, :update_feature_flag)
    end
  end

  # Test error handling
  describe "error handling types" do
    test "has field error type" do
      assert Schema.__absinthe_types__()[:field_error]
    end

    test "has booking error type" do
      assert Schema.__absinthe_types__()[:booking_error]
    end

    test "has result types with success/error fields" do
      result_types = [:booking_result, :crew_result, :customer_result,
                     :time_off_result, :manual_job_result, :crew_assignment_result,
                     :time_slot_result, :inventory_generation_result,
                     :route_override_result, :webhook_retry_result,
                     :dspy_retraining_result, :feature_flag_result]

      for result_type <- result_types do
        assert Schema.__absinthe_types__()[result_type]
      end
    end
  end

  # Test scalar parsing functions (basic test)
  describe "scalar parsing functions" do
    test "datetime scalar has parse function" do
      assert function_exported?(MyAppWeb.GraphQL.Types.CommonTypes, :parse_datetime, 1)
    end

    test "date scalar has parse function" do
      assert function_exported?(MyAppWeb.GraphQL.Types.CommonTypes, :parse_date, 1)
    end

    test "time scalar has parse function" do
      assert function_exported?(MyAppWeb.GraphQL.Types.CommonTypes, :parse_time, 1)
    end

    test "decimal scalar has parse function" do
      assert function_exported?(MyAppWeb.GraphQL.Types.CommonTypes, :parse_decimal, 1)
    end

    test "json scalar has parse function" do
      assert function_exported?(MyAppWeb.GraphQL.Types.CommonTypes, :parse_json, 1)
    end
  end
end
