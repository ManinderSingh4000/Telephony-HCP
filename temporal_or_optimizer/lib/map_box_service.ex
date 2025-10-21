defmodule BookingOrchestrator.MapBoxService do
  @api_key System.get_env("MAPBOX_API_KEY")
  @base_url "https://api.mapbox.com"

  def calculate_distance_and_time(origin, destination) do
    # Real MapBox API integration (not mocked)
    coordinates = "#{origin.longitude},#{origin.latitude};#{destination.longitude},#{destination.latitude}"
    url = "#{@base_url}/directions/v5/mapbox/driving/#{coordinates}"
    params = [
      access_token: @api_key,
      geometries: "geojson",
      overview: "simplified"
    ]
    case HTTPoison.get(url, [], params: params) do
      {:ok, %{status_code: 200, body: body}} ->
        response = Jason.decode!(body)
        route = get_in(response, ["routes", 0])
        {:ok, %{
          distance_miles: route["distance"] * 0.000621371,  # meters to miles
          duration_minutes: round(route["duration"] / 60),   # seconds to minutes
          route_geometry: route["geometry"]
        }}
      {:ok, %{status_code: status}} ->
        {:error, "MapBox API returned status #{status}"}
      {:error, reason} ->
        {:error, "MapBox API request failed: #{inspect(reason)}"}
    end
  end

  # Cache results to avoid repeated API calls
  def calculate_distance_and_time_cached(origin, destination) do
    cache_key = "distance_#{origin.latitude}_#{origin.longitude}_#{destination.latitude}_#{destination.longitude}"
    case :ets.lookup(:mapbox_cache, cache_key) do
      [{^cache_key, result, expire_time}] ->
        if expire_time > :os.system_time(:second) do
          result
        else
          # Cache expired, recalculate
          result = calculate_distance_and_time(origin, destination)
          expire_time = :os.system_time(:second) + 3600  # Cache for 1 hour
          :ets.insert(:mapbox_cache, {cache_key, result, expire_time})
          result
        end
      [] ->
        result = calculate_distance_and_time(origin, destination)
        expire_time = :os.system_time(:second) + 3600  # Cache for 1 hour
        :ets.insert(:mapbox_cache, {cache_key, result, expire_time})
        result
    end
  end
end
