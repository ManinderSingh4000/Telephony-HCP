defmodule AuditLogging.JobPerformance do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}

  schema "job_performance" do
    field :hcp_job_id, :string
    field :estimated_duration, :integer  # Minutes from booking
    field :actual_duration, :integer     # Minutes from work_timestamps
    field :travel_time, :integer         # From on_my_way_at to started_at
    field :crew_id, :string
    field :service_type, :string
    field :service_area, :string
    field :bedrooms, :integer
    field :bathrooms, :integer
    field :square_feet, :integer
    field :customer_address, :string
    field :accuracy_score, :decimal      # How close estimate was to actual
    field :customer_satisfaction, :integer  # 1-10 rating if available
    field :route_position, :integer      # Position in daily route
    field :metadata, :map, default: %{}

    timestamps(type: :utc_datetime)
  end

  def changeset(job_performance, attrs) do
    job_performance
    |> cast(attrs, [:hcp_job_id, :estimated_duration, :actual_duration, :travel_time,
                   :crew_id, :service_type, :service_area, :bedrooms, :bathrooms,
                   :square_feet, :customer_address, :accuracy_score,
                   :customer_satisfaction, :route_position, :metadata, :created_at])
    |> validate_required([:hcp_job_id, :actual_duration])
    |> validate_inclusion(:service_area, [nil, "texas", "california"])
    |> unique_constraint(:hcp_job_id)
  end
end
