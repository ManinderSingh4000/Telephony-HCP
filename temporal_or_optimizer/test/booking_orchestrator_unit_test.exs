defmodule BookingOrchestratorUnitTest do
  use ExUnit.Case

  # Test the module without starting the GenServer
  describe "module functions" do
    test "module compiles and exports expected functions" do
      assert function_exported?(BookingOrchestrator, :start_link, 0)
      assert function_exported?(BookingOrchestrator, :start_link, 1)
      assert function_exported?(BookingOrchestrator, :create_booking, 3)
      assert function_exported?(BookingOrchestrator, :get_crew_recommendations, 3)
      assert function_exported?(BookingOrchestrator, :check_multi_crew_availability, 3)
      assert function_exported?(BookingOrchestrator, :reschedule_booking, 3)
    end
  end

  describe "territory validation" do
    test "validates territory names correctly" do
      # Test that only texas and california are valid territories
      request = %{
        customer: %{first_name: "Test", last_name: "User", phone: "555-0000"},
        service_type: "standard_house_clean",
        preferred_datetime: DateTime.utc_now(),
        address: "123 Test St"
      }

      # These should return invalid_service_area error
      invalid_territories = ["invalid", "new_york", "florida", "texas1", "california2"]

      Enum.each(invalid_territories, fn territory ->
        result = BookingOrchestrator.create_booking(request, territory)
        assert {:error, :invalid_service_area} = result
      end)

      # These should not return invalid_service_area error (but might return other errors)
      valid_territories = ["texas", "california"]

      Enum.each(valid_territories, fn territory ->
        result = BookingOrchestrator.create_booking(request, territory)
        refute {:error, :invalid_service_area} = result
      end)
    end
  end

  describe "service type validation" do
    test "handles different service types without crashing" do
      service_types = [
        "whole_house_deep_clean",
        "move_out_clean",
        "standard_house_clean",
        "invalid_service_type"  # Should handle gracefully
      ]

      Enum.each(service_types, fn service_type ->
        request = %{
          customer: %{first_name: "Test", last_name: "User", phone: "555-0000"},
          service_type: service_type,
          preferred_datetime: DateTime.utc_now(),
          address: "123 Test St"
        }

        # Should not crash for any service type
        result = BookingOrchestrator.get_crew_recommendations(
          request,
          "texas",
          DateTime.utc_now()
        )

        # Should return either success or error, but not crash
        assert match?({:ok, _}, result) or match?({:error, _}, result)
      end)
    end
  end

  describe "error handling" do
    test "handles malformed requests without crashing" do
      # Test with various malformed requests
      malformed_requests = [
        %{},  # Empty request
        %{customer: %{}},  # Missing required fields
        %{customer: %{first_name: "Test"}},  # Partial customer info
        %{
          customer: %{first_name: "Test", last_name: "User", phone: "555-0000"},
          service_type: "standard_house_clean"
          # Missing preferred_datetime and address
        }
      ]

      Enum.each(malformed_requests, fn request ->
        # Should not crash
        result = BookingOrchestrator.get_crew_recommendations(
          request,
          "texas",
          DateTime.utc_now()
        )

        # Should return some result (either success or error)
        assert match?({:ok, _}, result) or match?({:error, _}, result)
      end)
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

  describe "reschedule functionality" do
    test "reschedule function works with basic parameters" do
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

    test "reschedule handles different territories" do
      booking_id = "test_booking_456"
      new_preferences = %{
        preferred_datetime: DateTime.utc_now(),
        service_type: "move_out_clean"
      }

      # Test with California territory
      {:ok, result} = BookingOrchestrator.reschedule_booking(
        booking_id,
        new_preferences,
        "california"
      )

      assert result.status == "reschedule_initiated"
      assert result.booking_id == booking_id
    end
  end

  describe "multi-crew availability" do
    test "function exists and handles basic parameters" do
      job_details = %{
        service_type: "standard_house_clean",
        estimated_duration: 120
      }

      time_range = %{
        start: DateTime.utc_now(),
        end: DateTime.add(DateTime.utc_now(), 4 * 60 * 60, :second)
      }

      # Should not crash
      result = BookingOrchestrator.check_multi_crew_availability(
        job_details,
        "texas",
        time_range
      )

      # Should return either success or error
      assert match?({:ok, _}, result) or match?({:error, _}, result)
    end
  end
end
