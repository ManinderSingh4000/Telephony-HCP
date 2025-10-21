defmodule TimeSlotInventory.Employee do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :string, autogenerate: false}
  @foreign_key_type :string

  schema "employees" do
    field :first_name, :string
    field :last_name, :string
    field :email, :string
    field :mobile_number, :string
    field :active, :boolean, default: true
    field :service_area, :string  # CRITICAL: "texas" or "california"
    field :skills, {:array, :string}, default: []
    field :hcp_data, :map
    field :last_synced_at, :utc_datetime

    has_many :time_slots, TimeSlotInventory.TimeSlot
    has_many :time_off_events, TimeSlotInventory.TimeOffEvent

    timestamps(type: :utc_datetime)
  end

  def changeset(employee, attrs) do
    employee
    |> cast(attrs, [:id, :first_name, :last_name, :email, :mobile_number,
                   :active, :service_area, :skills, :hcp_data, :last_synced_at])
    |> validate_required([:id, :first_name, :last_name, :service_area])
    |> validate_inclusion(:service_area, ["texas", "california"])
    |> unique_constraint(:email)
  end
end
