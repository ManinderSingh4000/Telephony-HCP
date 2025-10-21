defmodule CrewManagement do
  @moduledoc """
  Main module for crew management operations including HCP integration,
  crew scheduling, and territory-aware operations.
  """

  alias CrewManagement.Crew
  alias CrewManagement.CrewMember
  alias CrewManagement.CrewTimeOff
  alias CrewManagement.HCPService
  alias CrewManagement.Repo

  require Logger

  @doc """
  Creates a new crew with territory isolation
  """
  def create_crew(attrs) do
    %Crew{}
    |> Crew.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates an existing crew
  """
  def update_crew(%Crew{} = crew, attrs) do
    crew
    |> Crew.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Gets a crew by ID
  """
  def get_crew(id), do: Repo.get(Crew, id)

  @doc """
  Lists all crews for a specific territory
  """
  def list_crews_by_territory(territory) do
    from(c in Crew, where: c.territory == ^territory and c.active == true)
    |> Repo.all()
  end

  @doc """
  Lists all active crews
  """
  def list_active_crews do
    from(c in Crew, where: c.active == true)
    |> Repo.all()
  end

  @doc """
  Creates a new crew member
  """
  def create_crew_member(attrs) do
    %CrewMember{}
    |> CrewMember.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates an existing crew member
  """
  def update_crew_member(%CrewMember{} = member, attrs) do
    member
    |> CrewMember.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Gets a crew member by ID
  """
  def get_crew_member(id), do: Repo.get(CrewMember, id)

  @doc """
  Gets a crew member by HCP employee ID
  """
  def get_crew_member_by_hcp_id(hcp_employee_id) do
    from(m in CrewMember, where: m.hcp_employee_id == ^hcp_employee_id)
    |> Repo.one()
  end

  @doc """
  Lists all crew members for a specific crew
  """
  def list_crew_members_by_crew(crew_id) do
    from(m in CrewMember, where: m.crew_id == ^crew_id and m.active == true)
    |> Repo.all()
  end

  @doc """
  Lists all active crew members by territory
  """
  def list_active_crew_members_by_territory(territory) do
    from(m in CrewMember,
      join: c in Crew,
      on: m.crew_id == c.id,
      where: c.territory == ^territory and m.active == true and c.active == true
    )
    |> Repo.all()
  end

  @doc """
  Creates crew time off
  """
  def create_crew_time_off(attrs) do
    %CrewTimeOff{}
    |> CrewTimeOff.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates crew time off
  """
  def update_crew_time_off(%CrewTimeOff{} = time_off, attrs) do
    time_off
    |> CrewTimeOff.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Gets crew time off by ID
  """
  def get_crew_time_off(id), do: Repo.get(CrewTimeOff, id)

  @doc """
  Lists crew time off for a specific crew and date range
  """
  def list_crew_time_off_by_crew_and_date_range(crew_id, start_date, end_date) do
    from(t in CrewTimeOff,
      where: t.crew_id == ^crew_id and
             t.start_date <= ^end_date and
             t.end_date >= ^start_date and
             t.approved == true
    )
    |> Repo.all()
  end

  @doc """
  Checks if a crew is available for a specific date
  """
  def is_crew_available?(crew_id, date) do
    time_off_entries = list_crew_time_off_by_crew_and_date_range(crew_id, date, date)
    Enum.empty?(time_off_entries)
  end

  @doc """
  Syncs crew members from HCP API
  """
  def sync_hcp_employees do
    HCPService.sync_employees_from_hcp()
  end

  @doc """
  Schedules HCP crew sync job
  """
  def schedule_hcp_crew_sync do
    %{action: "sync_hcp_employees"}
    |> HCPCrewSyncJob.new()
    |> Oban.insert()
  end

  @doc """
  Gets crew availability for scheduling
  """
  def get_crew_availability_for_scheduling(territory, date) do
    crews = list_crews_by_territory(territory)

    Enum.map(crews, fn crew ->
      %{
        crew: crew,
        available: is_crew_available?(crew.id, date),
        member_count: length(list_crew_members_by_crew(crew.id))
      }
    end)
  end

  @doc """
  Validates crew assignments for territory isolation
  """
  def validate_territory_assignment(crew_id, job_territory) do
    case get_crew(crew_id) do
      nil ->
        {:error, "Crew not found"}

      crew ->
        if crew.territory == job_territory do
          :ok
        else
          {:error, "Crew territory #{crew.territory} does not match job territory #{job_territory}"}
        end
    end
  end
end
