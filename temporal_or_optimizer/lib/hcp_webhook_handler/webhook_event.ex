defmodule HCPWebhookHandler.WebhookEvent do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}

  schema "webhook_events" do
    field :webhook_id, :string
    field :event_type, :string
    field :payload, :map
    field :headers, :map
    field :status, Ecto.Enum, values: [:pending, :processing, :completed, :failed]
    field :service_area, :string
    field :error_message, :string
    field :processing_attempts, :integer, default: 0
    field :received_at, :utc_datetime
    field :processed_at, :utc_datetime

    timestamps(type: :utc_datetime)
  end

  def changeset(webhook_event, attrs) do
    webhook_event
    |> cast(attrs, [:webhook_id, :event_type, :payload, :headers, :status,
                   :service_area, :error_message, :processing_attempts,
                   :received_at, :processed_at])
    |> validate_required([:webhook_id, :event_type, :payload, :status, :received_at])
    |> unique_constraint(:webhook_id)
  end
end
