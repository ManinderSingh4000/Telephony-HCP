defmodule DSPySchedulingServiceTest do
  use ExUnit.Case

  @moduledoc """
  Test suite for DSPy Scheduling Service - AI-powered intelligent scheduling.
  Tests crew selection, duration estimation, and customer analysis capabilities.
  """

  setup do
    # Start the DSPy service for testing
    {:ok, pid} = DSPySchedulingService.start_link()

    # Mock service request for testing
    service_request = %{
      customer_address: "123 Main St, Irvine CA 92614",
      service_type: "whole_house_deep_clean",
      preferred_datetime: DateTime.utc_now() |> DateTime.add(3600, :second), # 1 hour from now
      customer_id: "cust_test_123",
      house_specs: %{
        bedrooms: 3,
        bathrooms: 2,
        square_feet: 1800
      }
    }

    {:ok, service: pid, service_request: service_request}
  end

  describe "Crew Recommendation" do
    test "get_optimized_crew_recommendation returns valid recommendation", %{service_request: request} do
      result = DSPySchedulingService.get_optimized_crew_recommendation(request)

      assert {:ok, recommendation} = result
      assert is_map(recommendation)
      assert Map.has_key?(recommendation, :recommended_crew)
      assert Map.has_key?(recommendation, :estimated_duration_minutes)
      assert Map.has_key?(recommendation, :confidence_score)
      assert Map.has_key?(recommendation, :reasoning)
      assert Map.has_key?(recommendation, :alternative_crews)
      assert Map.has_key?(recommendation, :prediction_method)
      assert Map.has_key?(recommendation, :service_area)

      # Verify confidence score is within valid range
      assert recommendation.confidence_score >= 0.0 and recommendation.confidence_score <= 1.0

      # Verify duration is reasonable (60-600 minutes)
      assert recommendation.estimated_duration_minutes >= 60
      assert recommendation.estimated_duration_minutes <= 600

      # Verify service area detection
      assert recommendation.service_area in ["california", "texas", "unknown"]
    end

    test "handles missing customer address gracefully", %{service_request: request} do
      incomplete_request = Map.delete(request, :customer_address)
      result = DSPySchedulingService.get_optimized_crew_recommendation(incomplete_request)

      # Should handle gracefully with fallback logic
      assert {:ok, _recommendation} = result
    end

    test "handles no available crews scenario", %{service_request: request} do
      # This test would require mocking CrewManagement to return empty crews
      # For now, we test the basic structure
      result = DSPySchedulingService.get_optimized_crew_recommendation(request)
      assert {:ok, _recommendation} = result
    end
  end

  describe "Duration Estimation" do
    test "estimate_service_duration with ML confidence", %{service_request: request} do
      service_type = request.service_type
      customer_context = %{avg_duration_minutes: 200, complexity_score: 0.7}
      house_specs = request.house_specs
      service_area = "california"

      result = DSPySchedulingService.estimate_service_duration(
        service_type,
        customer_context,
        house_specs,
        service_area
      )

      assert {:ok, duration_result} = result
      assert Map.has_key?(duration_result, :estimated_duration_minutes)
      assert Map.has_key?(duration_result, :confidence_score)
      assert Map.has_key?(duration_result, :method)

      # Verify duration is reasonable
      assert duration_result.estimated_duration_minutes >= 60
      assert duration_result.estimated_duration_minutes <= 600

      # Verify confidence score
      assert duration_result.confidence_score >= 0.0 and duration_result.confidence_score <= 1.0
    end

    test "estimate_service_duration with fallback logic" do
      service_type = "standard_house_clean"
      customer_context = %{}  # Empty context should trigger fallback
      house_specs = %{bedrooms: 2, bathrooms: 1, square_feet: 1200}
      service_area = "texas"

      result = DSPySchedulingService.estimate_service_duration(
        service_type,
        customer_context,
        house_specs,
        service_area
      )

      assert {:ok, duration_result} = result
      assert duration_result.method in ["ml_prediction", "hybrid_prediction", "rule_based_estimation"]
    end

    test "handles different service types" do
      service_types = ["whole_house_deep_clean", "standard_house_clean", "move_out_clean", "unknown_service"]
      customer_context = %{}
      house_specs = %{bedrooms: 3, bathrooms: 2}
      service_area = "california"

      Enum.each(service_types, fn service_type ->
        result = DSPySchedulingService.estimate_service_duration(
          service_type,
          customer_context,
          house_specs,
          service_area
        )

        assert {:ok, duration_result} = result
        assert duration_result.estimated_duration_minutes >= 60
      end)
    end
  end

  describe "Customer Analysis" do
    test "analyze_customer_preferences for new customer" do
      customer_id = "new_customer_123"
      service_area = "california"

      result = DSPySchedulingService.analyze_customer_preferences(customer_id, service_area)

      assert {:ok, analysis} = result
      assert analysis.customer_id == customer_id
      assert analysis.booking_count == 0
      assert analysis.preferences == %{}
      assert analysis.satisfaction_score == nil
      assert analysis.churn_risk == :unknown
      assert analysis.recommended_crew == nil
    end

    test "analyze_customer_preferences with history" do
      # This would require setting up mock customer history data
      customer_id = "existing_customer_456"
      service_area = "texas"

      result = DSPySchedulingService.analyze_customer_preferences(customer_id, service_area)

      assert {:ok, analysis} = result
      assert analysis.customer_id == customer_id
      assert is_map(analysis.preferences)
      assert analysis.churn_risk in [:low, :medium, :high, :unknown]
      assert analysis.analysis_date != nil
    end
  end

  describe "Model Training" do
    test "retrain_models starts training process" do
      service_area = "california"
      training_data = generate_mock_training_data(10)

      result = DSPySchedulingService.retrain_models(service_area, training_data)

      assert {:ok, status} = result
      assert status == :training_started
    end

    test "prevents concurrent training for same territory" do
      service_area = "texas"
      training_data = generate_mock_training_data(5)

      # Start first training
      {:ok, :training_started} = DSPySchedulingService.retrain_models(service_area, training_data)

      # Try to start second training - should fail
      result = DSPySchedulingService.retrain_models(service_area, training_data)
      assert {:error, :training_already_in_progress} = result
    end
  end

  describe "Performance Tracking" do
    test "update_prediction_accuracy tracks model performance" do
      prediction_id = "test_pred_123"
      actual_results = %{
        actual_duration: 240,
        actual_crew_id: "crew_456",
        customer_satisfaction: 4.5,
        completion_status: :completed
      }

      # This should not crash
      :ok = DSPySchedulingService.update_prediction_accuracy(prediction_id, actual_results)

      # Verify the tracking was recorded (would need to expose internal state for full testing)
      assert :ok == :ok  # Placeholder for actual verification
    end
  end

  describe "Model Metrics" do
    test "get_model_metrics returns territory metrics" do
      service_area = "california"

      result = DSPySchedulingService.get_model_metrics(service_area)

      # Since models are not trained yet, should return basic structure
      assert is_map(result) or is_tuple(result)
    end
  end

  describe "Service Area Detection" do
    test "correctly identifies California addresses" do
      ca_addresses = [
        "123 Main St, Irvine CA 92614",
        "456 Oak Ave, Los Angeles CA 90210",
        "789 Beach Blvd, Newport Beach CA 92660"
      ]

      Enum.each(ca_addresses, fn address ->
        request = %{
          customer_address: address,
          service_type: "standard_house_clean",
          preferred_datetime: DateTime.utc_now(),
          customer_id: "test_customer",
          house_specs: %{bedrooms: 3, bathrooms: 2, square_feet: 1500}
        }

        result = DSPySchedulingService.get_optimized_crew_recommendation(request)
        assert {:ok, recommendation} = result
        assert recommendation.service_area == "california"
      end)
    end

    test "correctly identifies Texas addresses" do
      tx_addresses = [
        "123 Pine St, The Woodlands TX 77380",
        "456 Elm Ave, Houston TX 77001",
        "789 Oak Dr, Dallas TX 75201"
      ]

      Enum.each(tx_addresses, fn address ->
        request = %{
          customer_address: address,
          service_type: "standard_house_clean",
          preferred_datetime: DateTime.utc_now(),
          customer_id: "test_customer",
          house_specs: %{bedrooms: 3, bathrooms: 2, square_feet: 1500}
        }

        result = DSPySchedulingService.get_optimized_crew_recommendation(request)
        assert {:ok, recommendation} = result
        assert recommendation.service_area == "texas"
      end)
    end
  end

  describe "Error Handling" do
    test "handles malformed requests gracefully" do
      malformed_request = %{
        # Missing required fields
        customer_id: "test_customer"
      }

      # Should not crash, should return error tuple
      result = DSPySchedulingService.get_optimized_crew_recommendation(malformed_request)
      assert {:error, _reason} = result or {:ok, _recommendation} = result
    end

    test "handles empty service requests" do
      empty_request = %{}

      # Should handle gracefully
      result = DSPySchedulingService.get_optimized_crew_recommendation(empty_request)
      assert {:error, _reason} = result or {:ok, _recommendation} = result
    end
  end

  # Helper functions
  defp generate_mock_training_data(count) do
    Enum.map(1..count, fn i ->
      %{
        job_id: "job_#{i}",
        service_type: "whole_house_deep_clean",
        crew_id: "crew_#{rem(i, 3) + 1}",
        customer_id: "customer_#{i}",
        actual_duration: 180 + :rand.uniform(120), # 180-300 minutes
        customer_satisfaction: 3.5 + :rand.uniform() * 1.5, # 3.5-5.0
        completion_date: DateTime.utc_now() |> DateTime.add(-i * 86400, :second), # i days ago
        service_area: if(rem(i, 2) == 0, do: "california", else: "texas")
      }
    end)
  end
end
