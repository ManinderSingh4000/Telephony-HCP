defmodule MyApp.Repo.Migrations.CreateRouteOptimization do
  use Ecto.Migration

  def up do
    # Daily routes table - Store confirmed routes per crew per day
    create table(:daily_routes, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :crew_id, :string, null: false
      add :service_date, :date, null: false
      add :service_area, :string, null: false
      add :hcp_job_id, :string, null: false
      add :route_position, :integer, null: false  # 1, 2, 3, 4
      add :start_time, :utc_datetime, null: false
      add :estimated_duration, :integer, null: false  # minutes
      add :customer_address, :text
      add :confirmed_at, :utc_datetime, null: false
      add :metadata, :map, default: %{}  # Store optimization details

      timestamps(type: :utc_datetime)
    end

    # Route constraints
    create constraint(:daily_routes, :route_service_area_check,
      check: "service_area IN ('texas', 'california')")
    create constraint(:daily_routes, :route_position_check,
      check: "route_position >= 1 AND route_position <= 4")

    # Unique constraint - one job per crew per position per day
    create unique_index(:daily_routes, [:crew_id, :service_date, :route_position],
      name: :daily_routes_unique_position)

    # Route indexes
    create index(:daily_routes, [:crew_id, :service_date], name: :idx_daily_routes_crew_date)
    create index(:daily_routes, [:service_area, :service_date], name: :idx_daily_routes_territory_date)
    create index(:daily_routes, [:hcp_job_id], name: :idx_daily_routes_hcp_job)

    # Route optimization results table - Store OR-Tools optimization outcomes
    create table(:route_optimization_results, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :service_area, :string, null: false
      add :optimization_date, :date, null: false
      add :crews_optimized, :integer, null: false
      add :successful_optimizations, :integer, null: false
      add :failed_optimizations, :integer, null: false
      add :optimization_results, :map  # Detailed results from OR-Tools
      add :total_travel_time_saved, :integer  # minutes saved across all crews
      add :efficiency_improvement, :decimal, precision: 5, scale: 3

      timestamps(type: :utc_datetime)
    end

    # Optimization results constraints
    create constraint(:route_optimization_results, :optimization_service_area_check,
      check: "service_area IN ('texas', 'california')")

    # Optimization results indexes
    create unique_index(:route_optimization_results, [:service_area, :optimization_date],
      name: :route_optimization_unique_territory_date)
    create index(:route_optimization_results, [:created_at], name: :idx_optimization_results_time)

    # Route performance table - Learn from actual vs estimated times
    create table(:route_performance, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :crew_id, :string, null: false
      add :service_date, :date, null: false
      add :service_area, :string, null: false
      add :actual_duration_minutes, :integer, null: false
      add :estimated_duration_minutes, :integer
      add :actual_travel_time_minutes, :integer
      add :estimated_travel_time_minutes, :integer
      add :accuracy_score, :decimal, precision: 5, scale: 3
      add :recorded_at, :utc_datetime, null: false

      timestamps(type: :utc_datetime)
    end

    # Route performance constraints
    create constraint(:route_performance, :route_perf_service_area_check,
      check: "service_area IN ('texas', 'california')")

    # Route performance indexes
    create index(:route_performance, [:crew_id, :service_date], name: :idx_route_perf_crew_date)
    create index(:route_performance, [:service_area, :recorded_at], name: :idx_route_perf_territory_time)
    create index(:route_performance, [:accuracy_score], name: :idx_route_perf_accuracy)
  end

  def down do
    drop table(:route_performance)
    drop table(:route_optimization_results)
    drop table(:daily_routes)
  end
end
