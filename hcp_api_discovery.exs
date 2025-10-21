Mix.install([
  :httpoison,
  :jason
])

defmodule HCPAPIDiscovery do
  @api_key "5f9e8e82be10452494848960cea89f10"
  @base_url "https://api.housecallpro.com/"
  @headers [{"Authorization", "Token #{@api_key}"}]

  def run do
    IO.puts("Starting HCP API Discovery...")

    # test_employee_availability()
    # analyze_time_off_events()
    # test_scheduling_conflicts()
    test_webhook_events()

    IO.puts("Discovery complete.")
  end



  def test_employee_availability do
    IO.puts("\n=== Testing Employee Availability ===")

    # Fetch employees
    fetch_and_print("#{@base_url}/employees", "Employees")  # Working

    # Fetch business hours (assuming /business_hours endpoint, may need to adjust)
    # fetch_and_print("#{@base_url}/business_hours", "Business Hours")    # Doesn't exist

    # Fetch jobs/appointments today

    today = Date.utc_today() |> Date.to_string()
    IO.puts("Fetching jobs for date: #{today}")
    # name = "Jessica"
    # fetch_and_print("#{@base_url}/jobs?first_name=#{name}", "Jobs Today")

    fetch_and_print("#{@base_url}/jobs?start_date=#{today}D&end_date=#{today}", "Jobs Today")
       # Working
    # fetch_and_print("#{@base_url}/appointments?start_date=#{today}&end_date=#{today}", "Appointments Today")   # Does not Exist..

    # Fetch events (time-off might be here)
    fetch_and_print("#{@base_url}/events?start_date=#{today}&end_date=#{today}", "Events Today")
  end




  def analyze_time_off_events do
    IO.puts("\n=== Analyzing Time-Off Events ===")

    today = Date.utc_today() |> Date.to_string()
    IO.puts("Fetching events for date: #{today}")

    case HTTPoison.get("#{@base_url}/events?start_date=#{today}&end_date=#{today}", @headers) do
      {:ok, %HTTPoison.Response{status_code: 200, body: body}} ->
        events = Jason.decode!(body)
        IO.inspect(events["total_items"], label: "Total events found")
        IO.inspect(length(events["events"] || []), label: "Events in response")

        # Filter for time-off events using case-insensitive matching
        time_off_events = events["events"]
          |> Enum.filter(fn event ->
            name = (event["name"] || "") |> String.downcase()
            String.contains?(name, "off") || String.contains?(name, "time") ||
            String.contains?(name, "vacation") || String.contains?(name, "leave")
          end)

        IO.inspect(length(time_off_events), label: "Time-Off Events Found")
        if length(time_off_events) > 0 do
          IO.puts("\n=== Time-Off Events Summary ===")
          Enum.each(time_off_events, fn event ->
            employee_name = event["assigned_employees"]
              |> List.first()
              |> Map.get("first_name", "Unknown")
            IO.puts("• #{event["name"]} - #{employee_name} (#{event["id"]})")
          end)
          IO.inspect(List.first(time_off_events), label: "\nSample Time-Off Event Structure")
        end

      {:ok, response} ->
        IO.puts("Failed to fetch events: #{response.status_code} - #{response.body}")

      {:error, error} ->
        IO.puts("Error fetching events: #{inspect(error)}")
    end
  end




  def test_scheduling_conflicts do
    IO.puts("\n=== Testing Scheduling Conflicts ===")

    _today = Date.utc_today() |> Date.to_string()
    today = "2025-11-15"
    IO.puts("Fetching jobs for date:  #{today}")

    # Fetch jobs for today - the API returns jobs, not appointments
    case HTTPoison.get("#{@base_url}/jobs?start_date=#{today}&end_date=#{today}", @headers) do
      {:ok, %HTTPoison.Response{status_code: 200, body: body}} ->
        data = Jason.decode!(body)
        jobs = data["jobs"] || []

        IO.puts("Found #{length(jobs)} jobs for today")

        # Extract scheduling info from jobs
        jobs_with_schedule = jobs
          |> Enum.filter(fn job ->
            job["schedule"] && job["schedule"]["scheduled_start"] && job["schedule"]["scheduled_end"]
          end)

        IO.puts("Found #{length(jobs_with_schedule)} jobs with schedule info")

        # Group by employee
        by_employee = Enum.group_by(jobs_with_schedule, fn job ->
          assigned_employees = job["assigned_employees"] || []
          if length(assigned_employees) > 0 do
            assigned_employees |> List.first() |> Map.get("id")
          else
            nil
          end
        end)

        # Remove nil employee IDs
        by_employee = Map.delete(by_employee, nil)

        # Check for conflicts (overlapping times)
        conflicts_found =
          Enum.flat_map(by_employee, fn {emp_id, emp_jobs} ->
            # Sort jobs by start time
            sorted = Enum.sort_by(emp_jobs, fn job ->
              job["schedule"]["scheduled_start"]
            end)

            # Check for overlapping times
            conflicts = Enum.zip(sorted, Enum.drop(sorted, 1))
              |> Enum.filter(fn {job1, job2} ->
                   # Parse ISO8601 datetime strings
                   {:ok, end1, _} = DateTime.from_iso8601(job1["schedule"]["scheduled_end"])
                   {:ok, start2, _} = DateTime.from_iso8601(job2["schedule"]["scheduled_start"])
                   DateTime.compare(end1, start2) != :lt  # end1 >= start2 means overlap
                 end)

            if length(conflicts) > 0 do
              IO.puts("Conflicts for Employee #{emp_id}: #{length(conflicts)} overlapping jobs")
              # Show details of conflicts
              Enum.each(conflicts, fn {job1, job2} ->
                IO.puts("  • Job #{job1["id"]} overlaps with Job #{job2["id"]}")
                IO.puts("    #{job1["schedule"]["scheduled_end"]} >= #{job2["schedule"]["scheduled_start"]}")
              end)
              [{emp_id, conflicts}]
            else
              []
            end
          end)

        if length(conflicts_found) == 0 do
          IO.puts("No scheduling conflicts found for today!")
        else
          IO.puts("Total conflicts found: #{length(conflicts_found)} employees with overlapping schedules")
        end

      {:ok, response} ->
        IO.puts("Failed to fetch jobs: #{response.status_code} - #{response.body}")

      {:error, error} ->
        IO.puts("Error fetching jobs: #{inspect(error)}")
    end
  end



  def test_webhook_events do
    IO.puts("\n=== Testing Webhook Events ===")

    # First, let's discover what webhook endpoints are available
    IO.puts("Discovering available webhook endpoints...")

    # Test common webhook endpoint variations
    endpoints = [
      # "webhooks",
      # "webhook_subscriptions",
      # "subscriptions",
      # "hooks",
      # "notifications",
      # "event_subscriptions"

      "jobs.created",
      "customers.created",
    ]

    available_endpoints =
      Enum.reduce(endpoints, [], fn endpoint, acc ->
        case HTTPoison.get("#{@base_url}/#{endpoint}", @headers) do
          {:ok, %HTTPoison.Response{status_code: 200}} ->
            IO.puts("✓ Found endpoint: /#{endpoint}")
            [endpoint | acc]

          {:ok, %HTTPoison.Response{status_code: 401}} ->
            IO.puts("✓ Found endpoint (requires auth): /#{endpoint}")
            [endpoint | acc]

          {:ok, %HTTPoison.Response{status_code: 404}} ->
            IO.puts("✗ Endpoint not found: /#{endpoint}")
            acc

          {:ok, response} ->
            IO.puts("? Endpoint /#{endpoint} returned: #{response.status_code}")
            acc

          {:error, error} ->
            IO.puts("✗ Error checking /#{endpoint}: #{inspect(error)}")
            acc
        end
      end)

    IO.puts("\nAvailable webhook endpoints: #{inspect(available_endpoints)}")

    # If we found webhook endpoints, try to create one
    if length(available_endpoints) > 0 do
      webhook_endpoint = List.first(available_endpoints)
      IO.puts("\nAttempting to create webhook using endpoint: /#{webhook_endpoint}")

      # Test creating webhooks for different events
      events = ["appointment.created", "appointment.updated", "job.created", "job.status_changed"]

      Enum.each(events, fn event_type ->
        payload = %{
          "url" => "https://7ee867f51b40.ngrok-free.app",
          "event" => event_type,
          "active" => true,
          "customer_id" => "cus_d5991728cd4e4dc49b07fd3d23b09a2f",
          "first_name" => "Simarjeet",
          "last_name" => "Singh",
          "email" => "saabm314@gmail.com",
        }

        case HTTPoison.post("#{@base_url}/#{webhook_endpoint}", Jason.encode!(payload), [{"Content-Type", "application/json"} | @headers]) do
          {:ok, %HTTPoison.Response{status_code: status, body: body}} when status in 200..299 ->
            IO.puts("✓ Webhook for #{event_type}: Created successfully")
            IO.puts("  Response: #{body}")

          {:ok, response} ->
            IO.puts("✗ Failed to create webhook for #{event_type}: #{response.status_code}")
            IO.puts("  Response: #{response.body}")

          {:error, error} ->
            IO.puts("✗ Error creating webhook for #{event_type}: #{inspect(error)}")
        end
      end)
    else
      IO.puts("\nNo webhook endpoints found. This is common - many APIs don't expose webhook management endpoints.")
      IO.puts("Let's try alternative approaches:")

      # 1. Check if there are any webhook-related endpoints in the API
      IO.puts("\n1. Checking for any webhook-related functionality...")
      test_endpoints = ["settings", "integrations", "api", "config"]
      Enum.each(test_endpoints, fn endpoint ->
        case HTTPoison.get("#{@base_url}/#{endpoint}", @headers) do
          {:ok, response} when response.status_code in [200, 401] ->
            IO.puts("  ✓ Found potential endpoint: /#{endpoint} (status: #{response.status_code})")
          _ ->
            :ok
        end
      end)

      # 2. Try to get company settings which might contain webhook info
      IO.puts("\n2. Checking company settings...")
      case HTTPoison.get("#{@base_url}/company", @headers) do
        {:ok, %HTTPoison.Response{status_code: 200, body: body}} ->
          company_data = Jason.decode!(body)
          IO.puts("  ✓ Company data retrieved - checking for webhook settings...")
          if Map.has_key?(company_data, "webhooks") || Map.has_key?(company_data, "integrations") do
            IO.puts("  ✓ Found webhook/integration settings in company data")
          else
            IO.puts("  ℹ No webhook settings found in company data")
          end

        {:ok, response} ->
          IO.puts("  ✗ Could not fetch company data: #{response.status_code}")

        {:error, error} ->
          IO.puts("  ✗ Error fetching company data: #{inspect(error)}")
      end

      # 3. Provide information about webhook alternatives
      IO.puts("\n3. Webhook alternatives for HCP API:")
      IO.puts("  • Webhooks might be managed through the HCP web dashboard")
      IO.puts("  • Consider using polling mechanisms for real-time updates")
      IO.puts("  • Check if HCP supports event streaming or message queues")
      IO.puts("  • Webhook functionality might require special account permissions")

      IO.puts("\n✓ Webhook discovery complete - no webhook management endpoints found in the API.")
      IO.puts("This is typical for many APIs where webhooks are configured through the web interface rather than the API.")
    end
  end

  defp fetch_and_print(url, label) do
    case HTTPoison.get(url, @headers) do
      {:ok, %HTTPoison.Response{status_code: 200, body: body}} ->
        data = Jason.decode!(body)
        # Limit to only 2 jobs for cleaner output
        limited_data = if Map.has_key?(data, "jobs") do
          %{data | "jobs" => Enum.take(data["jobs"], 2)}
        else
          data
        end
        IO.inspect(limited_data, label: "#{label} Structure (Limited to 2 jobs)")

      {:ok, response} ->
        IO.puts("Failed to fetch #{label}: #{response.status_code} - #{response.body}")

      {:error, error} ->
        IO.puts("Error fetching #{label}: #{inspect(error)}")
    end
  end
end

# Run the discovery
HCPAPIDiscovery.run()
