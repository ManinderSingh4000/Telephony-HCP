alias BookingOrchestrator.MapBoxService

IO.puts("=== MAPBOX API VALIDATION ===")
IO.puts("")

# Check if API key is present
case System.get_env("MAPBOX_API_KEY") do
  nil ->
    IO.puts("❌ MAPBOX_API_KEY environment variable not found")
    System.halt(1)
  api_key ->
    IO.puts("✅ MAPBOX_API_KEY found: #{String.slice(api_key, 0..10)}...")

    # Test with real coordinates (New York City area)
    origin = %{latitude: 40.7128, longitude: -74.0060}      # New York City
    destination = %{latitude: 40.7589, longitude: -73.9851} # Times Square

    IO.puts("")
    IO.puts("🧪 Testing MapBox API with sample coordinates...")
    IO.puts("Origin: New York City (#{origin.latitude}, #{origin.longitude})")
    IO.puts("Destination: Times Square (#{destination.latitude}, #{destination.longitude})")
    IO.puts("")

# Try a simpler test first - check if the API endpoint is accessible
IO.puts("")
IO.puts("Testing basic MapBox API connectivity...")
coords = "-74.0060,40.7128;-73.9851,40.7589"
test_url = "https://api.mapbox.com/directions/v5/mapbox/driving/#{coords}"
params = [
  access_token: "pk.eyJ1Ijoia3JhZ2VudGljIiwiYSI6ImNtZzA3aGRwZjBhb24ya29qbG04M21jdWcifQ.pYHffw5XqxuWZuljs3a62A",
  geometries: "geojson",
  overview: "simplified"
]

IO.puts("Making direct HTTP request to: #{test_url}")
case HTTPoison.get(test_url, [], params: params, timeout: 10000, recv_timeout: 10000) do
  {:ok, %{status_code: 200, body: body}} ->
    IO.puts("✅ Direct API call SUCCESS (200)")
    # Try to parse the response
    case Jason.decode(body) do
      {:ok, %{"routes" => [%{"distance" => distance, "duration" => duration} | _]}} ->
        IO.puts("✅ JSON parsing SUCCESS")
        IO.puts("  - Raw distance: #{distance} meters (#{Float.round(distance * 0.000621371, 2)} miles)")
        IO.puts("  - Raw duration: #{duration} seconds (#{round(duration / 60)} minutes)")
        IO.puts("")
        IO.puts("🎉 MapBox API is working properly!")

      {:ok, response} ->
        IO.puts("❌ JSON parsing failed - unexpected response structure")
        IO.puts("Response keys: #{Map.keys(response) |> inspect}")
        System.halt(1)

      {:error, json_error} ->
        IO.puts("❌ JSON parsing failed: #{inspect(json_error)}")
        IO.puts("Raw body: #{String.slice(body, 0..200)}...")
        System.halt(1)
    end

  {:ok, %{status_code: 401}} ->
    IO.puts("❌ FAILED! HTTP 401 Unauthorized - Invalid API key")
    IO.puts("")
    IO.puts("🔧 Possible solutions:")
    IO.puts("  - Check if the API key is correct in your .env file")
    IO.puts("  - Verify the key has 'Directions' permissions in MapBox dashboard")
    IO.puts("  - Ensure you're using a public token (starts with 'pk.')")
    IO.puts("  - Check if the key has expired or been revoked")
    System.halt(1)

  {:ok, %{status_code: 403}} ->
    IO.puts("❌ FAILED! HTTP 403 Forbidden - Access denied")
    IO.puts("This usually means your API key doesn't have permission for the Directions API")
    System.halt(1)

  {:ok, %{status_code: status}} ->
    IO.puts("❌ FAILED! HTTP #{status}")
    IO.puts("Check MapBox API documentation for status #{status}")
    System.halt(1)

  {:error, %HTTPoison.Error{reason: reason}} ->
    IO.puts("❌ FAILED! Network/HTTP error: #{inspect(reason)}")
    IO.puts("")
    IO.puts("🔧 Check your internet connection")
    System.halt(1)

  {:error, reason} ->
    IO.puts("❌ FAILED! Request error: #{inspect(reason)}")
    IO.puts("")
    IO.puts("🔧 Check network connectivity")
    System.halt(1)
end
end
