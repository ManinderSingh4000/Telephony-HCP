defmodule AuditLoggingTest do
  use ExUnit.Case
  alias AuditLogging.{AuditEvent, JobPerformance, PerformanceMetrics, AuditLoggingService}
  alias AuditLogging.Repo

  setup do
    # Clear test data
    Repo.delete_all(AuditEvent)
    Repo.delete_all(JobPerformance)
    Repo.delete_all(PerformanceMetrics)

    :ok
  end

  describe "AuditEvent logging" do
    test "logs a booking creation event" do
      changes = %{
        "customer_name" => "John Doe",
        "service_type" => "whole_house_deep_clean",
        "scheduled_datetime" => "2025-10-01T14:00:00Z"
      }

      metadata = %{
        "confidence_score" => 0.89,
        "ai_agent_version" => "v1.2.0"
      }

      {:ok, event} = AuditLoggingService.log_event(
        "created",
        "booking",
        "booking_123",
        "ai_agent",
        "agent_001",
        changes,
        metadata
      )

      assert event.event_type == "created"
      assert event.entity_type == "booking"
      assert event.entity_id == "booking_123"
      assert event.actor_type == "ai_agent"
      assert event.changes == changes
      assert event.metadata == metadata
    end

    test "validates required fields" do
      changeset = AuditEvent.changeset(%AuditEvent{}, %{})

      refute changeset.valid?
      assert Keyword.has_key?(changeset.errors, :event_type)
      assert Keyword.has_key?(changeset.errors, :entity_type)
      assert Keyword.has_key?(changeset.errors, :entity_id)
      assert Keyword.has_key?(changeset.errors, :actor_type)
      assert Keyword.has_key?(changeset.errors, :created_at)
    end

    test "validates service area inclusion" do
      attrs = %{
        event_type: "created",
        entity_type: "booking",
        entity_id: "booking_123",
        actor_type: "ai_agent",
        created_at: DateTime.utc_now(),
        service_area: "invalid_area"
      }

      changeset = AuditEvent.changeset(%AuditEvent{}, attrs)
      refute changeset.valid?
      assert Keyword.has_key?(changeset.errors, :service_area)
    end
  end

  describe "JobPerformance tracking" do
    test "records job performance with accuracy calculation" do
      estimated_duration = 180  # 3 hours
      actual_duration = 195   # 3.25 hours

      accuracy = AuditLoggingService.calculate_accuracy_score(estimated_duration, actual_duration)
      expected_accuracy = 1.0 - abs(180 - 195) / 180  # 0.9167

      attrs = %{
        hcp_job_id: "job_123",
        estimated_duration: estimated_duration,
        actual_duration: actual_duration,
        crew_id: "crew_001",
        service_type: "whole_house_deep_clean",
        service_area: "texas",
        accuracy_score: accuracy,
        bedrooms: 3,
        bathrooms: 2,
        square_feet: 2000,
        customer_address: "123 Main St, Houston, TX"
      }

      {:ok, performance} = AuditLoggingService.record_job_performance(attrs)

      assert performance.hcp_job_id == "job_123"
      assert performance.estimated_duration == estimated_duration
      assert performance.actual_duration == actual_duration
      assert performance.accuracy_score == accuracy
      assert performance.service_area == "texas"
    end

    test "validates required fields for job performance" do
      changeset = JobPerformance.changeset(%JobPerformance{}, %{})

      refute changeset.valid?
      assert Keyword.has_key?(changeset.errors, :hcp_job_id)
      assert Keyword.has_key?(changeset.errors, :actual_duration)
    end

    test "enforces unique constraint on hcp_job_id" do
      attrs = %{
        hcp_job_id: "job_123",
        actual_duration: 180,
        service_area: "texas"
      }

      # First insert should succeed
      {:ok, _performance1} = AuditLoggingService.record_job_performance(attrs)

      # Second insert with same hcp_job_id should fail
      {:error, changeset} = AuditLoggingService.record_job_performance(attrs)
      assert Keyword.has_key?(changeset.errors, :hcp_job_id)
    end
  end

  describe "PerformanceMetrics calculation" do
    test "stores and retrieves performance metrics" do
      attrs = %{
        metric_type: "crew_revenue",
        entity_id: "crew_001",
        time_period: "daily",
        service_area: "california",
        metric_value: 1200.50,
        metadata: %{"jobs_completed" => 4, "hours_worked" => 8.5}
      }

      {:ok, metrics} = AuditLoggingService.store_metrics(
        attrs.metric_type,
        attrs.entity_id,
        attrs.time_period,
        attrs.service_area,
        attrs.metric_value,
        attrs.metadata
      )

      assert metrics.metric_type == "crew_revenue"
      assert metrics.entity_id == "crew_001"
      assert metrics.time_period == "daily"
      assert metrics.service_area == "california"
      assert metrics.metric_value == 1200.50
      assert metrics.metadata == attrs.metadata
    end

    test "validates required fields for performance metrics" do
      changeset = PerformanceMetrics.changeset(%PerformanceMetrics{}, %{})

      refute changeset.valid?
      assert Keyword.has_key?(changeset.errors, :metric_type)
      assert Keyword.has_key?(changeset.errors, :entity_id)
      assert Keyword.has_key?(changeset.errors, :time_period)
      assert Keyword.has_key?(changeset.errors, :service_area)
      assert Keyword.has_key?(changeset.errors, :metric_value)
    end

    test "validates service area and time period inclusion" do
      attrs = %{
        metric_type: "crew_revenue",
        entity_id: "crew_001",
        time_period: "invalid_period",
        service_area: "invalid_area",
        metric_value: 1000.0
      }

      changeset = PerformanceMetrics.changeset(%PerformanceMetrics{}, attrs)
      refute changeset.valid?
      assert Keyword.has_key?(changeset.errors, :service_area)
      assert Keyword.has_key?(changeset.errors, :time_period)
    end
  end

  describe "Entity event retrieval" do
    test "gets events for specific entity" do
      # Create test events
      for i <- 1..3 do
        AuditLoggingService.log_event(
          "updated",
          "booking",
          "booking_#{i}",
          "owner",
          "owner_001",
          %{"status" => "confirmed"},
          %{"updated_by" => "owner_001"}
        )
      end

      # Get events for specific entity
      events = AuditLoggingService.get_entity_events("booking", "booking_2")

      assert length(events) == 1
      assert hd(events).entity_id == "booking_2"
      assert hd(events).actor_type == "owner"
    end

    test "filters events by service area" do
      # Create events in different service areas
      AuditLoggingService.log_event(
        "created",
        "booking",
        "booking_tx",
        "ai_agent",
        "agent_001",
        %{},
        %{},
        "texas"
      )

      AuditLoggingService.log_event(
        "created",
        "booking",
        "booking_ca",
        "ai_agent",
        "agent_001",
        %{},
        %{},
        "california"
      )

      # Get Texas events only
      tx_events = AuditLoggingService.get_entity_events("booking", "booking_tx", "texas")
      assert length(tx_events) == 1

      # Get California events only
      ca_events = AuditLoggingService.get_entity_events("booking", "booking_ca", "california")
      assert length(ca_events) == 1

      # Get all events (no service area filter)
      all_events = AuditLoggingService.get_entity_events("booking", "booking_tx")
      assert length(all_events) == 1
    end
  end

  describe "Accuracy score calculation" do
    test "calculates accuracy for perfect estimate" do
      accuracy = AuditLoggingService.calculate_accuracy_score(180, 180)
      assert accuracy == 1.0
    end

    test "calculates accuracy for overestimate" do
      accuracy = AuditLoggingService.calculate_accuracy_score(180, 150)
      assert_in_delta accuracy, 0.8333, 0.0001
    end

    test "calculates accuracy for underestimate" do
      accuracy = AuditLoggingService.calculate_accuracy_score(180, 210)
      assert_in_delta accuracy, 0.8333, 0.0001
    end

    test "returns 0.0 for invalid inputs" do
      assert AuditLoggingService.calculate_accuracy_score(nil, 180) == 0.0
      assert AuditLoggingService.calculate_accuracy_score(0, 180) == 0.0
      assert AuditLoggingService.calculate_accuracy_score(180, nil) == 0.0
    end
  end

  describe "Dashboard data calculation" do
    test "calculates dashboard metrics for service area" do
      # Create test data
      date_range = %{
        start: ~U[2025-09-01 00:00:00Z],
        end: ~U[2025-09-30 23:59:59Z]
      }

      # Create audit events
      for i <- 1..5 do
        AuditLoggingService.log_event(
          "created",
          "booking",
          "booking_#{i}",
          "ai_agent",
          "agent_001",
          %{},
          %{},
          "texas"
        )
      end

      # Create job performance data
      for i <- 1..3 do
        AuditLoggingService.record_job_performance(%{
          hcp_job_id: "job_#{i}",
          actual_duration: 180 + i * 10,
          estimated_duration: 180,
          service_area: "texas",
          accuracy_score: 0.9 + i * 0.02
        })
      end

      # Get dashboard data
      dashboard = AuditLoggingService.get_dashboard_data("texas", date_range)

      assert dashboard.total_bookings == 5
      assert dashboard.completed_jobs == 3
      assert dashboard.average_duration_accuracy > 0
      assert is_list(dashboard.crew_utilization)
      assert is_list(dashboard.territory_metrics)
    end
  end

  describe "Territory isolation" do
    test "ensures data is properly isolated by service area" do
      # Create data in Texas
      AuditLoggingService.log_event(
        "created",
        "booking",
        "tx_booking",
        "ai_agent",
        "agent_001",
        %{},
        %{},
        "texas"
      )

      AuditLoggingService.record_job_performance(%{
        hcp_job_id: "tx_job",
        actual_duration: 180,
        service_area: "texas"
      })

      # Create data in California
      AuditLoggingService.log_event(
        "created",
        "booking",
        "ca_booking",
        "ai_agent",
        "agent_001",
        %{},
        %{},
        "california"
      )

      AuditLoggingService.record_job_performance(%{
        hcp_job_id: "ca_job",
        actual_duration: 200,
        service_area: "california"
      })

      # Verify Texas isolation
      tx_events = AuditLoggingService.get_entity_events("booking", "tx_booking", "texas")
      assert length(tx_events) == 1

      tx_jobs = AuditLoggingService.get_recent_job_performance("texas", 10)
      assert length(tx_jobs) == 1

      # Verify California isolation
      ca_events = AuditLoggingService.get_entity_events("booking", "ca_booking", "california")
      assert length(ca_events) == 1

      ca_jobs = AuditLoggingService.get_recent_job_performance("california", 10)
      assert length(ca_jobs) == 1
    end
  end
end
