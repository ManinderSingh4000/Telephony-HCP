defmodule RouteOptimizationTest do
  use ExUnit.Case
  use ExUnit.Case, async: true

  alias RouteOptimization.{
    DailyRoute,
    RouteOptimizationResult,
    RoutePerformance,
    Repo
  }

  @moduletag :route_optimization

  describe "DailyRoute" do
    test "creates valid daily route" do
      attrs = %{
        service_area: "texas",
        crew_id: "crew_123",
        service_date: ~D[2025-10-01],
        total_jobs: 4,
        total_travel_time_minutes: 120,
        total_service_time_minutes: 480,
        optimization_score: Decimal.new("0.85"),
        route_data: %{
          "stops" => ["job1", "job2", "job3", "job4"],
          "total_distance_miles" => 45.2
        },
        metadata: %{"notes" => "Optimized route"}
      }

      changeset = DailyRoute.changeset(%DailyRoute{}, attrs)
      assert changeset.valid?
    end

    test "validates required fields" do
      changeset = DailyRoute.changeset(%DailyRoute{}, %{})
      refute changeset.valid?

      assert "can't be blank" in errors_on(changeset).service_area
      assert "can't be blank" in errors_on(changeset).crew_id
      assert "can't be blank" in errors_on(changeset).service_date
    end

    test "validates service area inclusion" do
      attrs = %{
        service_area: "invalid",
        crew_id: "crew_123",
        service_date: ~D[2025-10-01],
        total_jobs: 4
      }

      changeset = DailyRoute.changeset(%DailyRoute{}, attrs)
      refute changeset.valid?
      assert "is invalid" in errors_on(changeset).service_area
    end

    test "calculates efficiency metrics" do
      daily_route = %DailyRoute{
        total_travel_time_minutes: 120,
        total_service_time_minutes: 480,
        total_jobs: 4
      }

      assert DailyRoute.calculate_efficiency(daily_route) == Decimal.new("0.8")
      assert DailyRoute.average_travel_time_per_job(daily_route) == 30
      assert DailyRoute.average_service_time_per_job(daily_route) == 120
    end
  end

  describe "RouteOptimizationResult" do
    test "creates valid optimization result" do
      attrs = %{
        service_area: "california",
        optimization_date: ~D[2025-10-01],
        crews_optimized: 9,
        successful_optimizations: 8,
        failed_optimizations: 1,
        processing_time_seconds: 45,
        efficiency_improvement: Decimal.new("0.15"),
        total_travel_time_saved_minutes: 180,
        optimization_results: %{
          "total_routes" => 9,
          "successful_routes" => 8,
          "failed_routes" => 1
        }
      }

      changeset = RouteOptimizationResult.changeset(%RouteOptimizationResult{}, attrs)
      assert changeset.valid?
    end

    test "calculates success rate" do
      result = %RouteOptimizationResult{
        crews_optimized: 9,
        successful_optimizations: 8
      }

      assert RouteOptimizationResult.calculate_success_rate(result) == Decimal.new("0.889")
    end

    test "calculates average efficiency improvement" do
      results = [
        %RouteOptimizationResult{efficiency_improvement: Decimal.new("0.15")},
        %RouteOptimizationResult{efficiency_improvement: Decimal.new("0.20")},
        %RouteOptimizationResult{efficiency_improvement: Decimal.new("0.10")}
      ]

      avg = RouteOptimizationResult.average_efficiency_improvement(results)
      assert Decimal.compare(avg, Decimal.new("0.15")) == :eq
    end

    test "calculates total travel time saved" do
      results = [
        %RouteOptimizationResult{total_travel_time_saved_minutes: 180},
        %RouteOptimizationResult{total_travel_time_saved_minutes: 120},
        %RouteOptimizationResult{total_travel_time_saved_minutes: 90}
      ]

      assert RouteOptimizationResult.total_travel_time_saved(results) == 390
    end
  end

  describe "RoutePerformance" do
    test "creates valid performance record" do
      attrs = %{
        crew_id: "crew_123",
        service_date: ~D[2025-10-01],
        service_area: "texas",
        actual_duration_minutes: 480,
        estimated_duration_minutes: 450,
        actual_travel_time_minutes: 120,
        estimated_travel_time_minutes: 100,
        accuracy_score: Decimal.new("0.85"),
        recorded_at: DateTime.utc_now()
      }

      changeset = RoutePerformance.changeset(%RoutePerformance{}, attrs)
      assert changeset.valid?
    end

    test "validates accuracy score range" do
      attrs = %{
        crew_id: "crew_123",
        service_date: ~D[2025-10-01],
        service_area: "texas",
        actual_duration_minutes: 480,
        estimated_duration_minutes: 450,
        accuracy_score: Decimal.new("1.5"), # Invalid: > 1.0
        recorded_at: DateTime.utc_now()
      }

      changeset = RoutePerformance.changeset(%RoutePerformance{}, attrs)
      refute changeset.valid?
      assert "must be less than or equal to 1.0" in errors_on(changeset).accuracy_score
    end

    test "calculates duration accuracy" do
      performance = %RoutePerformance{
        actual_duration_minutes: 480,
        estimated_duration_minutes: 450
      }

      accuracy = RoutePerformance.calculate_duration_accuracy(performance)
      assert_in_delta accuracy, 0.933, 0.001
    end

    test "calculates travel accuracy" do
      performance = %RoutePerformance{
        actual_travel_time_minutes: 120,
        estimated_travel_time_minutes: 100
      }

      accuracy = RoutePerformance.calculate_travel_accuracy(performance)
      assert_in_delta accuracy, 0.8, 0.001
    end
  end

  describe "Repo" do
    test "query_with_territory filters by service area" do
      query = from r in RouteOptimizationResult,
        where: r.optimization_date >= ~D[2025-10-01]

      filtered_query = Repo.query_with_territory(query, "texas")

      # Verify the query contains the territory filter
      query_string = inspect(filtered_query)
      assert query_string =~ "service_area"
      assert query_string =~ "texas"
    end

    test "recent_by_territory filters by territory and date" do
      query = Repo.recent_by_territory(RouteOptimizationResult, "california", 7)

      query_string = inspect(query)
      assert query_string =~ "service_area"
      assert query_string =~ "california"
      assert query_string =~ "inserted_at"
    end
  end

  # Helper function to get errors from changeset
  defp errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      Regex.replace(~r"%{(\w+)}", message, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end
end
