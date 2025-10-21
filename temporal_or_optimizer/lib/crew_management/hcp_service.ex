defmodule CrewManagement.HCPService do
  @moduledoc """
  Service for interacting with HouseCall Pro API for crew/employee management
  """

  require Logger

  @hcp_api_base_url "https://api.housecallpro.com/v1"

  def sync_employees_from_hcp do
    Logger.info("Starting HCP employee sync")

    case fetch_hcp_employees() do
      {:ok, hcp_employees} ->
        process_hcp_employees(hcp_employees)

      {:error, reason} ->
        Logger.error("Failed to fetch HCP employees: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp fetch_hcp_employees do
    headers = [
      {"Authorization", "Bearer #{get_hcp_api_key()}"},
      {"Content-Type", "application/json"}
    ]

    case HTTPoison.get("#{@hcp_api_base_url}/employees", headers, timeout: 30_000) do
      {:ok, %HTTPoison.Response{status_code: 200, body: body}} ->
        {:ok, Jason.decode!(body)}

      {:ok, %HTTPoison.Response{status_code: status_code}} ->
        {:error, "HCP API returned status #{status_code}"}

      {:error, error} ->
        {:error, "HTTP request failed: #{inspect(error)}"}
    end
  end

  defp process_hcp_employees(hcp_employees) do
    results = Enum.reduce(hcp_employees, %{updated: 0, created: 0, errors: []}, fn emp, acc ->
      case process_single_employee(emp) do
        {:ok, :updated} -> %{acc | updated: acc.updated + 1}
        {:ok, :created} -> %{acc | created: acc.created + 1}
        {:error, reason} -> %{acc | errors: [reason | acc.errors]}
      end
    end)

    Logger.info("HCP sync completed: #{results.created} created, #{results.updated} updated")
    {:ok, results}
  end

  defp process_single_employee(hcp_employee) do
    hcp_id = hcp_employee["id"]

    case CrewManagement.get_crew_member_by_hcp_id(hcp_id) do
      nil ->
        # Create new crew member
        create_crew_member_from_hcp(hcp_employee)

      existing_member ->
        # Update existing crew member
        update_crew_member_from_hcp(existing_member, hcp_employee)
    end
  end

  defp create_crew_member_from_hcp(hcp_employee) do
    attrs = %{
      hcp_employee_id: hcp_employee["id"],
      first_name: hcp_employee["first_name"],
      last_name: hcp_employee["last_name"],
      email: hcp_employee["email"],
      mobile_number: hcp_employee["mobile_number"],
      role: hcp_employee["role"] || "assistant",
      hourly_rate: parse_hourly_rate(hcp_employee["hourly_rate"]),
      active: hcp_employee["active"] || true
    }

    case CrewManagement.create_crew_member(attrs) do
      {:ok, _member} -> {:ok, :created}
      {:error, changeset} -> {:error, "Failed to create crew member: #{inspect(changeset.errors)}"}
    end
  end

  defp update_crew_member_from_hcp(existing_member, hcp_employee) do
    attrs = %{
      first_name: hcp_employee["first_name"],
      last_name: hcp_employee["last_name"],
      email: hcp_employee["email"],
      mobile_number: hcp_employee["mobile_number"],
      role: hcp_employee["role"] || "assistant",
      hourly_rate: parse_hourly_rate(hcp_employee["hourly_rate"]),
      active: hcp_employee["active"] || true
    }

    case CrewManagement.update_crew_member(existing_member, attrs) do
      {:ok, _member} -> {:ok, :updated}
      {:error, changeset} -> {:error, "Failed to update crew member: #{inspect(changeset.errors)}"}
    end
  end

  defp parse_hourly_rate(nil), do: Decimal.new("0.00")
  defp parse_hourly_rate(rate) when is_float(rate), do: Decimal.from_float(rate)
  defp parse_hourly_rate(rate) when is_integer(rate), do: Decimal.new(rate)
  defp parse_hourly_rate(rate) when is_binary(rate), do: Decimal.new(rate)

  defp get_hcp_api_key do
    System.get_env("HCP_API_KEY") || Application.get_env(:temporal_or_optimizer, :hcp_api_key)
  end
end
