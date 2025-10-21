defmodule TimeSlotInventory.Repo do
  use Ecto.Repo,
    otp_app: :temporal_or_optimizer,
    adapter: Ecto.Adapters.Postgres
end
