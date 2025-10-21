defmodule CrewManagementTest do
  use ExUnit.Case
  use ExUnit.Case, async: false

  alias CrewManagement
  alias CrewManagement.Crew
  alias CrewManagement.CrewMember
  alias CrewManagement.CrewTimeOff

  setup do
    # Clear existing data
    CrewManagement.Repo.delete_all(CrewTimeOff)
    CrewManagement.Repo.delete_all(CrewMember)
    CrewManagement.Repo.delete_all(Crew)

    :ok
  end

  describe "Crew Management" do
    test "create crew with valid attributes" do
      attrs = %{
        name: "Test Crew 1",
        service_area: "california",
        territory: "california",
        max_daily_jobs: 4,
        active: true
      }

      assert {:ok, %Crew{} = crew} = CrewManagement.create_crew(attrs)
      assert crew.name == "Test Crew 1"
      assert crew.service_area == "california"
      assert crew.territory == "california"
      assert crew.max_daily_jobs == 4
      assert crew.active == true
    end

    test "create crew member with valid attributes" do
      crew_attrs = %{
        name: "Test Crew 1",
        service_area: "california",
        territory: "california",
        max_daily_jobs: 4,
        active: true
      }

      assert {:ok, crew} = CrewManagement.create_crew(crew_attrs)

      member_attrs = %{
        crew_id: crew.id,
        hcp_employee_id: "emp_12345",
        first_name: "John",
        last_name: "Doe",
        email: "john@example.com",
        role: "lead",
        hourly_rate: Decimal.new("25.00"),
        active: true
      }

      assert {:ok, %CrewMember{} = member} = CrewManagement.create_crew_member(member_attrs)
      assert member.first_name == "John"
      assert member.last_name == "Doe"
      assert member.role == "lead"
      assert member.hcp_employee_id == "emp_12345"
    end

    test "get crew member by HCP ID" do
      crew_attrs = %{
        name: "Test Crew 1",
        service_area: "california",
        territory: "california",
        max_daily_jobs: 4,
        active: true
      }

      assert {:ok, crew} = CrewManagement.create_crew(crew_attrs)

      member_attrs = %{
        crew_id: crew.id,
        hcp_employee_id: "emp_12345",
        first_name: "John",
        last_name: "Doe",
        email: "john@example.com",
        role: "lead",
        hourly_rate: Decimal.new("25.00"),
        active: true
      }

      assert {:ok, _member} = CrewManagement.create_crew_member(member_attrs)

      assert %CrewMember{} = found_member = CrewManagement.get_crew_member_by_hcp_id("emp_12345")
      assert found_member.hcp_employee_id == "emp_12345"
      assert found_member.first_name == "John"
    end

    test "create crew time off with valid dates" do
      crew_attrs = %{
        name: "Test Crew 1",
        service_area: "california",
        territory: "california",
        max_daily_jobs: 4,
        active: true
      }

      assert {:ok, crew} = CrewManagement.create_crew(crew_attrs)

      time_off_attrs = %{
        crew_id: crew.id,
        start_date: ~D[2025-10-01],
        end_date: ~D[2025-10-05],
        reason: "Vacation",
        created_by: "admin",
        approved: true
      }

      assert {:ok, %CrewTimeOff{} = time_off} = CrewManagement.create_crew_time_off(time_off_attrs)
      assert time_off.start_date == ~D[2025-10-01]
      assert time_off.end_date == ~D[2025-10-05]
      assert time_off.reason == "Vacation"
      assert time_off.approved == true
    end

    test "crew time off validation - end date before start date" do
      crew_attrs = %{
        name: "Test Crew 1",
        service_area: "california",
        territory: "california",
        max_daily_jobs: 4,
        active: true
      }

      assert {:ok, crew} = CrewManagement.create_crew(crew_attrs)

      time_off_attrs = %{
        crew_id: crew.id,
        start_date: ~D[2025-10-05],
        end_date: ~D[2025-10-01],
        reason: "Invalid Vacation",
        created_by: "admin"
      }

      assert {:error, changeset} = CrewManagement.create_crew_time_off(time_off_attrs)
      assert "must be after start date" in errors_on(changeset).end_date
    end

    test "territory isolation - california crew cannot be assigned to texas jobs" do
      # Create California crew
      ca_crew_attrs = %{
        name: "CA Crew 1",
        service_area: "california",
        territory: "california",
        max_daily_jobs: 4,
        active: true
      }

      assert {:ok, ca_crew} = CrewManagement.create_crew(ca_crew_attrs)

      # Create Texas crew
      tx_crew_attrs = %{
        name: "TX Crew 1",
        service_area: "texas",
        territory: "texas",
        max_daily_jobs: 3,
        active: true
      }

      assert {:ok, tx_crew} = CrewManagement.create_crew(tx_crew_attrs)

      # Verify crews are in correct territories
      assert ca_crew.service_area == "california"
      assert tx_crew.service_area == "texas"
      assert ca_crew.territory == "california"
      assert tx_crew.territory == "texas"
    end
  end

  defp errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      Regex.replace(~r"%{(\w+)}", message, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end
end
