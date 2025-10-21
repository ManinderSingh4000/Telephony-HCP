defmodule HCPCrewSyncJob do
  @moduledoc """
  Background job for syncing crew/employee data with HCP API
  """

  use Oban.Worker, queue: :crew_sync, max_attempts: 3

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"action" => "sync_hcp_employees"}}) do
    Logger.info("Starting HCP employee sync job")

    case CrewManagement.sync_hcp_employees() do
      {:ok, results} ->
        Logger.info("HCP sync completed: #{results.updated_count} employees updated")
        :ok

      {:error, reason} ->
        Logger.error("HCP sync failed: #{inspect(reason)}")
        {:error, reason}
    end
  end
end
