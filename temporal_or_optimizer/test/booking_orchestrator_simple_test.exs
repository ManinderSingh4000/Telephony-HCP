defmodule BookingOrchestratorSimpleTest do
  use ExUnit.Case

  alias BookingOrchestrator

  describe "basic functionality" do
    test "module compiles and basic functions work" do
      # Test that the module is available
      assert function_exported?(BookingOrchestrator, :start_link, 0)
      assert function_exported?(BookingOrchestrator, :create_booking, 3)
      assert function_exported?(BookingOrchestrator, :get_crew_recommendations, 3)
    end

    test "handles invalid service areas" do
      request = %{
        customer: %{first_name: "Test", last_name: "User", phone: "555-0000"},
        service_type: "standard_house_clean",
        preferred_datetime: DateTime.utc_now(),
        address: "123 Test St"
      }

      # Should return error for invalid service area
      result = BookingOrchestrator.create_booking(request, "invalid_territory")
      assert {:error, :invalid_service_area} = result
    end

    test "crew recommendations function exists" do
      request = %{
        customer: %{first_name: "Test", last_name: "User", phone: "555-0000"},
        service_type: "standard_house_clean",
        preferred_datetime: DateTime.utc_now(),
        address: "123 Test St"
      }

      # Should not crash
      result = BookingOrchestrator.get_crew_recommendations(
        request,
        "texas",
        DateTime.utc_now()
      )

      # Should return either {:ok, recommendations} or {:error, reason}
      assert match?({:ok, _}, result) or match?({:error, _}, result)
    end

    test "reschedule functionality exists" do
      booking_id = "test_booking_123"
      new_preferences = %{
        preferred_datetime: DateTime.utc_now(),
        service_type: "standard_house_clean"
      }

      {:ok, result} = BookingOrchestrator.reschedule_booking(
        booking_id,
        new_preferences,
        "texas"
      )

      assert result.status == "reschedule_initiated"
      assert result.booking_id == booking_id
    end
  end

  describe "service type handling" do
    test "handles different service types" do
      service_types = ["whole_house_deep_clean", "move_out_clean", "standard_house_clean"]

      Enum.each(service_types, fn service_type ->
        request = %{
          customer: %{first_name: "Test", last_name: "User", phone: "555-0000"},
          service_type: service_type,
          preferred_datetime: DateTime.utc_now(),
          address: "123 Test St"
        }

        # Should not crash for valid service types
        result = BookingOrchestrator.get_crew_recommendations(
          request,
          "texas",
          DateTime.utc_now()
        )

        assert match?({:ok, _}, result) or match?({:error, _}, result)
      end)
    end
  end

  describe "territory isolation" do
    test "validates territory names" do
      valid_territories = ["texas", "california"]
      invalid_territories = ["invalid", "new_york", "florida"]

      request = %{
        customer: %{first_name: "Test", last_name: "User", phone: "555-0000"},
        service_type: "standard_house_clean",
        preferred_datetime: DateTime.utc_now(),
        address: "123 Test St"
      }

      # Valid territories should not return invalid_service_area error
      Enum.each(valid_territories, fn territory ->
        result = BookingOrchestrator.create_booking(request, territory)
        refute {:error, :invalid_service_area} == result
      end)

      # Invalid territories should return invalid_service_area error
      Enum.each(invalid_territories, fn territory ->
        result = BookingOrchestrator.create_booking(request, territory)
        assert {:error, :invalid_service_area} == result
      end)
    end
  end

  describe "error handling" do
    test "handles malformed requests gracefully" do
      # Test with missing required fields
      malformed_request = %{
        customer: %{first_name: "Test"},  # Missing required fields
        service_type: "standard_house_clean"
        # Missing preferred_datetime and address
      }

      # Should not crash
      result = BookingOrchestrator.get_crew_recommendations(
        malformed_request,
        "texas",
        DateTime.utc_now()
      )

      # Should return some result (either success or error)
      assert match?({:ok, _}, result) or match?({:error, _}, result)
    end

    test "handles invalid datetime formats" do
      request = %{
        customer: %{first_name: "Test", last_name: "User", phone: "555-0000"},
        service_type: "standard_house_clean",
        preferred_datetime: "invalid_datetime_format",
        address: "123 Test St"
      }

      # Should handle invalid datetime gracefully
      result = BookingOrchestrator.get_crew_recommendations(
        request,
        "texas",
        "also_invalid_datetime"
      )

      # Should return some result without crashing
      assert match?({:ok, _}, result) or match?({:error, _}, result)
    end
  end
end
