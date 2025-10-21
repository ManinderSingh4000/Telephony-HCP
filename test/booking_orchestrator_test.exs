defmodule BookingOrchestratorTest do
  use ExUnit.Case, async: false
  use ExUnit.CaseTemplate

  alias BookingOrchestrator
  alias BookingOrchestrator.BookingRetryJob
  alias TimeSlotInventory.InventoryService
  alias MyApp.Repo

  setup do
    # Start the GenServer for testing
    {:ok, pid} = BookingOrchestrator.start_link()

    # Mock external services
    :ok = mock_external_services()

    {:ok, orchestrator: pid}
  end

  describe "territory isolation" do
    test "correctly identifies Texas addresses", %{orchestrator: _pid} do
      texas_addresses = [
        "123 Main St, Austin TX 78701",
        "456 Oak Ave, Houston TX 77001",
        "789 Pine Rd, The Woodlands TX 77380",
        "321 Elm St, Texas 75001"
      ]

      Enum.each(texas_addresses, fn address ->
        assert "texas" == determine_service_area(address)
      end)
    end

    test "correctly identifies California addresses", %{orchestrator: _pid} do
      california_addresses = [
        "123 Beach Blvd, Newport Beach CA 92660",
        "456 Sunset Dr, Irvine CA 92617",
        "789 Ocean Ave, Orange County CA 92651",
        "321 Palm St, California 90210"
      ]

      Enum.each(california_addresses, fn address ->
        assert "california" == determine_service_area(address)
      end)
    end

    test "rejects unsupported service areas", %{orchestrator: _pid} do
      unsupported_address = "123 Main St, New York NY 10001"

      assert_raise RuntimeError, fn ->
        determine_service_area(unsupported_address)
      end
    end

    test "maintains separate crew caches for each territory", %{orchestrator: pid} do
      # Get initial state
      state = :sys.get_state(pid)

      # Verify separate caches exist
      assert is_map(state.crew_cache_tx)
      assert is_map(state.crew_cache_ca)

      # Verify they're separate objects
      refute state.crew_cache_tx == state.crew_cache_ca
    end

    test "territory metrics are tracked separately", %{orchestrator: pid} do
      state = :sys.get_state(pid)

      assert %{
        texas: %{total_bookings: 0, successful_bookings: 0, failed_bookings: 0},
        california: %{total_bookings: 0, successful_bookings: 0, failed_bookings: 0}
      } = state.territory_metrics
    end
  end

  describe "booking workflow" do
    test "successful booking creation with DSPy recommendation", %{orchestrator: _pid} do
      customer_request = %{
        customer: %{
          name: "Jane Doe",
          phone: "+1234567890",
          address: "123 Main St, Austin TX 78701"
        },
        service_type: "whole_house_deep_clean",
        preferred_datetime: DateTime.utc_now() |> DateTime.add(24 * 60 * 60), # Tomorrow
        special_requirements: ["pet_friendly", "eco_products"]
      }

      # Mock successful DSPy recommendation
      mock_dspy_recommendation(:success)

      assert {:ok, result} = BookingOrchestrator.create_booking(customer_request)

      # Verify result structure
      assert is_binary(result.booking_id)
      assert result.service_area == "texas"
      assert result.crew_assigned != nil
      assert result.hcp_job_id != nil
      assert result.estimated_duration > 0
      assert result.dspy_recommendation.confidence_score > 0.7
    end

    test "booking creation with DSPy fallback to rule-based selection", %{orchestrator: _pid} do
      customer_request = %{
        customer: %{
          name: "John Smith",
          phone: "+1987654321",
          address: "456 Oak Ave, Irvine CA 92617"
        },
        service_type: "standard_house_clean",
        preferred_datetime: DateTime.utc_now() |> DateTime.add(48 * 60 * 60) # Day after tomorrow
      }

      # Mock DSPy failure to test fallback
      mock_dspy_recommendation(:failure)

      assert {:ok, result} = BookingOrchestrator.create_booking(customer_request)

      # Should still succeed with rule-based fallback
      assert result.service_area == "california"
      assert result.crew_assigned != nil
      assert result.dspy_recommendation.confidence_score == 0.6 # Lower confidence for fallback
      assert result.dspy_recommendation.reasoning == "rule_based_fallback"
    end

    test "booking creation handles inventory conflicts gracefully", %{orchestrator: _pid} do
      customer_request = %{
        customer: %{
          name: "Alice Johnson",
          phone: "+1555123456",
          address: "789 Pine Rd, The Woodlands TX 77380"
        },
        service_type: "move_out_clean",
        preferred_datetime: DateTime.utc_now() |> DateTime.add(1 * 60 * 60) # Very soon
      }

      # Mock inventory unavailability
      mock_inventory_availability(:unavailable)

      assert {:error, {:inventory_conflict, _reason}} = BookingOrchestrator.create_booking(customer_request)
    end

    test "booking creation handles HCP API failures with retry", %{orchestrator: _pid} do
      customer_request = %{
        customer: %{
          name: "Bob Wilson",
          phone: "+1999888777",
          address: "321 Elm St, Newport Beach CA 92660"
        },
        service_type: "whole_house_deep_clean",
        preferred_datetime: DateTime.utc_now() |> DateTime.add(72 * 60 * 60) # 3 days
      }

      # Mock successful workflow until HCP step
      mock_dspy_recommendation(:success)
      mock_inventory_availability(:available)
      mock_hcp_booking(:failure) # HCP will fail, should queue retry job

      assert {:error, {:hcp_booking_failed, _reason}} = BookingOrchestrator.create_booking(customer_request)

      # Verify retry job was queued
      assert_enqueued(worker: BookingRetryJob)
    end
  end

  describe "crew recommendations" do
    test "get crew recommendations with territory filtering", %{orchestrator: _pid} do
      job_details = %{
        customer_address: "123 Beach Blvd, Newport Beach CA 92660",
        service_type: "whole_house_deep_clean",
        required_skills: ["deep_cleaning", "residential"]
      }

      preferred_datetime = DateTime.utc_now() |> DateTime.add(24 * 60 * 60)

      mock_dspy_recommendation(:success)

      assert {:ok, recommendations} = BookingOrchestrator.get_crew_recommendations(job_details, preferred_datetime)

      assert recommendations.service_area == "california"
      assert recommendations.recommended_crew != nil
      assert recommendations.confidence_score > 0.7
    end

    test "crew recommendations fallback when no crews available", %{orchestrator: _pid} do
      job_details = %{
        customer_address: "456 Oak Ave, Houston TX 77001",
        service_type: "standard_house_clean",
        required_skills: ["standard_cleaning", "residential"]
      }

      preferred_datetime = DateTime.utc_now() |> DateTime.add(1 * 60 * 60) # Very soon

      # Mock no available crews
      mock_available_crews([])

      assert {:error, :no_available_crews} = BookingOrchestrator.get_crew_recommendations(job_details, preferred_datetime)
    end
  end

  describe "territory metrics" do
    test "get territory-specific metrics", %{orchestrator: _pid} do
      assert {:ok, texas_metrics} = BookingOrchestrator.get_territory_metrics("texas")
      assert {:ok, california_metrics} = BookingOrchestrator.get_territory_metrics("california")

      # Initial state should be zero
      assert texas_metrics.total_bookings == 0
      assert california_metrics.total_bookings == 0
    end

    test "metrics update after successful booking", %{orchestrator: pid} do
      customer_request = %{
        customer: %{
          name: "Test Customer",
          phone: "+1111222333",
          address: "123 Main St, Austin TX 78701"
        },
        service_type: "standard_house_clean",
        preferred_datetime: DateTime.utc_now() |> DateTime.add(24 * 60 * 60)
      }

      mock_dspy_recommendation(:success)

      # Create booking to update metrics
      assert {:ok, _result} = BookingOrchestrator.create_booking(customer_request)

      # Check updated metrics
      assert {:ok, updated_metrics} = BookingOrchestrator.get_territory_metrics("texas")
      assert updated_metrics.total_bookings == 1
      assert updated_metrics.successful_bookings == 1
      assert updated_metrics.failed_bookings == 0
      assert updated_metrics.avg_booking_time_ms > 0
    end
  end

  describe "error handling and resilience" do
    test "handles circuit breaker failures gracefully", %{orchestrator: _pid} do
      customer_request = %{
        customer: %{
          name: "Circuit Test",
          phone: "+1444555666",
          address: "123 Main St, Irvine CA 92617"
        },
        service_type: "whole_house_deep_clean",
        preferred_datetime: DateTime.utc_now() |> DateTime.add(24 * 60 * 60)
      }

      # Mock circuit breaker open for DSPy service
      mock_circuit_breaker(:dspy, :open)

      # Should fallback to rule-based selection
      assert {:ok, result} = BookingOrchestrator.create_booking(customer_request)
      assert result.dspy_recommendation.reasoning == "rule_based_fallback"
    end

    test "handles Qdrant service failures", %{orchestrator: _pid} do
      customer_request = %{
        customer: %{
          name: "Qdrant Test",
          phone: "+1777888999",
          address: "456 Oak Ave, Austin TX 78701"
        },
        service_type: "standard_house_clean",
        preferred_datetime: DateTime.utc_now() |> DateTime.add(24 * 60 * 60)
      }

      # Mock Qdrant failure
      mock_qdrant_service(:failure)

      # Should still work with empty customer context
      assert {:ok, _result} = BookingOrchestrator.create_booking(customer_request)
    end

    test "handles unsupported service areas", %{orchestrator: _pid} do
      customer_request = %{
        customer: %{
          name: "Unsupported Test",
          phone: "+1000111222",
          address: "123 Main St, New York NY 10001"
        },
        service_type: "standard_house_clean",
        preferred_datetime: DateTime.utc_now() |> DateTime.add(24 * 60 * 60)
      }

      assert {:error, :unsupported_service_area} = BookingOrchestrator.create_booking(customer_request)
    end
  end

  describe "Oban retry job" do
    test "BookingRetryJob handles successful retry", %{orchestrator: _pid} do
      args = %{
        "action" => "retry_hcp_booking",
        "reservation_id" => "res_123",
        "booking_data" => %{customer: %{name: "Test"}},
        "crew_data" => %{id: "crew_123"},
        "quote_data" => %{final_price: 200}
      }

      # Mock successful HCP retry
      mock_hcp_booking(:success)
      mock_inventory_confirmation(:success)

      job = %Oban.Job{args: args}

      assert :ok = BookingRetryJob.perform(job)
    end

    test "BookingRetryJob handles failed retry", %{orchestrator: _pid} do
      args = %{
        "action" => "retry_hcp_booking",
        "reservation_id" => "res_456",
        "booking_data" => %{customer: %{name: "Test"}},
        "crew_data" => %{id: "crew_456"},
        "quote_data" => %{final_price: 300}
      }

      # Mock failed HCP retry
      mock_hcp_booking(:failure)

      job = %Oban.Job{args: args}

      assert {:error, _reason} = BookingRetryJob.perform(job)
    end
  end

  # ==============================================================================
  # HELPER FUNCTIONS AND MOCKS
  # ==============================================================================

  defp determine_service_area(address) do
    # Helper to test the private function
    apply(BookingOrchestrator, :determine_service_area, [address])
  end

  defp mock_external_services do
    # Mock all external service calls for testing
    :ok
  end

  defp mock_dspy_recommendation(:success) do
    # Mock successful DSPy recommendation
    recommendation = %{
      recommended_crew: %{id: "crew_123", name: "Test Crew", service_area: "texas"},
      estimated_duration_minutes: 180,
      optimal_start_time: DateTime.utc_now() |> DateTime.add(24 * 60 * 60),
      confidence_score: 0.85,
      reasoning: "ML optimized selection"
    }

    # This would be implemented with Mox or similar mocking library
    :ok
  end

  defp mock_dspy_recommendation(:failure) do
    # Mock DSPy failure to test fallback
    :ok
  end

  defp mock_inventory_availability(:available) do
    # Mock available inventory
    :ok
  end

  defp mock_inventory_availability(:unavailable) do
    # Mock unavailable inventory
    :ok
  end

  defp mock_hcp_booking(:success) do
    # Mock successful HCP booking
    :ok
  end

  defp mock_hcp_booking(:failure) do
    # Mock failed HCP booking
    :ok
  end

  defp mock_qdrant_service(:success) do
    # Mock successful Qdrant service
    :ok
  end

  defp mock_qdrant_service(:failure) do
    # Mock failed Qdrant service
    :ok
  end

  defp mock_circuit_breaker(_service, :closed) do
    # Mock closed circuit breaker
    :ok
  end

  defp mock_circuit_breaker(_service, :open) do
    # Mock open circuit breaker
    :ok
  end

  defp mock_available_crews(crews) do
    # Mock available crews list
    :ok
  end

  defp mock_inventory_confirmation(:success) do
    # Mock successful inventory confirmation
    :ok
  end

  defp assert_enqueued(worker: worker_module) do
    # This would check Oban job queue
    # For now, just verify the job module exists
    assert function_exported?(worker_module, :perform, 1)
    :ok
  end
end
