defmodule TemporalOrOptimizer.Application do
  use Application

  @impl true
  def start(_type, _args) do
    children = [
      # Database repository
      TimeSlotInventory.Repo,
      # Time slot inventory service
      TimeSlotInventory.InventoryService,
      # Booking orchestrator
      BookingOrchestrator,
      # Initialize ETS tables
      {Task, fn ->
        :ets.new(:mapbox_cache, [:set, :public, :named_table])
        :ok
      end},
      # Initialize feature flags
      {Task, fn ->
        MyApp.FeatureFlags.initialize_feature_flags()
        :ok
      end}
    ]

    opts = [strategy: :one_for_one, name: TemporalOrOptimizer.Supervisor]
    Supervisor.start_link(children, opts)
  end
end
