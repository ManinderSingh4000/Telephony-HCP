# Simple test script for RoutePerformance functionality
# This runs without any application dependencies

defmodule RoutePerformanceTest do
  def test_duration_accuracy do
    IO.puts("Testing duration accuracy calculations...")

    # Test perfect estimate
    performance = %{
      estimated_duration_minutes: 120,
      actual_duration_minutes: 120
    }

    accuracy = calculate_duration_accuracy(performance)
    IO.puts("Perfect estimate accuracy: #{accuracy}")
    assert accuracy == 1.0, "Perfect estimate should have 100% accuracy"

    # Test 50% overestimate
    performance = %{
      estimated_duration_minutes: 120,
      actual_duration_minutes: 180
    }

    accuracy = calculate_duration_accuracy(performance)
    IO.puts("50% overestimate accuracy: #{accuracy}")
    assert accuracy == 0.5, "50% overestimate should have 50% accuracy"

    # Test 50% underestimate
    performance = %{
      estimated_duration_minutes: 120,
      actual_duration_minutes: 60
    }

    accuracy = calculate_duration_accuracy(performance)
    IO.puts("50% underestimate accuracy: #{accuracy}")
    assert accuracy == 0.5, "50% underestimate should have 50% accuracy"

    IO.puts("Duration accuracy tests passed!")
  end

  def test_travel_accuracy do
    IO.puts("Testing travel accuracy calculations...")

    # Test perfect estimate
    performance = %{
      estimated_travel_time_minutes: 30,
      actual_travel_time_minutes: 30
    }

    accuracy = calculate_travel_accuracy(performance)
    IO.puts("Perfect travel estimate accuracy: #{accuracy}")
    assert accuracy == 1.0, "Perfect travel estimate should have 100% accuracy"

    # Test 100% overestimate
    performance = %{
      estimated_travel_time_minutes: 30,
      actual_travel_time_minutes: 60
    }

    accuracy = calculate_travel_accuracy(performance)
    IO.puts("100% travel overestimate accuracy: #{accuracy}")
    assert accuracy == 0.0, "100% travel overestimate should have 0% accuracy"

    IO.puts("Travel accuracy tests passed!")
  end

  def test_combined_accuracy do
    IO.puts("Testing combined accuracy calculations...")

    performance = %{
      estimated_duration_minutes: 120,
      actual_duration_minutes: 120,
      estimated_travel_time_minutes: 30,
      actual_travel_time_minutes: 30
    }

    combined_accuracy = calculate_combined_accuracy(performance)
    IO.puts("Perfect combined accuracy: #{combined_accuracy}")
    assert combined_accuracy == 1.0, "Perfect estimates should have 100% combined accuracy"

    IO.puts("Combined accuracy tests passed!")
  end

  def test_efficiency_score do
    IO.puts("Testing efficiency score calculations...")

    performance = %{
      estimated_duration_minutes: 120,
      actual_duration_minutes: 120,
      estimated_travel_time_minutes: 30,
      actual_travel_time_minutes: 30,
      total_jobs: 5,
      completed_jobs: 5
    }

    efficiency_score = calculate_efficiency_score(performance)
    IO.puts("Perfect efficiency score: #{efficiency_score}")
    assert efficiency_score == 1.0, "Perfect performance should have 100% efficiency score"

    # Test with incomplete jobs
    performance = %{
      estimated_duration_minutes: 120,
      actual_duration_minutes: 120,
      estimated_travel_time_minutes: 30,
      actual_travel_time_minutes: 30,
      total_jobs: 5,
      completed_jobs: 4
    }

    efficiency_score = calculate_efficiency_score(performance)
    IO.puts("80% completion efficiency score: #{efficiency_score}")
    assert efficiency_score == 0.9, "80% completion should have 90% efficiency score"

    IO.puts("Efficiency score tests passed!")
  end

  # Helper functions that mirror the RoutePerformance module logic
  defp calculate_duration_accuracy(performance) do
    if performance.estimated_duration_minutes > 0 do
      estimated = performance.estimated_duration_minutes
      actual = performance.actual_duration_minutes

      accuracy = 1.0 - abs(estimated - actual) / estimated
      max(0.0, min(1.0, accuracy))
    else
      0.5
    end
  end

  defp calculate_travel_accuracy(performance) do
    if performance.estimated_travel_time_minutes > 0 do
      estimated = performance.estimated_travel_time_minutes
      actual = performance.actual_travel_time_minutes

      accuracy = 1.0 - abs(estimated - actual) / estimated
      max(0.0, min(1.0, accuracy))
    else
      0.5
    end
  end

  defp calculate_combined_accuracy(performance) do
    duration_accuracy = calculate_duration_accuracy(performance)
    travel_accuracy = calculate_travel_accuracy(performance)

    (duration_accuracy + travel_accuracy) / 2
  end

  defp calculate_efficiency_score(performance) do
    combined_accuracy = calculate_combined_accuracy(performance)
    completion_rate = performance.completed_jobs / performance.total_jobs

    (combined_accuracy + completion_rate) / 2
  end

  defp assert(condition, message) do
    if condition do
      :ok
    else
      IO.puts("ASSERTION FAILED: #{message}")
      exit(1)
    end
  end
end

# Run all tests
IO.puts("Starting RoutePerformance tests...")
IO.puts("================================")

RoutePerformanceTest.test_duration_accuracy()
IO.puts("")

RoutePerformanceTest.test_travel_accuracy()
IO.puts("")

RoutePerformanceTest.test_combined_accuracy()
IO.puts("")

RoutePerformanceTest.test_efficiency_score()
IO.puts("")

IO.puts("================================")
IO.puts("All RoutePerformance tests passed! ✅")
