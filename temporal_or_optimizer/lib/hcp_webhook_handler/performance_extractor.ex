defmodule HCPWebhookHandler.PerformanceExtractor do
  @moduledoc """
  Extracts performance metrics from completed job webhooks for ML training
  """

  def extract_performance_metrics(job_data) do
    work_timestamps = job_data["work_timestamps"] || %{}
    schedule = job_data["schedule"] || %{}

    # Calculate actual duration
    actual_duration = calculate_actual_duration(work_timestamps)

    # Get estimated duration from schedule
    estimated_duration = calculate_estimated_duration(schedule)

    # Calculate travel time
    travel_time = calculate_travel_time(work_timestamps)

    # Calculate accuracy
    accuracy_percentage = calculate_accuracy_percentage(actual_duration, estimated_duration)

    %{
      job_id: job_data["id"],
      estimated_duration_minutes: estimated_duration,
      actual_duration_minutes: actual_duration,
      travel_time_minutes: travel_time,
      accuracy_percentage: accuracy_percentage,
      work_started_at: work_timestamps["started_at"],
      work_completed_at: work_timestamps["completed_at"],
      on_my_way_at: work_timestamps["on_my_way_at"],
      customer_address: get_in(job_data, ["address", "street"]),
      service_type: extract_service_type(job_data),
      assigned_crew_ids: extract_crew_ids(job_data),
      total_amount: job_data["total_amount"],
      customer_satisfaction: extract_customer_satisfaction(job_data),
      timestamp: DateTime.utc_now()
    }
  end

  defp calculate_actual_duration(work_timestamps) do
    started_at = work_timestamps["started_at"]
    completed_at = work_timestamps["completed_at"]

    if started_at && completed_at do
      start_dt = DateTime.from_iso8601!(started_at)
      end_dt = DateTime.from_iso8601!(completed_at)

      DateTime.diff(end_dt, start_dt, :minute)
    else
      nil
    end
  end

  defp calculate_estimated_duration(schedule) do
    scheduled_start = schedule["scheduled_start"]
    scheduled_end = schedule["scheduled_end"]

    if scheduled_start && scheduled_end do
      start_dt = DateTime.from_iso8601!(scheduled_start)
      end_dt = DateTime.from_iso8601!(scheduled_end)

      DateTime.diff(end_dt, start_dt, :minute)
    else
      nil
    end
  end

  defp calculate_travel_time(work_timestamps) do
    on_my_way_at = work_timestamps["on_my_way_at"]
    started_at = work_timestamps["started_at"]

    if on_my_way_at && started_at do
      on_way_dt = DateTime.from_iso8601!(on_my_way_at)
      start_dt = DateTime.from_iso8601!(started_at)

      DateTime.diff(start_dt, on_way_dt, :minute)
    else
      nil
    end
  end

  defp calculate_accuracy_percentage(actual, estimated) do
    if actual && estimated && estimated > 0 do
      difference = abs(actual - estimated)
      accuracy = (1 - difference / estimated) * 100
      max(0.0, accuracy)  # Don't go below 0%
    else
      nil
    end
  end

  defp extract_service_type(job_data) do
    job_data["description"] || "unknown_service"
  end

  defp extract_crew_ids(job_data) do
    assigned_employees = job_data["assigned_employees"] || []
    Enum.map(assigned_employees, & &1["id"])
  end

  defp extract_customer_satisfaction(_job_data) do
    # This would come from customer feedback if available
    # For now, return nil - implement when feedback system is available
    nil
  end
end
