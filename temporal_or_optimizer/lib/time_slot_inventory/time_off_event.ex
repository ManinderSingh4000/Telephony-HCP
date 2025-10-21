defmodule TimeSlotInventory.TimeOffEvent do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}

  schema "time_off_events" do
    field :hcp_event_id, :string
    field :event_name, :string
    field :start_datetime, :utc_datetime
    field :end_datetime, :utc_datetime
    field :all_day, :boolean, default: false
    field :recurring, :boolean, default: false
    field :recurrence_rule, :string
    field :source, :string, default: "hcp_event"

    belongs_to :employee, TimeSlotInventory.Employee, type: :string

    timestamps(type: :utc_datetime)
  end

  def changeset(event, attrs) do
    event
    |> cast(attrs, [:employee_id, :hcp_event_id, :event_name, :start_datetime,
                   :end_datetime, :all_day, :recurring, :recurrence_rule, :source])
    |> validate_required([:employee_id, :event_name, :start_datetime, :end_datetime])
    |> unique_constraint(:hcp_event_id)
  end
end
