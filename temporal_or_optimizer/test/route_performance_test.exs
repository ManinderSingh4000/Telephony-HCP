defmodule RouteOptimization.RoutePerformanceTest do
  use ExUnit.Case
  alias RouteOptimization.RoutePerformance

  describe "RoutePerformance calculations" do
    test "calculate_duration_accuracy with perfect estimate" do
      performance = %RoutePerformance{
        estimated_duration_minutes: 120,
        actual_duration_minutes: 120
      }

      accuracy = RoutePerformance.calculate_duration_accuracy(performance)
      assert accuracy == 1.0
    end

    test "calculate_duration_accuracy with 50% overestimate" do
      performance = %RoutePerformance{
        estimated_duration_minutes: 120,
        actual_duration_minutes: 180
      }

      accuracy = RoutePerformance.calculate_duration_accuracy(performance)
      assert accuracy == 0.5
    end

    test "calculate_duration_accuracy with 50% underestimate" do
      performance = %RoutePerformance{
        estimated_duration_minutes: 120,
        actual_duration_minutes: 60
      }

      accuracy = RoutePerformance.calculate_duration_accuracy(performance)
      assert accuracy == 0.5
    end

    test "calculate_duration_accuracy with zero estimate" do
      performance = %RoutePerformance{
        estimated_duration_minutes: 0,
        actual_duration_minutes: 120
      }

      accuracy = RoutePerformance.calculate_duration_accuracy(performance)
      assert accuracy == 0.5
    end

    test "calculate_travel_accuracy with perfect estimate" do
      performance = %RoutePerformance{
        estimated_travel_time_minutes: 30,
        actual_travel_time_minutes: 30
      }

      accuracy = RoutePerformance.calculate_travel_accuracy(performance)
      assert accuracy == 1.0
    end

    test "calculate_travel_accuracy with 100% overestimate" do
      performance = %RoutePerformance{
        estimated_travel_time_minutes: 30,
        actual_travel_time_minutes: 60
      }

      accuracy = RoutePerformance.calculate_travel_accuracy(performance)
      assert accuracy == 0.0
    end
  end

  describe "RoutePerformance queries" do
    test "recent_by_service_area builds correct query" do
      query = RoutePerformance.recent_by_service_area("california", 30)

      # Verify the query structure
      assert %Ecto.Query{} = query
      assert query.from.source == {"route_performances", RoutePerformance}
    end

    test "by_crew builds correct query" do
      query = RoutePerformance.by_crew("crew_123", 90)

      # Verify the query structure
      assert %Ecto.Query{} = query
      assert query.from.source == {"route_performances", RoutePerformance}
    end

    test "by_date_range builds correct query" do
      start_date = ~D[2025-01-01]
      end_date = ~D[2025-01-31]

      query = RoutePerformance.by_date_range(start_date, end_date)

      # Verify the query structure
      assert %Ecto.Query{} = query
      assert query.from.source == {"route_performances", RoutePerformance}
    end

    test "average_accuracy_score builds correct query" do
      query = RoutePerformance.average_accuracy_score("crew_123", 30)

      # Verify the query structure
      assert %Ecto.Query{} = query
      assert query.from.source == {"route_performances", RoutePerformance}
      assert query.select.expr == {{:., [], [{:&, [], [0]}, :accuracy_score]}, [], []}
    end

    test "average_accuracy_by_service_area builds correct query" do
      query = RoutePerformance.average_accuracy_by_service_area("california", 30)

      # Verify the query structure
      assert %Ecto.Query{} = query
      assert query.from.source == {"route_performances", RoutePerformance}
      assert query.select.expr == {{:., [], [{:&, [], [0]}, :accuracy_score]}, [], []}
    end

    test "get_performance_trends builds correct query" do
      query = RoutePerformance.get_performance_trends("california", 30)

      # Verify the query structure
      assert %Ecto.Query{} = query
      assert query.from.source == {"route_performances", RoutePerformance}
      assert query.group_bys != []
      assert query.select.expr == {:%, [], [__MODULE__: nil, service_date: {:&, [], [0]}, avg_accuracy: {{:., [], [nil, :avg]}, [], [{{:., [], [{:&, [], [0]}, :accuracy_score]}, [], []}]}, total_jobs: {{:., [], [nil, :count]}, [], [{{:., [], [{:&, [], [0]}, :id]}, [], []}]}]}
    end
  end
end
