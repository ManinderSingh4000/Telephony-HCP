defmodule MyApp.Repo.Migrations.CreateCrews do
  use Ecto.Migration

  def up do
    # Enable PostGIS extension for geographical data
    execute "CREATE EXTENSION IF NOT EXISTS postgis"

    # Crews table - Core crew management with territory isolation
    create table(:crews, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :name, :string, null: false
      add :service_area, :string, null: false
      add :home_address, :text, null: false
      add :home_coordinates, :geometry  # PostGIS point for routing
      add :active, :boolean, default: true, null: false

      timestamps(type: :utc_datetime)
    end

    # Critical constraints for territory isolation
    create constraint(:crews, :service_area_check,
      check: "service_area IN ('texas', 'california')")

    # Indexes for performance
    create unique_index(:crews, [:name, :service_area],
      name: :crews_unique_name_per_territory)
    create index(:crews, [:service_area], where: "active = true",
      name: :idx_crews_active_by_territory)
    create index(:crews, [:home_coordinates], using: :gist,
      name: :idx_crews_home_location)

    # Crew members table - Exactly 2 members per crew
    create table(:crew_members, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :crew_id, references(:crews, type: :binary_id, on_delete: :delete_all), null: false
      add :hcp_employee_id, :string, null: false  # HouseCall Pro employee ID
      add :first_name, :string, null: false
      add :last_name, :string, null: false
      add :email, :string
      add :mobile_number, :string
      add :role, :string, null: false  # "lead" or "assistant"
      add :hourly_rate, :decimal, precision: 10, scale: 2
      add :benefits_multiplier, :decimal, precision: 3, scale: 2, default: 1.30
      add :active, :boolean, default: true, null: false

      timestamps(type: :utc_datetime)
    end

    # Constraints for crew member management
    create constraint(:crew_members, :role_check,
      check: "role IN ('lead', 'assistant')")

    # Unique constraints
    create unique_index(:crew_members, [:hcp_employee_id],
      name: :crew_members_unique_hcp_id)
    create unique_index(:crew_members, [:crew_id, :role],
      name: :crew_members_unique_role_per_crew)

    # Performance indexes
    create index(:crew_members, [:crew_id])
    create index(:crew_members, [:active], where: "active = true")

    # Crew time off table
    create table(:crew_time_off, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :crew_id, references(:crews, type: :binary_id, on_delete: :delete_all), null: false
      add :start_date, :date, null: false
      add :end_date, :date, null: false
      add :reason, :string, null: false
      add :created_by, :string, default: "system"
      add :approved, :boolean, default: true, null: false

      timestamps(type: :utc_datetime)
    end

    # Constraints and indexes for time off
    create constraint(:crew_time_off, :date_order_check,
      check: "start_date <= end_date")
    create index(:crew_time_off, [:crew_id, :start_date, :end_date])
    create index(:crew_time_off, [:start_date, :end_date])
  end

  def down do
    drop table(:crew_time_off)
    drop table(:crew_members)
    drop table(:crews)
  end
end
