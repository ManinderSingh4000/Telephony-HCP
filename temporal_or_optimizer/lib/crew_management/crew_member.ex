defmodule CrewManagement.CrewMember do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}

  schema "crew_members" do
    field :hcp_employee_id, :string  # HouseCall Pro employee ID
    field :first_name, :string
    field :last_name, :string
    field :email, :string
    field :mobile_number, :string
    field :role, :string  # "lead" or "assistant"
    field :hourly_rate, :decimal
    field :benefits_multiplier, :decimal, default: Decimal.new("1.30")
    field :active, :boolean, default: true

    belongs_to :crew, CrewManagement.Crew, type: :binary_id

    timestamps(type: :utc_datetime)
  end

  def changeset(crew_member, attrs) do
    crew_member
    |> cast(attrs, [:crew_id, :hcp_employee_id, :first_name, :last_name, :email,
                   :mobile_number, :role, :hourly_rate, :benefits_multiplier, :active])
    |> validate_required([:crew_id, :hcp_employee_id, :role])
    |> validate_inclusion(:role, ["lead", "assistant"])
    |> unique_constraint(:hcp_employee_id)
    |> foreign_key_constraint(:crew_id)
  end
end
