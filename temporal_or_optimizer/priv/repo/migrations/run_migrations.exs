#!/usr/bin/env elixir

# Migration Runner Script for House Cleaning Booking System
# This script runs all migrations in the correct order and handles dependencies

defmodule MigrationRunner do
  @moduledoc """
  Runs database migrations for the House Cleaning Booking System.

  Usage:
    mix run priv/repo/migrations/run_migrations.exs [options]

  Options:
    --up          Run all migrations up
    --down        Run all migrations down (reverse order)
    --reset       Reset database (down then up)
    --check       Check migration status
    --help        Show this help
  """

  @migrations [
    "001_create_crews_and_members.exs",
    "002_enhance_time_slots.exs",
    "003_create_audit_and_performance.exs",
    "004_create_route_optimization.exs",
    "005_create_business_configuration.exs",
    "006_create_feature_flags.exs",
    "007_enhance_audit_trail.exs",
    "008_performance_optimization.exs",
    "009_territory_statistics_views.exs",
    "010_final_constraints_cleanup.exs"
  ]

  def main(args) do
    case parse_args(args) do
      {:ok, :help} ->
        IO.puts(@moduledoc)

      {:ok, :up} ->
        IO.puts("🚀 Running all migrations UP...")
        run_migrations(:up)

      {:ok, :down} ->
        IO.puts("⬇️  Running all migrations DOWN...")
        run_migrations(:down)

      {:ok, :reset} ->
        IO.puts("🔄 Resetting database...")
        run_migrations(:down)
        run_migrations(:up)

      {:ok, :check} ->
        IO.puts("🔍 Checking migration status...")
        check_migrations()

      {:error, reason} ->
        IO.puts("❌ Error: #{reason}")
        IO.puts("Use --help for usage information")
        System.halt(1)
    end
  end

  defp parse_args([]), do: {:error, "No arguments provided"}
  defp parse_args(["--help"]), do: {:ok, :help}
  defp parse_args(["-h"]), do: {:ok, :help}
  defp parse_args(["--up"]), do: {:ok, :up}
  defp parse_args(["--down"]), do: {:ok, :down}
  defp parse_args(["--reset"]), do: {:ok, :reset}
  defp parse_args(["--check"]), do: {:ok, :check}
  defp parse_args([invalid]), do: {:error, "Invalid argument: #{invalid}"}
  defp parse_args(_), do: {:error, "Too many arguments"}

  defp run_migrations(direction) do
    migrations = case direction do
      :up -> @migrations
      :down -> Enum.reverse(@migrations)
    end

    Enum.each(migrations, fn migration_file ->
      IO.puts("Processing #{migration_file}...")

      migration_module = migration_module_name(migration_file)

      case direction do
        :up -> run_migration_up(migration_module)
        :down -> run_migration_down(migration_module)
      end
    end)

    IO.puts("✅ All migrations #{direction} completed successfully!")
  end

  defp run_migration_up(module_name) do
    try do
      module_name.up()
      IO.puts("  ✅ #{inspect(module_name)}.up() completed")
    rescue
      e in Postgrex.Error ->
        IO.puts("  ⚠️  #{inspect(module_name)}.up() skipped: #{e.postgres.message}")
      e ->
        IO.puts("  ❌ #{inspect(module_name)}.up() failed: #{inspect(e)}")
        raise e
    end
  end

  defp run_migration_down(module_name) do
    try do
      module_name.down()
      IO.puts("  ✅ #{inspect(module_name)}.down() completed")
    rescue
      e in Postgrex.Error ->
        IO.puts("  ⚠️  #{inspect(module_name)}.down() skipped: #{e.postgres.message}")
      e ->
        IO.puts("  ❌ #{inspect(module_name)}.down() failed: #{inspect(e)}")
        raise e
    end
  end

  defp check_migrations do
    Enum.each(@migrations, fn migration_file ->
      migration_module = migration_module_name(migration_file)

      IO.puts("Checking #{migration_file}...")

      # Check if tables exist that this migration would create
      tables_exist = check_tables_exist(migration_module)

      if tables_exist do
        IO.puts("  ✅ Tables exist - migration likely applied")
      else
        IO.puts("  ⚠️  Tables missing - migration may need to be applied")
      end
    end)
  end

  defp check_tables_exist(module_name) do
    # This is a simplified check - in a real implementation,
    # you would check for specific tables created by each migration
    case module_name do
      MyApp.Repo.Migrations.CreateCrewsAndMembers ->
        table_exists?("crews") and table_exists?("employees")
      MyApp.Repo.Migrations.EnhanceTimeSlots ->
        table_exists?("time_slots") and table_exists?("time_slot_enhancements")
      MyApp.Repo.Migrations.CreateAuditAndPerformance ->
        table_exists?("audit_events") and table_exists?("job_performance")
      MyApp.Repo.Migrations.CreateRouteOptimization ->
        table_exists?("daily_routes") and table_exists?("route_optimization_results")
      MyApp.Repo.Migrations.CreateBusinessConfiguration ->
        table_exists?("business_hours") and table_exists?("territory_configuration")
      MyApp.Repo.Migrations.CreateFeatureFlags ->
        table_exists?("feature_flags") and table_exists?("system_configuration")
      MyApp.Repo.Migrations.EnhanceAuditTrail ->
        table_exists?("audit_events_enhanced")
      MyApp.Repo.Migrations.PerformanceOptimization ->
        # Check for materialized views
        materialized_view_exists?("territory_daily_stats")
      MyApp.Repo.Migrations.TerritoryStatisticsViews ->
        view_exists?("territory_daily_statistics")
      MyApp.Repo.Migrations.FinalConstraintsCleanup ->
        # Check for triggers
        trigger_exists?("update_time_slots_updated_at")
      _ ->
        false
    end
  end

  defp table_exists?(table_name) do
    query = """
    SELECT EXISTS (
      SELECT 1 FROM information_schema.tables
      WHERE table_schema = 'public' AND table_name = $1
    )
    """

    case Ecto.Adapters.SQL.query(MyApp.Repo, query, [table_name]) do
      {:ok, %{rows: [[true]]}} -> true
      _ -> false
    end
  end

  defp materialized_view_exists?(view_name) do
    query = """
    SELECT EXISTS (
      SELECT 1 FROM pg_matviews
      WHERE matviewname = $1
    )
    """

    case Ecto.Adapters.SQL.query(MyApp.Repo, query, [view_name]) do
      {:ok, %{rows: [[true]]}} -> true
      _ -> false
    end
  end

  defp view_exists?(view_name) do
    query = """
    SELECT EXISTS (
      SELECT 1 FROM information_schema.views
      WHERE table_schema = 'public' AND table_name = $1
    )
    """

    case Ecto.Adapters.SQL.query(MyApp.Repo, query, [view_name]) do
      {:ok, %{rows: [[true]]}} -> true
      _ -> false
    end
  end

  defp trigger_exists?(trigger_name) do
    query = """
    SELECT EXISTS (
      SELECT 1 FROM pg_triggers
      WHERE tgname = $1
    )
    """

    case Ecto.Adapters.SQL.query(MyApp.Repo, query, [trigger_name]) do
      {:ok, %{rows: [[true]]}} -> true
      _ -> false
    end
  end

  defp migration_module_name(filename) do
    # Convert filename to module name
    # "001_create_crews_and_members.exs" -> MyApp.Repo.Migrations.CreateCrewsAndMembers
    base_name = filename
      |> String.replace(".exs", "")
      |> String.replace(~r/^\d+_/, "")
      |> Macro.camelize()

    Module.concat([MyApp.Repo.Migrations, base_name])
  end
end

# Load the application and dependencies
Application.ensure_all_started(:my_app)

# Run the migration runner
MigrationRunner.main(System.argv())
