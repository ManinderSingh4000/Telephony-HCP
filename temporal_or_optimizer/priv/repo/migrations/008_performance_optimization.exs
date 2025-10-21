defmodule MyApp.Repo.Migrations.PerformanceOptimization do
  use Ecto.Migration

  def up do
    # Create indexes for performance-critical queries
    # These are additional indexes beyond the basic ones already created

    # Performance indexes for time slots - Most critical for booking operations
    create index(:time_slots, [:service_area, :date, :status, :start_time],
      name: :idx_time_slots_booking_query)
    create index(:time_slots, [:employee_id, :date, :status],
      name: :idx_time_slots_crew_availability)
    create index(:time_slots, [:job_id, :status],
      name: :idx_time_slots_job_status)
    create index(:time_slots, [:reservation_id, :reservation_expires_at],
      name: :idx_time_slots_reservation_lookup)

    # Performance indexes for employees
    create index(:employees, [:service_area, :active, :skills],
      name: :idx_employees_crew_selection, using: :gin)
    create index(:employees, [:last_synced_at],
      name: :idx_employees_sync_time)

    # Performance indexes for audit events - Partitioning preparation
    create index(:audit_events, [:created_at, :service_area],
      name: :idx_audit_events_partitioning)
    create index(:audit_events, [:entity_type, :event_type, :created_at],
      name: :idx_audit_events_analytics)

    # Performance indexes for job performance - ML training queries
    create index(:job_performance, [:service_area, :created_at, :accuracy_score],
      name: :idx_job_performance_ml_training)
    create index(:job_performance, [:crew_id, :service_type, :created_at],
      name: :idx_job_performance_crew_analytics)

    # Performance indexes for route optimization
    create index(:daily_routes, [:service_area, :service_date, :route_position],
      name: :idx_daily_routes_optimization)
    create index(:route_optimization_results, [:service_area, :optimization_date, :efficiency_improvement],
      name: :idx_route_optimization_analytics)

    # Create materialized views for performance
    execute """
    CREATE MATERIALIZED VIEW territory_daily_stats AS
    SELECT
      service_area,
      date_trunc('day', created_at) as date,
      COUNT(*) as total_bookings,
      COUNT(CASE WHEN status = 'booked' THEN 1 END) as confirmed_bookings,
      COUNT(CASE WHEN status = 'cancelled' THEN 1 END) as cancelled_bookings,
      AVG(dspy_confidence) as avg_dspy_confidence,
      COUNT(DISTINCT employee_id) as crews_active,
      NOW() as last_updated
    FROM time_slots
    WHERE created_at >= CURRENT_DATE - INTERVAL '30 days'
    GROUP BY service_area, date_trunc('day', created_at)
    """

    execute """
    CREATE MATERIALIZED VIEW crew_performance_summary AS
    SELECT
      crew_id,
      service_area,
      date_trunc('week', created_at) as week,
      COUNT(*) as total_jobs,
      AVG(accuracy_score) as avg_accuracy,
      AVG(actual_duration_minutes) as avg_actual_duration,
      AVG(estimated_duration_minutes) as avg_estimated_duration,
      NOW() as last_updated
    FROM job_performance
    WHERE created_at >= CURRENT_DATE - INTERVAL '90 days'
    GROUP BY crew_id, service_area, date_trunc('week', created_at)
    """

    execute """
    CREATE MATERIALIZED VIEW route_optimization_summary AS
    SELECT
      service_area,
      date_trunc('week', optimization_date) as week,
      COUNT(*) as total_optimizations,
      AVG(efficiency_improvement) as avg_efficiency_improvement,
      SUM(total_travel_time_saved) as total_time_saved_minutes,
      AVG(crews_optimized) as avg_crews_optimized,
      NOW() as last_updated
    FROM route_optimization_results
    WHERE optimization_date >= CURRENT_DATE - INTERVAL '90 days'
    GROUP BY service_area, date_trunc('week', optimization_date)
    """

    # Create indexes on materialized views
    execute "CREATE INDEX idx_territory_daily_stats_lookup ON territory_daily_stats(service_area, date)"
    execute "CREATE INDEX idx_crew_performance_summary_lookup ON crew_performance_summary(crew_id, week)"
    execute "CREATE INDEX idx_route_optimization_summary_lookup ON route_optimization_summary(service_area, week)"

    # Create function for automatic partition creation
    execute """
    CREATE OR REPLACE FUNCTION create_monthly_partition(table_name text, partition_date date)
    RETURNS void AS $$
    DECLARE
      partition_name text;
      start_date date;
      end_date date;
    BEGIN
      partition_name := table_name || '_' || to_char(partition_date, 'YYYY_MM');
      start_date := date_trunc('month', partition_date);
      end_date := start_date + INTERVAL '1 month';

      EXECUTE format('
        CREATE TABLE IF NOT EXISTS %I (
          LIKE %I INCLUDING ALL,
          CHECK (created_at >= %L AND created_at < %L)
        ) INHERITS (%I)',
        partition_name, table_name, start_date, end_date, table_name
      );

      EXECUTE format('CREATE INDEX IF NOT EXISTS %I ON %I (created_at)',
        partition_name || '_created_at', partition_name);
      EXECUTE format('CREATE INDEX IF NOT EXISTS %I ON %I (service_area)',
        partition_name || '_service_area', partition_name);
    END;
    $$ LANGUAGE plpgsql;
    """

    # Create initial partitions for audit_events (next 12 months)
    execute """
    DO $$
    DECLARE
      current_date date := CURRENT_DATE;
      i integer;
    BEGIN
      FOR i IN 0..11 LOOP
        PERFORM create_monthly_partition('audit_events', current_date + (i || ' months')::interval);
      END LOOP;
    END $$;
    """

    # Create function for automatic partition cleanup
    execute """
    CREATE OR REPLACE FUNCTION cleanup_old_partitions(table_name text, retention_months integer)
    RETURNS void AS $$
    DECLARE
      cutoff_date date;
      partition_name text;
      partition_date date;
    BEGIN
      cutoff_date := CURRENT_DATE - (retention_months || ' months')::interval;

      -- Drop partitions older than retention period
      FOR partition_name IN
        SELECT tablename
        FROM pg_tables
        WHERE tablename LIKE table_name || '_%'
        AND tablename < table_name || '_' || to_char(cutoff_date, 'YYYY_MM')
      LOOP
        EXECUTE format('DROP TABLE IF EXISTS %I', partition_name);
      END LOOP;
    END;
    $$ LANGUAGE plpgsql;
    """

    # Create scheduled job for partition maintenance
    execute """
    CREATE OR REPLACE FUNCTION maintain_audit_partitions()
    RETURNS void AS $$
    BEGIN
      -- Create next month's partition
      PERFORM create_monthly_partition('audit_events', CURRENT_DATE + INTERVAL '1 month');

      -- Cleanup partitions older than 12 months
      PERFORM cleanup_old_partitions('audit_events', 12);
    END;
    $$ LANGUAGE plpgsql;
    """

    # Insert system configuration for partition maintenance
    execute """
    INSERT INTO system_configuration (
      id, config_key, config_value, config_type, description, editable,
      environment, created_by, inserted_at, updated_at
    ) VALUES
    (gen_random_uuid(), 'audit_partition_retention_months', '12', 'integer',
     'Number of months to retain audit event partitions', true, 'all', 'system', NOW(), NOW()),
    (gen_random_uuid(), 'performance_stats_refresh_interval_hours', '1', 'integer',
     'Hours between materialized view refresh for performance stats', true, 'all', 'system', NOW(), NOW())
    """
  end

  def down do
    # Drop materialized views
    execute "DROP MATERIALIZED VIEW IF EXISTS route_optimization_summary"
    execute "DROP MATERIALIZED VIEW IF EXISTS crew_performance_summary"
    execute "DROP MATERIALIZED VIEW IF EXISTS territory_daily_stats"

    # Drop performance indexes (reverse order of creation)
    execute "DROP INDEX IF EXISTS idx_route_optimization_analytics"
    execute "DROP INDEX IF EXISTS idx_daily_routes_optimization"
    execute "DROP INDEX IF EXISTS idx_job_performance_crew_analytics"
    execute "DROP INDEX IF EXISTS idx_job_performance_ml_training"
    execute "DROP INDEX IF EXISTS idx_audit_events_analytics"
    execute "DROP INDEX IF EXISTS idx_audit_events_partitioning"
    execute "DROP INDEX IF EXISTS idx_employees_sync_time"
    execute "DROP INDEX IF EXISTS idx_employees_crew_selection"
    execute "DROP INDEX IF EXISTS idx_time_slots_reservation_lookup"
    execute "DROP INDEX IF EXISTS idx_time_slots_job_status"
    execute "DROP INDEX IF EXISTS idx_time_slots_crew_availability"
    execute "DROP INDEX IF EXISTS idx_time_slots_booking_query"
  end
end
