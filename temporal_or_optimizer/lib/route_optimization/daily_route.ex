defmodule RouteOptimization.DailyRoute do
  @moduledoc """
  Database schema for storing daily crew routes and optimization results.
  Tracks confirmed route assignments with territory isolation.
  """

  use Ecto.Schema
  import Ecto.Changeset
  import Ecto.Query

  alias RouteOptimization.RouteOptimizationResult

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "daily_routes" do
    field :crew_id, :string
    field :service_date, :date
    field :service_area, :string
    field :hcp_job_id, :string
    field :route_position, :integer
    field :start_time, :utc_datetime
    field :estimated_duration, :integer
    field :confirmed_at, :utc_datetime
    field :metadata, :map, default: %{}

    # Relationships
    belongs_to :optimization_result, RouteOptimizationResult, type: :binary_id

    timestamps()
  end

  @doc """
  Changeset for daily route creation and updates.
  """
  def changeset(daily_route, attrs) do
    daily_route
    |> cast(attrs, [
      :crew_id,
      :service_date,
      :service_area,
      :hcp_job_id,
      :route_position,
      :start_time,
      :estimated_duration,
      :confirmed_at,
      :metadata,
      :optimization_result_id
    ])
    |> validate_required([
      :crew_id,
      :service_date,
      :service_area,
      :hcp_job_id,
      :route_position,
      :start_time,
      :estimated_duration,
      :confirmed_at
    ])
    |> validate_inclusion(:service_area, ["texas", "california"])
    |> validate_number(:route_position, greater_than: 0)
    |> validate_number(:estimated_duration, greater_than: 0)
    |> unique_constraint([:crew_id, :service_date, :hcp_job_id],
      name: :daily_routes_crew_date_job_unique,
      message: "This job is already assigned to this crew on this date"
    )
  end

  @doc """
  Query for daily routes by crew and date.
  """
  def by_crew_and_date(query \\ __MODULE__, crew_id, service_date) do
    from dr in query,
      where: dr.crew_id == ^crew_id and dr.service_date == ^service_date,
      order_by: [asc: dr.route_position]
  end

  @doc """
  Count routes for crew and date.
  """
  def count_for_crew_and_date(query \\ __MODULE__, crew_id, service_date) do
    from dr in query,
      where: dr.crew_id == ^crew_id and dr.service_date == ^service_date,
      select: count(dr.id)
  end

  @doc """
  Get recent routes for analytics.
  """
  def recent_routes(query \\ __MODULE__, days_back \\ 30) do
    from dr in query,
      where: dr.service_date >= ago(^days_back, "day"),
      order_by: [desc: dr.service_date, asc: dr.route_position]
  end
end
