defmodule AuditLogging.PerformanceMetrics do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}

  schema "performance_metrics" do
    field :metric_type, :string  # "crew_revenue", "job_efficiency", etc.
    field :entity_id, :string    # crew_id, service_type, etc.
    field :time_period, :string  # "daily", "weekly", "monthly"
    field :service_area, :string
    field :metric_value, :decimal
    field :metadata, :map, default: %{}
    field :calculated_at, :utc_datetime

    timestamps(type: :utc_datetime)
  end

  def changeset(metrics, attrs) do
    metrics
    |> cast(attrs, [:metric_type, :entity_id, :time_period, :service_area,
                   :metric_value, :metadata, :calculated_at])
    |> validate_required([:metric_type, :entity_id, :time_period, :service_area, :metric_value])
    |> validate_inclusion(:service_area, ["texas", "california"])
    |> validate_inclusion(:time_period, ["daily", "weekly", "monthly"])
  end
end
