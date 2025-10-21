defmodule MyAppWeb.GraphQL.Resolvers.CompileTest do
  use ExUnit.Case

  @moduledoc """
  Test to verify all GraphQL resolvers compile correctly.
  """

  test "all resolver modules compile without errors" do
    # Test that all resolver modules can be loaded
    assert Code.ensure_loaded?(MyAppWeb.GraphQL.Resolvers.BookingResolver)
    assert Code.ensure_loaded?(MyAppWeb.GraphQL.Resolvers.CrewResolver)
    assert Code.ensure_loaded?(MyAppWeb.GraphQL.Resolvers.ManualDispatchResolver)
    assert Code.ensure_loaded?(MyAppWeb.GraphQL.Resolvers.ScheduleResolver)
    assert Code.ensure_loaded?(MyAppWeb.GraphQL.Resolvers.RouteResolver)
    assert Code.ensure_loaded?(MyAppWeb.GraphQL.Resolvers.DSPyResolver)
    assert Code.ensure_loaded?(MyAppWeb.GraphQL.Resolvers.HCPResolver)
    assert Code.ensure_loaded?(MyAppWeb.GraphQL.Resolvers.TimeSlotResolver)
  end

  test "resolver modules have required functions" do
    # Test that key functions exist in the modules
    booking_resolver_functions = [
      :list_bookings, :get_booking, :get_booking_progress,
      :create_booking, :create_manual_booking, :reschedule_booking,
      :cancel_booking, :update_booking_status
    ]

    crew_resolver_functions = [
      :list_crews, :get_crew, :get_schedule, :get_performance_metrics,
      :get_current_schedule, :create_crew_pair, :update_crew,
      :set_time_off, :update_home_address
    ]

    schedule_resolver_functions = [
      :get_daily_schedule, :get_crew_schedule, :get_available_slots,
      :get_schedule_conflicts, :get_optimization_suggestions,
      :get_schedule_analytics, :optimize_schedule, :reschedule_job,
      :block_time_slot
    ]

    # Check if functions are exported
    booking_exports = MyAppWeb.GraphQL.Resolvers.BookingResolver.__info__(:functions)
    crew_exports = MyAppWeb.GraphQL.Resolvers.CrewResolver.__info__(:functions)
    schedule_exports = MyAppWeb.GraphQL.Resolvers.ScheduleResolver.__info__(:functions)

    # Verify key functions exist
    Enum.each(booking_resolver_functions, fn func ->
      assert Keyword.has_key?(booking_exports, func), "Missing function #{func} in BookingResolver"
    end)

    Enum.each(crew_resolver_functions, fn func ->
      assert Keyword.has_key?(crew_exports, func), "Missing function #{func} in CrewResolver"
    end)

    Enum.each(schedule_resolver_functions, fn func ->
      assert Keyword.has_key?(schedule_exports, func), "Missing function #{func} in ScheduleResolver"
    end)
  end

  test "resolver modules have proper module attributes" do
    # Test that modules have proper documentation
    assert MyAppWeb.GraphQL.Resolvers.BookingResolver.__info__(:attributes)[:moduledoc] != nil
    assert MyAppWeb.GraphQL.Resolvers.CrewResolver.__info__(:attributes)[:moduledoc] != nil
    assert MyAppWeb.GraphQL.Resolvers.ScheduleResolver.__info__(:attributes)[:moduledoc] != nil
  end
end
