defmodule CrewManagement.CrewTimeOff do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}

  schema "crew_time_off" do
    field :start_date, :date
    field :end_date, :date
    field :reason, :string
    field :created_by, :string
    field :approved, :boolean, default: true

    belongs_to :crew, CrewManagement.Crew, type: :binary_id

    timestamps(type: :utc_datetime)
  end

  def changeset(crew_time_off, attrs) do
    crew_time_off
    |> cast(attrs, [:crew_id, :start_date, :end_date, :reason, :created_by, :approved])
    |> validate_required([:crew_id, :start_date, :end_date, :reason])
    |> validate_date_order()
    |> foreign_key_constraint(:crew_id)
  end

  defp validate_date_order(changeset) do
    start_date = get_field(changeset, :start_date)
    end_date = get_field(changeset, :end_date)

    if start_date && end_date && Date.compare(start_date, end_date) == :gt do
      add_error(changeset, :end_date, "must be after start date")
    else
      changeset
    end
  end
end
