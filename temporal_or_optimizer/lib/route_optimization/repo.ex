defmodule RouteOptimization.Repo do
  @moduledoc """
  Repository module for RouteOptimization context.
  Uses the main application repo with territory isolation.
  """

  use Ecto.Repo,
    otp_app: :my_app,
    adapter: Ecto.Adapters.Postgres

  import Ecto.Query

  @doc """
  Get repo configuration with territory-specific settings.
  """
  def config do
    Application.get_env(:my_app, __MODULE__)
  end

  @doc """
  Query with territory filtering for any schema.
  """
  def query_with_territory(query, service_area) do
    from q in query,
      where: q.service_area == ^service_area
  end

  @doc """
  Get recent records by territory.
  """
  def recent_by_territory(schema, service_area, days_back \\ 30) do
    from record in schema,
      where: record.service_area == ^service_area and
             record.inserted_at >= ago(^days_back, "day"),
      order_by: [desc: record.inserted_at]
  end

  @doc """
  Count records by territory.
  """
  def count_by_territory(schema, service_area) do
    from record in schema,
      where: record.service_area == ^service_area,
      select: count(record.id)
  end
end
