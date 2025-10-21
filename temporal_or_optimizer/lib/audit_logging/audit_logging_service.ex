defmodule AuditLogging.AuditLoggingService do
  import Ecto.Query
  alias AuditLogging.{AuditEvent, JobPerformance, PerformanceMetrics}
  alias AuditLogging.Repo

  @doc """
  Log an audit event for tracking system changes and user actions.
  """
  def log_event(event_type, entity_type, entity_id, actor_type, actor_id, changes, metadata \\ %{}) do
    attrs = %{
      event_type: event_type,
      entity_type: entity_type,
      entity_id: entity_id,
      actor_type: actor_type,
      actor_id: actor_id,
      changes: changes,
      metadata: metadata,
      created_at: DateTime.utc_now()
    }

    %AuditEvent{}
    |> AuditEvent.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Record job performance data for ML training and analytics.
  """
  def record_job_performance(attrs) do
    %JobPerformance{}
    |> JobPerformance.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Calculate accuracy score for duration estimation.
  """
  def calculate_accuracy_score(estimated_duration, actual_duration) do
    if estimated_duration && actual_duration && estimated_duration > 0 do
      accuracy = 1.0 - abs(estimated_duration - actual_duration) / estimated_duration
      max(0.0, accuracy)
    else
      0.0
    end
  end

  @doc """
  Get audit events for a specific entity.
  """
  def get_entity_events(entity_type, entity_id, service_area \\ nil) do
    query = from a in AuditEvent,
      where: a.entity_type == ^entity_type and a.entity_id == ^entity_id,
      order_by: [desc: a.created_at]

    query = if service_area do
      from a in query, where: a.service_area == ^service_area
    else
      query
    end

    Repo.all(query)
  end

  @doc """
  Get recent job performance data for ML training.
  """
  def get_recent_job_performance(service_area, limit \\ 100) do
    from jp in JobPerformance,
      where: jp.service_area == ^service_area,
      where: not is_nil(jp.actual_duration),
      order_by: [desc: jp.inserted_at],
      limit: ^limit
  end

  @doc """
  Calculate performance metrics for a specific entity and time period.
  """
  def calculate_metrics(metric_type, entity_id, time_period, service_area) do
    query = from pm in PerformanceMetrics,
      where: pm.metric_type == ^metric_type and
             pm.entity_id == ^entity_id and
             pm.time_period == ^time_period and
             pm.service_area == ^service_area,
      order_by: [desc: pm.calculated_at],
      limit: 1

    Repo.one(query)
  end

  @doc """
  Store calculated performance metrics.
  """
  def store_metrics(metric_type, entity_id, time_period, service_area, metric_value, metadata \\ %{}) do
    attrs = %{
      metric_type: metric_type,
      entity_id: entity_id,
      time_period: time_period,
      service_area: service_area,
      metric_value: metric_value,
      metadata: metadata,
      calculated_at: DateTime.utc_now()
    }

    %PerformanceMetrics{}
    |> PerformanceMetrics.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Get analytics dashboard data for a service area.
  """
  def get_dashboard_data(service_area, date_range) do
    %{
      total_bookings: count_bookings(service_area, date_range),
      completed_jobs: count_completed_jobs(service_area, date_range),
      average_duration_accuracy: calculate_average_accuracy(service_area, date_range),
      crew_utilization: calculate_crew_utilization(service_area, date_range),
      territory_metrics: get_territory_metrics(service_area, date_range)
    }
  end

  defp count_bookings(service_area, date_range) do
    from a in AuditEvent,
      where: a.entity_type == "booking" and
             a.event_type == "created" and
             a.service_area == ^service_area and
             a.created_at >= ^date_range.start and
             a.created_at <= ^date_range.end,
      select: count(a.id)
  end

  defp count_completed_jobs(service_area, date_range) do
    from jp in JobPerformance,
      where: jp.service_area == ^service_area and
             jp.inserted_at >= ^date_range.start and
             jp.inserted_at <= ^date_range.end,
      select: count(jp.id)
  end

  defp calculate_average_accuracy(service_area, date_range) do
    from jp in JobPerformance,
      where: jp.service_area == ^service_area and
             jp.accuracy_score > 0 and
             jp.inserted_at >= ^date_range.start and
             jp.inserted_at <= ^date_range.end,
      select: avg(jp.accuracy_score)
  end

  defp calculate_crew_utilization(service_area, date_range) do
    # Calculate based on job performance data
    from jp in JobPerformance,
      where: jp.service_area == ^service_area and
             jp.inserted_at >= ^date_range.start and
             jp.inserted_at <= ^date_range.end,
      group_by: jp.crew_id,
      select: {jp.crew_id, count(jp.id)}
  end

  defp get_territory_metrics(service_area, date_range) do
    from pm in PerformanceMetrics,
      where: pm.service_area == ^service_area and
             pm.time_period == "daily" and
             pm.calculated_at >= ^date_range.start and
             pm.calculated_at <= ^date_range.end,
      order_by: [desc: pm.calculated_at],
      limit: 30
  end
end
