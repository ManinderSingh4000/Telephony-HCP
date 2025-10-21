defmodule MyApp.Repo.Migrations.CreateBusinessConfiguration do
  use Ecto.Migration

  def up do
    # Business hours template per territory
    create table(:business_hours, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :service_area, :string, null: false  # "texas", "california"
      add :day_of_week, :integer, null: false  # 0 = Sunday, 6 = Saturday
      add :start_time, :time, null: false
      add :end_time, :time, null: false
      add :active, :boolean, default: true, null: false

      timestamps(type: :utc_datetime)
    end

    # Business hours constraints
    create constraint(:business_hours, :bh_service_area_check,
      check: "service_area IN ('texas', 'california')")
    create constraint(:business_hours, :bh_day_of_week_check,
      check: "day_of_week >= 0 AND day_of_week <= 6")

    # Unique business hours per territory per day
    create unique_index(:business_hours, [:service_area, :day_of_week],
      name: :business_hours_unique_territory_day)

    # Territory configuration table - Store territory-specific settings
    create table(:territory_configuration, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :service_area, :string, null: false
      add :max_crews, :integer, null: false
      add :max_jobs_per_day, :integer, null: false
      add :max_jobs_per_crew, :integer, default: 4, null: false
      add :default_eta_window_minutes, :integer, null: false
      add :traffic_buffer_multiplier, :decimal, precision: 3, scale: 2, null: false
      add :service_radius_miles, :integer, null: false
      add :peak_hours, {:array, :integer}, default: []
      add :configuration, :map, default: %{}  # Additional territory settings
      add :active, :boolean, default: true, null: false

      timestamps(type: :utc_datetime)
    end

    # Territory config constraints
    create constraint(:territory_configuration, :tc_service_area_check,
      check: "service_area IN ('texas', 'california')")

    # Unique territory configuration
    create unique_index(:territory_configuration, [:service_area],
      name: :territory_configuration_unique_area)

    # Insert default territory configurations
    execute """
    INSERT INTO territory_configuration (
      id, service_area, max_crews, max_jobs_per_day, max_jobs_per_crew,
      default_eta_window_minutes, traffic_buffer_multiplier, service_radius_miles,
      peak_hours, configuration, inserted_at, updated_at
    ) VALUES
    (
      gen_random_uuid(), 'texas', 3, 12, 4,
      35, 1.20, 25,
      ARRAY[7, 8, 17, 18],
      '{"description": "The Woodlands operations", "timezone": "America/Chicago"}',
      NOW(), NOW()
    ),
    (
      gen_random_uuid(), 'california', 9, 30, 4,
      52, 1.50, 20,
      ARRAY[7, 8, 9, 16, 17, 18, 19],
      '{"description": "Orange County operations", "timezone": "America/Los_Angeles"}',
      NOW(), NOW()
    )
    """

    # Insert default business hours for both territories
    execute """
    INSERT INTO business_hours (
      id, service_area, day_of_week, start_time, end_time, active, inserted_at, updated_at
    ) VALUES
    -- Texas business hours (Monday-Friday 8AM-5PM, Saturday 8AM-2PM)
    (gen_random_uuid(), 'texas', 1, '08:00:00', '17:00:00', true, NOW(), NOW()),
    (gen_random_uuid(), 'texas', 2, '08:00:00', '17:00:00', true, NOW(), NOW()),
    (gen_random_uuid(), 'texas', 3, '08:00:00', '17:00:00', true, NOW(), NOW()),
    (gen_random_uuid(), 'texas', 4, '08:00:00', '17:00:00', true, NOW(), NOW()),
    (gen_random_uuid(), 'texas', 5, '08:00:00', '17:00:00', true, NOW(), NOW()),
    (gen_random_uuid(), 'texas', 6, '08:00:00', '14:00:00', true, NOW(), NOW()),

    -- California business hours (Monday-Friday 7AM-6PM, Saturday 8AM-4PM)
    (gen_random_uuid(), 'california', 1, '07:00:00', '18:00:00', true, NOW(), NOW()),
    (gen_random_uuid(), 'california', 2, '07:00:00', '18:00:00', true, NOW(), NOW()),
    (gen_random_uuid(), 'california', 3, '07:00:00', '18:00:00', true, NOW(), NOW()),
    (gen_random_uuid(), 'california', 4, '07:00:00', '18:00:00', true, NOW(), NOW()),
    (gen_random_uuid(), 'california', 5, '07:00:00', '18:00:00', true, NOW(), NOW()),
    (gen_random_uuid(), 'california', 6, '08:00:00', '16:00:00', true, NOW(), NOW())
    """
  end

  def down do
    drop table(:territory_configuration)
    drop table(:business_hours)
  end
end
