defmodule MyAppWeb.GraphQL.Resolvers.HCPResolver do
  alias MyApp.HCPService

  def sync_data(_parent, args, _resolution) do
    service_area = args[:service_area]
    sync_type = args[:sync_type] || "incremental"

    case HCPService.sync_data(service_area, sync_type) do
      {:ok, result} -> {:ok, result}
      {:error, reason} -> {:error, reason}
    end
  end
end
