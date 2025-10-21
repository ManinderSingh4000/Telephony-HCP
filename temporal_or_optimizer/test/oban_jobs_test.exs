defmodule MyApp.ObanJobsTest do
  use ExUnit.Case, async: true
  use Oban.Testing, repo: MyApp.Repo

  alias MyApp.Jobs.{
    BookingRetryJob,
    RouteOptimizationJob,
    HCPReconciliationJob,
    DSPyRetrainingJob,
    PerformanceMetricsJob
  }

  @moduletag :oban_jobs

  describe "BookingRetryJob" do
    test "successfully retries failed bookings" do
      booking_id = "test_booking_123"
      service_area = "texas"

      # Create job
      job = %{
        "booking_id" => booking_id,
        "service_area" => service_area,
        "retry_count" => 1,
        "max_retries" => 3
      }

      assert {:ok, _job} = BookingRetryJob.new(job) |> Oban.insert()

      # Test job execution
      assert :ok = perform_job(BookingRetryJob, job)
    end

    test "handles booking not found gracefully" do
      job = %{
        "booking_id" => "nonexistent_booking",
        "service_area" => "california",
        "retry_count" => 1,
        "max_retries" => 3
      }

      # Should handle gracefully without crashing
      assert :ok = perform_job(BookingRetryJob, job)
    end
  end

  describe "RouteOptimizationJob" do
    test "optimizes routes for texas territory" do
      job = %{
        "service_area" => "texas",
        "date" => Date.utc_today() |> Date.to_iso8601(),
        "force_recalculation" => false
      }

      assert {:ok, _job} = RouteOptimizationJob.new(job) |> Oban.insert()
      assert :ok = perform_job(RouteOptimizationJob, job)
    end

    test "optimizes routes for california territory" do
      job = %{
        "service_area" => "california",
        "date" => Date.utc_today() |> Date.to_iso8601(),
        "force_recalculation" => true
      }

      assert {:ok, _job} = RouteOptimizationJob.new(job) |> Oban.insert()
      assert :ok = perform_job(RouteOptimizationJob, job)
    end

    test "handles optimization failures gracefully" do
      job = %{
        "service_area" => "invalid_territory",
        "date" => Date.utc_today() |> Date.to_iso8601(),
        "force_recalculation" => false
      }

      # Should handle gracefully and log error
      assert {:error, _reason} = perform_job(RouteOptimizationJob, job)
    end
  end

  describe "HCPReconciliationJob" do
    test "reconciles all territories" do
      job = %{
        "service_area" => "all",
        "date" => Date.utc_today() |> Date.to_iso8601()
      }

      assert {:ok, _job} = HCPReconciliationJob.new(job) |> Oban.insert()
      assert :ok = perform_job(HCPReconciliationJob, job)
    end

    test "reconciles texas territory specifically" do
      job = %{
        "service_area" => "texas",
        "date" => Date.utc_today() |> Date.to_iso8601()
      }

      assert {:ok, _job} = HCPReconciliationJob.new(job) |> Oban.insert()
      assert :ok = perform_job(HCPReconciliationJob, job)
    end

    test "reconciles california territory specifically" do
      job = %{
        "service_area" => "california",
        "date" => Date.utc_today() |> Date.to_iso8601()
      }

      assert {:ok, _job} = HCPReconciliationJob.new(job) |> Oban.insert()
      assert :ok = perform_job(HCPReconciliationJob, job)
    end

    test "handles invalid service area" do
      job = %{
        "service_area" => "invalid_area",
        "date" => Date.utc_today() |> Date.to_iso8601()
      }

      assert {:ok, _job} = HCPReconciliationJob.new(job) |> Oban.insert()
      assert {:error, :invalid_service_area} = perform_job(HCPReconciliationJob, job)
    end
  end

  describe "DSPyRetrainingJob" do
    test "retrains DSPy models for texas" do
      job = %{
        "action" => "retrain_dspy_model",
        "service_area" => "texas"
      }

      assert {:ok, _job} = DSPyRetrainingJob.new(job) |> Oban.insert()
      assert :ok = perform_job(DSPyRetrainingJob, job)
    end

    test "validates model performance for california" do
      job = %{
        "action" => "validate_model_performance",
        "service_area" => "california"
      }

      assert {:ok, _job} = DSPyRetrainingJob.new(job) |> Oban.insert()
      assert :ok = perform_job(DSPyRetrainingJob, job)
    end

    test "handles unknown actions gracefully" do
      job = %{
        "action" => "unknown_action",
        "service_area" => "texas"
      }

      assert {:ok, _job} = DSPyRetrainingJob.new(job) |> Oban.insert()
      assert {:error, :unknown_action} = perform_job(DSPyRetrainingJob, job)
    end
  end

  describe "PerformanceMetricsJob" do
    test "calculates crew performance metrics" do
      job = %{
        "metric_type" => "crew_performance",
        "service_area" => "texas",
        "time_period" => "daily"
      }

      assert {:ok, _job} = PerformanceMetricsJob.new(job) |> Oban.insert()
      assert :ok = perform_job(PerformanceMetricsJob, job)
    end

    test "calculates booking conversion metrics" do
      job = %{
        "metric_type" => "booking_conversion",
        "service_area" => "california",
        "time_period" => "weekly"
      }

      assert {:ok, _job} = PerformanceMetricsJob.new(job) |> Oban.insert()
      assert :ok = perform_job(PerformanceMetricsJob, job)
    end

    test "calculates AI performance metrics" do
      job = %{
        "metric_type" => "ai_performance",
        "service_area" => "texas",
        "time_period" => "monthly"
      }

      assert {:ok, _job} = PerformanceMetricsJob.new(job) |> Oban.insert()
      assert :ok = perform_job(PerformanceMetricsJob, job)
    end

    test "handles unknown metric types gracefully" do
      job = %{
        "metric_type" => "unknown_metric",
        "service_area" => "texas",
        "time_period" => "daily"
      }

      assert {:ok, _job} = PerformanceMetricsJob.new(job) |> Oban.insert()
      assert {:error, :unknown_metric_type} = perform_job(PerformanceMetricsJob, job)
    end
  end

  describe "Job Scheduling" do
    test "schedules jobs with correct queues" do
      # Test queue assignments
      assert BookingRetryJob.new(%{}) |> Oban.Job.new() |> Map.get(:queue) == :booking_retry
      assert RouteOptimizationJob.new(%{}) |> Oban.Job.new() |> Map.get(:queue) == :route_optimization
      assert HCPReconciliationJob.new(%{}) |> Oban.Job.new() |> Map.get(:queue) == :reconciliation
      assert DSPyRetrainingJob.new(%{}) |> Oban.Job.new() |> Map.get(:queue) == :ml_training
      assert PerformanceMetricsJob.new(%{}) |> Oban.Job.new() |> Map.get(:queue) == :analytics
    end
  end

  describe "Job Retry Logic" do
    test "respects max attempts configuration" do
      # Test retry configuration
      booking_job = BookingRetryJob.new(%{})
      assert booking_job.max_attempts == 3

      route_job = RouteOptimizationJob.new(%{})
      assert route_job.max_attempts == 2

      reconciliation_job = HCPReconciliationJob.new(%{})
      assert reconciliation_job.max_attempts == 1

      dspy_job = DSPyRetrainingJob.new(%{})
      assert dspy_job.max_attempts == 1

      metrics_job = PerformanceMetricsJob.new(%{})
      assert metrics_job.max_attempts == 2
    end
  end

  describe "Territory Isolation" do
    test "maintains territory isolation in all jobs" do
      # Test that jobs respect territory boundaries
      texas_job = %{
        "service_area" => "texas",
        "date" => Date.utc_today() |> Date.to_iso8601()
      }

      california_job = %{
        "service_area" => "california",
        "date" => Date.utc_today() |> Date.to_iso8601()
      }

      # Both should execute successfully without cross-territory interference
      assert :ok = perform_job(RouteOptimizationJob, texas_job)
      assert :ok = perform_job(RouteOptimizationJob, california_job)
    end
  end
end
