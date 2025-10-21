defmodule MyAppWeb.GraphQL.Resolvers.DSPyResolver do
  alias MyApp.DSPySchedulingService

  def get_suggestions(_parent, args, _resolution) do
    service_area = args[:service_area]
    service_type = args[:service_type]
    customer_id = args[:customer_id]

    case DSPySchedulingService.get_crew_suggestions(service_area, service_type, customer_id) do
      {:ok, suggestions} -> {:ok, suggestions}
      {:error, reason} -> {:error, reason}
    end
  end
end
