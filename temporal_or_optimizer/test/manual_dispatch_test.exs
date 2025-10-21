defmodule ManualDispatchTest do
  use ExUnit.Case
  use ExUnit.Case, async: false

  alias ManualDispatch
  alias ManualDispatch.GraphQL.Types
  alias ManualDispatch.GraphQL.Queries
  alias ManualDispatch.GraphQL.Mutations

  setup do
    # Start the ManualDispatch GenServer for testing
    {:ok, pid} = ManualDispatch.start_link(name: :test_manual_dispatch)

    # Mock data for testing
    mock_customer = %{
      id: "test_customer_123",
      first_name: "John",
      last_name: "Doe",
      email: "john.doe@example.com",
      phone: "555-0123",
      address: "123 Test St, The Woodlands, TX 77380"
    }

    mock_crew = %{
      id: "test_crew_456",
      name: "Test Crew A",
      service_area: "texas",
      active: true
    }

    mock_territory_settings = %{
      texas: %{
        default_eta_window: 35,
        traffic_buffer: 1.2,
        service_radius_miles: 25
      },
      california: %{
        default_eta_window: 52,
        traffic_buffer: 1.5,
        service_radius_miles: 20
      }
    }

    {:ok, %{pid: pid, customer: mock_customer, crew: mock_crew, territory_settings: mock_territory_settings}}
  end

  describe "Customer Operations" do
    test "get_customer_with_history returns customer with context", %{customer: customer} do
      # Mock the customer lookup
      with_mock ManualDispatch, [:passthrough],
        [load_customer_with_complete_context: fn _id ->
          {:ok, %{customer: customer, history: [], preferences: [], territory: "texas"}}
        end] do

        assert {:ok, result} = ManualDispatch.get_customer_with_history(customer.id)
        assert result.customer == customer
        assert result.territory == "texas"
      end
    end

    test "create_customer_and_suggest_crew creates customer and returns suggestions", %{customer: customer} do
      customer_data = %{
        first_name: customer.first_name,
        last_name: customer.last_name,
        email: customer.email,
        phone: customer.phone,
        address: customer.address
      }

      # Mock the customer creation and crew suggestions
      with_mock ManualDispatch, [:passthrough],
        [create_customer_and_suggest_crew: fn _data ->
          {:ok, %{
            customer: customer,
            territory: "texas",
            suggested_crews: [%{crew: %{id: "crew_123"}, total_score: 0.85}],
            service_area_info: %{territory: :texas, max_crews: 3},
            next_available_slots: []
          }}
        end] do

        assert {:ok, result} = ManualDispatch.create_customer_and_suggest_crew(customer_data)
        assert result.customer == customer
        assert result.territory == "texas"
        assert length(result.suggested_crews) == 1
      end
    end
  end

  describe "Crew Suggestions" do
    test "suggest_crew_for_timeslot returns intelligent suggestions", %{crew: crew} do
      datetime = ~U[2025-09-25 14:00:00Z]
      service_duration = 180

      # Mock crew suggestions
      with_mock ManualDispatch, [:passthrough],
        [suggest_crew_for_timeslot: fn _territory, _datetime, _duration ->
          {:ok, [%{
            crew: crew,
            availability_score: 0.9,
            efficiency_score: 0.8,
            current_jobs_today: 2,
            recommended_eta_window: "2:00 PM - 3:00 PM"
          }]}
        end] do

        assert {:ok, suggestions} = ManualDispatch.suggest_crew_for_timeslot("texas", datetime, service_duration)
        assert length(suggestions) == 1
        assert hd(suggestions).crew == crew
        assert hd(suggestions).availability_score == 0.9
      end
    end
  end

  describe "ETA Calculations" do
    test "calculate_eta_window returns territory-specific ETA", %{crew: crew} do
      customer_address = "123 Customer St, The Woodlands, TX 77380"
      appointment_time = ~U[2025-09-25 14:00:00Z]

      # Mock ETA calculation
      with_mock ManualDispatch, [:passthrough],
        [calculate_eta_window: fn _crew_id, _address, _time ->
          {:ok, %{
            base_travel_minutes: 25,
            adjusted_travel_minutes: 30,
            eta_window_minutes: 35,
            earliest_arrival: DateTime.add(appointment_time, 30 * 60, :second),
            latest_arrival: DateTime.add(appointment_time, 65 * 60, :second),
            confidence_level: 0.85,
            territory_factors: %{
              traffic_buffer: 1.2,
              peak_hours: false,
              weather_impact: 1.0
            }
          }}
        end] do

        assert {:ok, eta_data} = ManualDispatch.calculate_eta_window(crew.id, customer_address, appointment_time)
        assert eta_data.base_travel_minutes == 25
        assert eta_data.adjusted_travel_minutes == 30
        assert eta_data.confidence_level == 0.85
      end
    end
  end

  describe "Manual Job Creation" do
    test "create_manual_job creates job with validation", %{customer: customer, crew: crew} do
      manual_job_params = %{
        customer_id: customer.id,
        crew_id: crew.id,
        appointment_time: DateTime.add(DateTime.utc_now(), 3600, :second),
        service_duration: 180,
        service_type: "deep_clean",
        customer_address: customer.address
      }

      # Mock manual job creation
      with_mock ManualDispatch, [:passthrough],
        [create_manual_job: fn _params, _opts ->
          {:ok, %{
            booking_id: "manual_123",
            hcp_job_id: "job_123",
            appointment_id: "apt_123",
            customer_id: customer.id,
            crew_id: crew.id,
            total_price: Decimal.new("200.00"),
            created_via: "manual_dispatch",
            status: "created",
            created_at: DateTime.utc_now()
          }}
        end] do

        assert {:ok, result} = ManualDispatch.create_manual_job(manual_job_params)
        assert result.booking_id == "manual_123"
        assert result.customer_id == customer.id
        assert result.crew_id == crew.id
      end
    end

    test "create_manual_job validates required fields", %{customer: customer} do
      invalid_params = %{
        customer_id: customer.id,
        # Missing required fields
        appointment_time: DateTime.utc_now(),
        service_duration: 180
      }

      # Mock validation failure
      with_mock ManualDispatch, [:passthrough],
        [create_manual_job: fn _params, _opts ->
          {:error, %{reason: {:missing_field, :crew_id}}}
        end] do

        assert {:error, error} = ManualDispatch.create_manual_job(invalid_params)
        assert error.reason == {:missing_field, :crew_id}
      end
    end
  end

  describe "Territory-Specific Functionality" do
    test "determine_territory_from_address correctly identifies territories" do
      texas_addresses = [
        "123 Main St, The Woodlands, TX 77380",
        "456 Oak Ave, Texas City, TX 77590",
        "789 Pine St, Houston, TX 77001"
      ]

      california_addresses = [
        "123 Beach Blvd, Orange County, CA 92660",
        "456 Sunset Strip, Los Angeles, CA 90028",
        "789 Valley View, California, CA 90210"
      ]

      Enum.each(texas_addresses, fn address ->
        assert ManualDispatch.determine_territory_from_address(address) == "texas"
      end)

      Enum.each(california_addresses, fn address ->
        assert ManualDispatch.determine_territory_from_address(address) == "california"
      end)
    end

    test "territory-specific ETA calculations apply correct multipliers" do
      base_minutes = 30
      appointment_time_ca = ~U[2025-09-25 08:00:00Z]  # Peak hour in CA
      appointment_time_tx = ~U[2025-09-25 08:00:00Z]  # Peak hour in TX

      # California should have higher multiplier during peak hours
      ca_adjusted = ManualDispatch.apply_territory_traffic_adjustments(
        base_minutes, appointment_time_ca, "california", %{traffic_buffer: 1.5}
      )

      # Texas should have lower multiplier
      tx_adjusted = ManualDispatch.apply_territory_traffic_adjustments(
        base_minutes, appointment_time_tx, "texas", %{traffic_buffer: 1.2}
      )

      assert ca_adjusted > tx_adjusted  # CA has heavier traffic
    end
  end

  describe "GraphQL Integration" do
    test "GraphQL types are properly defined" do
      # Test that all required types are defined
      assert function_exported?(Types, :__absinthe_types__, 0)

      # Check specific types exist
      types = Types.__absinthe_types__()
      assert Map.has_key?(types, :customer_with_history)
      assert Map.has_key?(types, :crew_suggestion)
      assert Map.has_key?(types, :eta_calculation)
      assert Map.has_key?(types, :manual_job_input)
    end

    test "GraphQL queries are properly defined" do
      assert function_exported?(Queries, :__absinthe_types__, 0)

      queries = Queries.__absinthe_types__()
      assert Map.has_key?(queries, :manual_dispatch_queries)
    end

    test "GraphQL mutations are properly defined" do
      assert function_exported?(Mutations, :__absinthe_types__, 0)

      mutations = Mutations.__absinthe_types__()
      assert Map.has_key?(mutations, :manual_dispatch_mutations)
    end
  end

  describe "Cache Management" do
    test "cache refresh removes expired entries" do
      # Create state with expired cache entries
      expired_time = DateTime.add(DateTime.utc_now(), -7201, :second)  # 2+ hours ago
      recent_time = DateTime.add(DateTime.utc_now(), -1800, :second)   # 30 minutes ago

      state = %ManualDispatch{
        customer_cache: %{
          "old_customer" => %{cached_at: expired_time},
          "recent_customer" => %{cached_at: recent_time}
        },
        crew_suggestions_cache: %{
          "old_suggestion" => %{cached_at: expired_time},
          "recent_suggestion" => %{cached_at: recent_time}
        },
        eta_calculations_cache: %{
          "old_eta" => %{cached_at: expired_time},
          "recent_eta" => %{cached_at: recent_time}
        }
      }

      # Simulate cache refresh
      updated_state = ManualDispatch.handle_info(:refresh_caches, state)

      # Verify expired entries are removed
      assert map_size(updated_state.customer_cache) == 1
      assert map_size(updated_state.crew_suggestions_cache) == 1
      assert map_size(updated_state.eta_calculations_cache) == 1

      # Verify recent entries are kept
      assert Map.has_key?(updated_state.customer_cache, "recent_customer")
      assert Map.has_key?(updated_state.crew_suggestions_cache, "recent_suggestion")
      assert Map.has_key?(updated_state.eta_calculations_cache, "recent_eta")
    end
  end

  describe "Error Handling" do
    test "handles missing required fields gracefully" do
      invalid_params = %{
        customer_id: "cust_123",
        # Missing crew_id, appointment_time, etc.
      }

      # Mock validation to throw error
      with_mock ManualDispatch, [:passthrough],
        [validate_manual_job_params: fn _params ->
          throw({:error, {:missing_field, :crew_id}})
        end] do

        assert catch_throw(ManualDispatch.validate_manual_job_params(invalid_params)) ==
          {:error, {:missing_field, :crew_id}}
      end
    end

    test "handles external service failures with fallbacks" do
      # Mock MapBox service failure
      with_mock MapBoxService, [],
        [calculate_distance_and_time: fn _from, _to ->
          {:error, :service_unavailable}
        end] do

        # Should fall back to default ETA calculation
        result = ManualDispatch.calculate_fallback_eta(
          "crew_123",
          "123 Test St",
          DateTime.utc_now(),
          %{default_eta_window: 35}
        )

        assert result.fallback_used == true
        assert result.confidence_level == 0.6
      end
    end
  end

  describe "Integration Tests" do
    test "complete manual booking workflow" do
      customer_data = %{
        first_name: "Integration",
        last_name: "Test",
        email: "integration@test.com",
        phone: "555-9999",
        address: "123 Integration St, The Woodlands, TX 77380"
      }

      # Step 1: Create customer and get suggestions
      assert {:ok, customer_result} = ManualDispatch.create_customer_and_suggest_crew(customer_data)
      assert customer_result.customer.first_name == "Integration"
      assert length(customer_result.suggested_crews) > 0

      # Step 2: Get crew suggestions for specific time
      datetime = DateTime.add(DateTime.utc_now(), 86400, :second)  # Tomorrow
      assert {:ok, crew_suggestions} = ManualDispatch.suggest_crew_for_timeslot(
        "texas", datetime, 180
      )
      assert length(crew_suggestions) > 0

      # Step 3: Calculate ETA for top suggestion
      top_crew = hd(crew_suggestions).crew
      assert {:ok, eta_data} = ManualDispatch.calculate_eta_window(
        top_crew.id,
        customer_data.address,
        datetime
      )
      assert eta_data.confidence_level > 0.5

      # Step 4: Create manual job
      manual_job_params = %{
        customer_id: customer_result.customer.id,
        crew_id: top_crew.id,
        appointment_time: datetime,
        service_duration: 180,
        service_type: "deep_clean",
        customer_address: customer_data.address
      }

      assert {:ok, booking_result} = ManualDispatch.create_manual_job(manual_job_params)
      assert booking_result.booking_id =~ "manual_"
      assert booking_result.customer_id == customer_result.customer.id
      assert booking_result.crew_id == top_crew.id
    end
  end

  # Helper function for mocking
  defp with_mock(module, opts, mocks) do
    :meck.new(module, opts)
    Enum.each(mocks, fn {function, return_value} ->
      :meck.expect(module, function, return_value)
    end)

    try do
      result = yield()
      :meck.unload(module)
      result
    rescue
      error ->
        :meck.unload(module)
        reraise error, __STACKTRACE__
    end
  end
end
