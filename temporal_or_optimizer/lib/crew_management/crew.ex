defmodule CrewManagement.Crew do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}

  schema "crews" do
    field :name, :string
    field :service_area, :string  # CRITICAL: "texas" or "california"
    field :home_address, :string
    field :home_coordinates, Geo.PostGIS.Geometry  # PostGIS point for routing
    field :active, :boolean, default: true

    has_many :crew_members, CrewManagement.CrewMember, foreign_key: :crew_id
    has_many :crew_time_off, CrewManagement.CrewTimeOff, foreign_key: :crew_id

    timestamps(type: :utc_datetime)
  end

  def changeset(crew, attrs) do
    crew
    |> cast(attrs, [:name, :service_area, :home_address, :home_coordinates, :active])
    |> validate_required([:name, :service_area, :home_address])
    |> validate_inclusion(:service_area, ["texas", "california"])
    |> unique_constraint([:name, :service_area])
  end
end
