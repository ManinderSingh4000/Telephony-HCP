defmodule HCPWebhookHandlerTest do
  use ExUnit.Case
  use Oban.Testing, repo: MyApp.Repo

  alias HCPWebhookHandler
  alias HCPWebhookHandler.WebhookEvent
  alias MyApp.Repo

  setup do
    # Clear any existing webhook events
    Repo.delete_all(WebhookEvent)

    # Start the webhook handler
    start_supervised!(HCPWebhookHandler)

    :ok
  end

  describe "webhook event processing" do
    test "handles customer.created webhook successfully" do
      payload = %{
        "customer" => %{
          "id" => "cust_123",
          "first_name" => "Steven",
          "last_name" => "Bengmin",
          "email" => "saabm314@gmail.com",
          "mobile_number" => "555-0123",
          "addresses" => [
            %{
              "street" => "123 Main St",
              "city" => "Irvine",
              "state" => "CA"
            }
          ]
        }
      }

      # Process the webhook
      assert :ok = HCPWebhookHandler.handle_webhook_event("customer.created", payload)

      # Verify webhook was stored
      webhook_events = Repo.all(WebhookEvent)
      assert length(webhook_events) == 1

      webhook_event = hd(webhook_events)
      assert webhook_event.event_type == "customer.created"
      assert webhook_event.service_area == "california"
      assert webhook_event.status == :pending
    end

    test "handles job.completed webhook with performance data" do
      payload = %{
        "job" => %{
          "id" => "job_456",
          "description" => "Whole House Deep Clean",
          "total_amount" => 299.99,
          "address" => %{
            "street" => "456 Oak Ave, Houston, TX"
          },
          "customer" => %{
            "id" => "cust_789",
            "first_name" => "Jane",
            "last_name" => "Smith"
          },
          "work_timestamps" => %{
            "on_my_way_at" => "2025-10-01T14:00:00Z",
            "started_at" => "2025-10-01T14:15:00Z",
            "completed_at" => "2025-10-01T16:45:00Z"
          },
          "schedule" => %{
            "scheduled_start" => "2025-10-01T14:00:00Z",
            "scheduled_end" => "2025-10-01T16:30:00Z"
          },
          "assigned_employees" => [
            %{"id" => "emp_001", "name" => "Alice Johnson"},
            %{"id" => "emp_002", "name" => "Bob Smith"}
          ]
        }
      }

      # Process the webhook
      assert :ok = HCPWebhookHandler.handle_webhook_event("job.completed", payload)

      # Verify webhook was stored
      webhook_events = Repo.all(WebhookEvent)
      assert length(webhook_events) == 1

      webhook_event = hd(webhook_events)
      assert webhook_event.event_type == "job.completed"
      assert webhook_event.service_area == "texas"
      assert webhook_event.status == :pending
    end

    test "handles duplicate webhook events" do
      payload = %{
        "customer" => %{
          "id" => "cust_123",
          "first_name" => "John",
          "last_name" => "Doe",
          "email" => "john@example.com",
          "mobile_number" => "555-0123",
          "addresses" => [
            %{
              "street" => "123 Main St",
              "city" => "Irvine",
              "state" => "CA"
            }
          ]
        }
      }

      # Process the same webhook twice
      assert :ok = HCPWebhookHandler.handle_webhook_event("customer.created", payload)
      assert :ok = HCPWebhookHandler.handle_webhook_event("customer.created", payload)

      # Should only have one webhook event stored (duplicate detection)
      webhook_events = Repo.all(WebhookEvent)
      assert length(webhook_events) == 1
    end

    test "handles unknown webhook event types" do
      payload = %{"id" => "unknown_123", "data" => "test"}

      # Process unknown event type
      assert :ok = HCPWebhookHandler.handle_webhook_event("unknown.event", payload)

      # Should still store the webhook for audit purposes
      webhook_events = Repo.all(WebhookEvent)
      assert length(webhook_events) == 1

      webhook_event = hd(webhook_events)
      assert webhook_event.event_type == "unknown.event"
      assert webhook_event.service_area == "unknown"
    end
  end

  describe "territory detection" do
    test "detects Texas territory from address" do
      payload = %{
        "customer" => %{
          "id" => "cust_texas",
          "first_name" => "John",
          "last_name" => "Doe",
          "addresses" => [
            %{
              "street" => "123 Main St, Houston, TX"
            }
          ]
        }
      }

      assert :ok = HCPWebhookHandler.handle_webhook_event("customer.created", payload)

      webhook_events = Repo.all(WebhookEvent)
      assert hd(webhook_events).service_area == "texas"
    end

    test "detects California territory from address" do
      payload = %{
        "customer" => %{
          "id" => "cust_ca",
          "first_name" => "John",
          "last_name" => "Doe",
          "addresses" => [
            %{
              "street" => "123 Main St, Orange County, CA"
            }
          ]
        }
      }

      assert :ok = HCPWebhookHandler.handle_webhook_event("customer.created", payload)

      webhook_events = Repo.all(WebhookEvent)
      assert hd(webhook_events).service_area == "california"
    end
  end

  describe "processing statistics" do
    test "tracks processing statistics correctly" do
      payload = %{
        "customer" => %{
          "id" => "cust_123",
          "first_name" => "John",
          "last_name" => "Doe",
          "addresses" => [
            %{
              "street" => "123 Main St",
              "city" => "Irvine",
              "state" => "CA"
            }
          ]
        }
      }

      # Process webhook
      assert :ok = HCPWebhookHandler.handle_webhook_event("customer.created", payload)

      # Get statistics
      stats = HCPWebhookHandler.get_processing_stats()

      assert stats.processing.total_processed == 1
      assert stats.processing.failed_events == 0
      assert stats.processing.duplicate_events == 0
    end
  end

  describe "webhook retry functionality" do
    test "can retry failed webhook events" do
      # Create a webhook event in failed state
      webhook_event = %WebhookEvent{
        webhook_id: "test_webhook_123",
        event_type: "customer.created",
        payload: %{"test" => "data"},
        headers: %{},
        status: :failed,
        service_area: "california",
        received_at: DateTime.utc_now()
      }
      |> Repo.insert!()

      # Retry the webhook
      assert {:ok, :requeued} = HCPWebhookHandler.retry_webhook_event("test_webhook_123")
    end

    test "returns error for non-existent webhook" do
      assert {:error, :webhook_not_found} = HCPWebhookHandler.retry_webhook_event("non_existent")
    end
  end
end

# Test for the PerformanceExtractor module
defmodule HCPWebhookHandler.PerformanceExtractorTest do
  use ExUnit.Case

  alias HCPWebhookHandler.PerformanceExtractor

  describe "performance extraction" do
    test "extracts performance metrics from job completion" do
      job_data = %{
        "id" => "job_123",
        "description" => "Whole House Deep Clean",
        "total_amount" => 299.99,
        "work_timestamps" => %{
          "on_my_way_at" => "2025-10-01T14:00:00Z",
          "started_at" => "2025-10-01T14:15:00Z",
          "completed_at" => "2025-10-01T16:45:00Z"
        },
        "schedule" => %{
          "scheduled_start" => "2025-10-01T14:00:00Z",
          "scheduled_end" => "2025-10-01T16:30:00Z"
        },
        "assigned_employees" => [
          %{"id" => "emp_001", "name" => "Alice Johnson"}
        ]
      }

      performance_data = PerformanceExtractor.extract_performance_metrics(job_data)

      assert performance_data.job_id == "job_123"
      assert performance_data.estimated_duration_minutes == 150  # 2.5 hours
      assert performance_data.actual_duration_minutes == 150  # 2.5 hours
      assert performance_data.travel_time_minutes == 15
      assert performance_data.accuracy_percentage == 100.0
      assert performance_data.service_type == "Whole House Deep Clean"
      assert performance_data.assigned_crew_ids == ["emp_001"]
    end

    test "handles missing timestamps gracefully" do
      job_data = %{
        "id" => "job_456",
        "description" => "Basic Cleaning",
        "work_timestamps" => %{},
        "schedule" => %{},
        "assigned_employees" => []
      }

      performance_data = PerformanceExtractor.extract_performance_metrics(job_data)

      assert performance_data.job_id == "job_456"
      assert is_nil(performance_data.estimated_duration_minutes)
      assert is_nil(performance_data.actual_duration_minutes)
      assert is_nil(performance_data.accuracy_percentage)
      assert performance_data.service_type == "Basic Cleaning"
      assert performance_data.assigned_crew_ids == []
    end
  end
end

# Test for the DuplicateDetector module
defmodule HCPWebhookHandler.DuplicateDetectorTest do
  use ExUnit.Case

  alias HCPWebhookHandler.DuplicateDetector

  describe "duplicate detection" do
    test "detects unique webhook events" do
      duplicate_map = %{}
      webhook_id = "webhook_123"

      assert DuplicateDetector.check_duplicate(duplicate_map, webhook_id) == :unique
    end

    test "detects duplicate webhook events" do
      processed_at = DateTime.utc_now()
      duplicate_map = %{"webhook_123" => processed_at}
      webhook_id = "webhook_123"

      assert DuplicateDetector.check_duplicate(duplicate_map, webhook_id) == {:duplicate, processed_at}
    end
  end
end
