defmodule TemporalOrOptimizer.CompilationTest do
  use ExUnit.Case

  test "all modules compile successfully" do
    # Test that all the main modules can be loaded
    assert Code.ensure_loaded?(TimeSlotInventory)
    assert Code.ensure_loaded?(TimeSlotInventory.TimeSlot)
    assert Code.ensure_loaded?(TimeSlotInventory.Employee)
    assert Code.ensure_loaded?(TimeSlotInventory.CrewMember)
    assert Code.ensure_loaded?(TimeSlotInventory.InventoryService)
    assert Code.ensure_loaded?(MyApp.BookingOrchestrator)
    assert Code.ensure_loaded?(MyAppWeb.GraphQL.Schema)
    assert Code.ensure_loaded?(MyAppWeb.GraphQL.Types)
    assert Code.ensure_loaded?(MyAppWeb.GraphQL.Resolvers.BookingResolver)
    assert Code.ensure_loaded?(MyAppWeb.GraphQL.Resolvers.TimeSlotResolver)
  end

  test "TimeSlot schema has correct fields" do
    fields = TimeSlotInventory.TimeSlot.__schema__(:fields)

    # Check that essential fields exist
    assert :id in fields
    assert :date in fields
    assert :start_time in fields
    assert :end_time in fields
    assert :status in fields
    assert :service_area in fields
    assert :employee_id in fields
    assert :job_id in fields
    assert :service_type in fields
  end

  test "CrewMember schema has correct fields" do
    fields = TimeSlotInventory.CrewMember.__schema__(:fields)

    # Check that essential fields exist
    assert :id in fields
    assert :name in fields
    assert :service_area in fields
    assert :active in fields
    assert :hcp_employee_id in fields
    assert :skills in fields
  end

  test "BookingOrchestrator has required functions" do
    functions = MyApp.BookingOrchestrator.__info__(:functions)

    # Check that key functions exist
    function_names = Enum.map(functions, fn {name, _arity} -> name end)

    assert :create_booking in function_names
    assert :update_booking in function_names
    assert :cancel_booking in function_names
    assert :get_booking in function_names
  end
end
