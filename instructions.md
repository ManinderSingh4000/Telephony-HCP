# HCP API Discovery Script – Instructions

This guide explains how to use the `HCPAPIDiscovery` Elixir module to explore the Housecall Pro (HCP) API and understand its data structure for employee scheduling, events, and webhooks.

---

## 1. **Setup**

- **Prerequisites:**
  - Elixir installed on your system.
  - The `httpoison` and `jason` libraries added to your `mix.exs` dependencies.
  - The provided  HCP API Key listed Below in the format:
    
    ```
    API_KEY ="5f9e8e82be10452494848960cea89f10"
    ```

---

## 2. **What the Script Does**

The script helps you:
- Discover employee schedules and availability.
- Analyze time-off events.
- Detect scheduling conflicts.
- Test webhook event creation.

---

## 3. **How to Use**

### a. **Clone or Copy the Script**

Place the provided Elixir code (see `hcp_api_discovery.exs`) into your project folder.

### b. **Install Dependencies**

In your project directory, add these to your `mix.exs`:

```elixir
defp deps do
  [
    {:httpoison, "~> 1.8"},
    {:jason, "~> 1.2"}
  ]
end
```
Then run:
```sh
mix deps.get
```

### c. **Run the Script**

From your terminal, run:
```sh
elixir hcp_api_discovery.exs
```

---

## 4. **What Each Function Does**

- **test_employee_availability:**  
  Calls several endpoints to fetch employees, events, business hours, and jobs/appointments. Prints the structure of each response.

- **analyze_time_off_events:**  
  Fetches events and filters for those that look like “time off” (e.g., names containing “off”). Shows details and a sample event structure.

- **test_scheduling_conflicts:**  
  Gets today’s appointments/jobs and checks if any employees have overlapping appointments.

- **test_webhook_events:**  
  Attempts to create a webhook for various job and appointment events. Useful for seeing what webhook events are available.

---

## 5. **Next Steps**

- Review the printed output to understand the data structure.
- Use this information to design your own scheduling or integration logic.

---

## 6. **Troubleshooting**

- If you get authentication errors, double-check your API key in `api.txt`.
- If endpoints fail, check your network and API permissions.
- For webhook testing, replace the URL with your own endpoint (e.g., using [ngrok](https://ngrok.com/)).

---

**You’re ready to explore the HCP API!**
