defmodule AuditLogging.AuditEvent do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}

  schema "audit_events" do
    field :event_type, :string  # "created", "updated", "cancelled", "rescheduled"
    field :entity_type, :string  # "booking", "crew", "time_slot", "customer"
    field :entity_id, :string
    field :actor_type, :string  # "ai_agent", "owner", "customer", "system", "webhook"
    field :actor_id, :string
    field :changes, :map  # Before/after state
    field :metadata, :map  # Additional context
    field :service_area, :string  # "texas" or "california" for territory analytics
    field :ip_address, :string
    field :user_agent, :string
    field :created_at, :utc_datetime

    timestamps(type: :utc_datetime)
  end

  def changeset(audit_event, attrs) do
    audit_event
    |> cast(attrs, [:event_type, :entity_type, :entity_id, :actor_type, :actor_id,
                   :changes, :metadata, :service_area, :ip_address, :user_agent, :created_at])
    |> validate_required([:event_type, :entity_type, :entity_id, :actor_type, :created_at])
    |> validate_inclusion(:service_area, [nil, "texas", "california"])
  end
end
