defmodule TimeSlotInventory.CrewMember do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :string

  schema "crew_members" do
    field :crew_id, :string
    field :hcp_employee_id, :string
    field :role, :string, default: "member"  # "leader", "member"
    field :active, :boolean, default: true
    field :service_area, :string  # "texas" or "california"
    field :skills, {:array, :string}, default: []
    field :metadata, :map, default: %{}

    timestamps(type: :utc_datetime)
  end

  def changeset(crew_member, attrs) do
    crew_member
    |> cast(attrs, [:crew_id, :hcp_employee_id, :role, :active, :service_area, :skills, :metadata])
    |> validate_required([:crew_id, :hcp_employee_id, :service_area])
    |> validate_inclusion(:service_area, ["texas", "california"])
    |> validate_inclusion(:role, ["leader", "member"])
    |> unique_constraint([:crew_id, :hcp_employee_id])
  end
end
