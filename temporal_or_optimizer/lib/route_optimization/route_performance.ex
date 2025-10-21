defmodule RouteOptimization.RoutePerformance do
  @moduledoc """
  Database schema for storing route performance data for ML learning.
  Tracks actual vs estimated performance to improve future optimizations.
  """

  use Ecto.Schema
  import Ecto.Changeset
  import Ecto.Query

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "route_performances" do
    field :crew_id, :string
    field :service_date, :date
    field :service_area, :string
    field :actual_duration_minutes, :integer
    field :estimated_duration_minutes, :integer
    field :actual_travel_time_minutes, :integer
    field :estimated_travel_time_minutes, :integer
    field :accuracy_score, :decimal, default: Decimal.new("0.5")
    field :recorded_at, :utc_datetime
    field :metadata, :map, default: %{}

    timestamps()
  end

  @doc """
  Query for recent performance records by service area.
  """
  def recent_by_service_area(query \\ __MODULE__, service_area, days_back \\ 30) do
    from rp in query,
      where: rp.service_area == ^service_area and
             rp.service_date >= ago(^days_back, "day"),
      order_by: [desc: rp.service_date]
  end

  @doc """
  Query for performance records by crew.
  """
  def by_crew(query \\ __MODULE__, crew_id, days_back \\ 90) do
    from rp in query,
      where: rp.crew_id == ^crew_id and
             rp.service_date >= ago(^days_back, "day"),
      order_by: [desc: rp.service_date]
  end

  @doc """
  Query for performance records by date range.
  """
  def by_date_range(query \\ __MODULE__, start_date, end_date) do
    from rp in query,
      where: rp.service_date >= ^start_date and rp.service_date <= ^end_date,
      order_by: [desc: rp.service_date]
  end

  @doc """
  Calculate average accuracy score for a crew.
  """
  def average_accuracy_score(crew_id, days_back \\ 30) do
    from rp in __MODULE__,
      where: rp.crew_id == ^crew_id and
             rp.service_date >= ago(^days_back, "day"),
      select: avg(rp.accuracy_score)
  end

  @doc """
  Calculate average accuracy score by service area.
  """
  def average_accuracy_by_service_area(service_area, days_back \\ 30) do
    from rp in __MODULE__,
      where: rp.service_area == ^service_area and
             rp.service_date >= ago(^days_back, "day"),
      select: avg(rp.accuracy_score)
  end

  @doc """
  Get performance trends for analytics.
  """
  def get_performance_trends(service_area, days_back \\ 30) do
    from rp in __MODULE__,
      where: rp.service_area == ^service_area and
             rp.service_date >= ago(^days_back, "day"),
      group_by: rp.service_date,
      select: %{
        service_date: rp.service_date,
        avg_accuracy: avg(rp.accuracy_score),
        total_jobs: count(rp.id)
      },
      order_by: [asc: rp.service_date]
  end

  @doc """
  Calculate duration accuracy for a performance record.
  """
  def calculate_duration_accuracy(%__MODULE__{} = performance) do
    if performance.estimated_duration_minutes > 0 do
      estimated = performance.estimated_duration_minutes
      actual = performance.actual_duration_minutes

      accuracy = 1.0 - abs(estimated - actual) / estimated
      max(0.0, min(1.0, accuracy))
    else
      0.5
    end
  end

  @doc """
  Calculate travel time accuracy for a performance record.
  """
  def calculate_travel_accuracy(%__MODULE__{} = performance) do
    if performance.estimated_travel_time_minutes > 0 do
      estimated = performance.estimated_travel_time_minutes
      actual = performance.actual_travel_time_minutes

      accuracy = 1.0 - abs(estimated - actual) / estimated
      max(0.0, min(1.0, accuracy))
    else
      0.5
    end
  end
end
