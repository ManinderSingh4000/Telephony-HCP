defmodule RouteOptimization.RouteOptimizationResult do
  @moduledoc """
  Database schema for storing territory-wide route optimization results.
  Tracks optimization performance and results for analytics.
  """

  use Ecto.Schema
  import Ecto.Changeset
  import Ecto.Query

  alias RouteOptimization.DailyRoute

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "route_optimization_results" do
    field :service_area, :string
    field :optimization_date, :date
    field :crews_optimized, :integer
    field :successful_optimizations, :integer
    field :failed_optimizations, :integer
    field :optimization_results, :map, default: %{}
    field :processing_time_seconds, :integer
    field :efficiency_improvement, :decimal, default: Decimal.new("0.0")
    field :total_travel_time_saved_minutes, :integer, default: 0
    field :metadata, :map, default: %{}

    # Relationships
    has_many :daily_routes, DailyRoute

    timestamps()
  end

  @doc """
  Changeset for route optimization result creation.
  """
  def changeset(optimization_result, attrs) do
    optimization_result
    |> cast(attrs, [
      :service_area,
      :optimization_date,
      :crews_optimized,
      :successful_optimizations,
      :failed_optimizations,
      :optimization_results,
      :processing_time_seconds,
      :efficiency_improvement,
      :total_travel_time_saved_minutes,
      :metadata
    ])
    |> validate_required([
      :service_area,
      :optimization_date,
      :crews_optimized,
      :successful_optimizations,
      :failed_optimizations
    ])
    |> validate_inclusion(:service_area, ["texas", "california"])
    |> validate_number(:crews_optimized, greater_than_or_equal_to: 0)
    |> validate_number(:successful_optimizations, greater_than_or_equal_to: 0)
    |> validate_number(:failed_optimizations, greater_than_or_equal_to: 0)
    |> validate_number(:processing_time_seconds, greater_than: 0)
    |> validate_number(:efficiency_improvement, greater_than_or_equal_to: 0.0)
    |> validate_number(:total_travel_time_saved_minutes, greater_than_or_equal_to: 0)
  end

  @doc """
  Query for recent optimization results by service area.
  """
  def recent_by_service_area(query \\ __MODULE__, service_area, days_back \\ 30) do
    from ror in query,
      where: ror.service_area == ^service_area and
             ror.optimization_date >= ago(^days_back, "day"),
      order_by: [desc: ror.optimization_date]
  end

  @doc """
  Query for optimization results by date.
  """
  def by_date(query \\ __MODULE__, optimization_date) do
    from ror in query,
      where: ror.optimization_date == ^optimization_date,
      order_by: [desc: ror.inserted_at]
  end

  @doc """
  Calculate success rate for optimization results.
  """
  def calculate_success_rate(%__MODULE__{} = result) do
    total = result.crews_optimized
    successful = result.successful_optimizations

    if total > 0 do
      Decimal.div(Decimal.new(successful), Decimal.new(total))
      |> Decimal.round(3)
    else
      Decimal.new("0.0")
    end
  end

  @doc """
  Calculate average efficiency improvement.
  """
  def average_efficiency_improvement(results) when is_list(results) do
    if Enum.empty?(results) do
      Decimal.new("0.0")
    else
      total_improvement = Enum.reduce(results, Decimal.new("0.0"), fn result, acc ->
        Decimal.add(acc, result.efficiency_improvement || Decimal.new("0.0"))
      end)

      Decimal.div(total_improvement, Decimal.new(length(results)))
      |> Decimal.round(3)
    end
  end

  @doc """
  Calculate total travel time saved across all results.
  """
  def total_travel_time_saved(results) when is_list(results) do
    Enum.reduce(results, 0, fn result, acc ->
      acc + (result.total_travel_time_saved_minutes || 0)
    end)
  end
end
