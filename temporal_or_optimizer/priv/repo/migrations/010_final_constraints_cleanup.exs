defmodule MyApp.Repo.Migrations.FinalConstraintsCleanup do
  use Ecto.Migration

  def up do
    # Final constraints and cleanup for production readiness

    # Add foreign key constraints for data integrity
    alter table(:time_slots) do
      modify :employee_id, references(:employees, type: :binary_id, on_delete: :restrict), null: false
      modify :crew_id, references(:crews, type: :binary_id, on_delete: :restrict), null: false
    end

    # Add foreign key constraints for audit events
    alter table(:audit_events) do
      modify :entity_id, references(:time_slots, type: :binary_id, on_delete: :cascade), null: false
    end

    # Add foreign key constraints for job performance
    alter table(:job_performance) do
      modify :crew_id, references(:crews, type: :binary_id, on_delete: :restrict), null: false
      modify :time_slot_id, references(:time_slots, type: :binary_id, on_delete: :cascade), null: false
    end

    # Add foreign key constraints for route optimization
    alter table(:daily_routes) do
      modify :crew_id, references(:crews, type: :binary_id, on_delete: :cascade), null: false
      modify :time_slot_id, references(:time_slots, type: :binary_id, on_delete: :cascade), null: false
    end

    alter table(:route_optimization_results) do
      modify :service_area, references(:territory_configuration, column: :service_area, on_delete: :restrict), null: false
    end

    # Add unique constraints to prevent duplicates
    create unique_index(:time_slots, [:job_id], name: :idx_time_slots_job_unique, where: "job_id IS NOT NULL")
    create unique_index(:time_slots, [:reservation_id], name: :idx_time_slots_reservation_unique, where: "reservation_id IS NOT NULL")
    create unique_index(:employees, [:external_id], name: :idx_employees_external_unique, where: "external_id IS NOT NULL")

    # Add check constraints for data validation
    execute "ALTER TABLE time_slots ADD CONSTRAINT check_time_slots_duration CHECK (end_time > start_time)"
    execute "ALTER TABLE time_slots ADD CONSTRAINT check_time_slots_confidence CHECK (dspy_confidence >= 0 AND dspy_confidence <= 1)"
    execute "ALTER TABLE job_performance ADD CONSTRAINT check_job_performance_accuracy CHECK (accuracy_score >= 0 AND accuracy_score <= 1)"
    execute "ALTER TABLE job_performance ADD CONSTRAINT check_job_performance_rating CHECK (customer_rating >= 1 AND customer_rating <= 5)"
    execute "ALTER TABLE route_optimization_results ADD CONSTRAINT check_efficiency_improvement CHECK (efficiency_improvement >= 0 AND efficiency_improvement <= 1)"

    # Add triggers for automatic timestamp updates
    execute """
    CREATE OR REPLACE FUNCTION update_updated_at_column()
    RETURNS TRIGGER AS $$
    BEGIN
      NEW.updated_at = NOW();
      RETURN NEW;
    END;
    $$ LANGUAGE plpgsql;
    """

    # Create triggers for all tables with updated_at columns
    execute """
    CREATE TRIGGER update_time_slots_updated_at
      BEFORE UPDATE ON time_slots
      FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
    """

    execute """
    CREATE TRIGGER update_employees_updated_at
      BEFORE UPDATE ON employees
      FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
    """

    execute """
    CREATE TRIGGER update_crews_updated_at
      BEFORE UPDATE ON crews
      FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
    """

    execute """
    CREATE TRIGGER update_audit_events_updated_at
      BEFORE UPDATE ON audit_events
      FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
    """

    execute """
    CREATE TRIGGER update_job_performance_updated_at
      BEFORE UPDATE ON job_performance
      FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
    """

    execute """
    CREATE TRIGGER update_feature_flags_updated_at
      BEFORE UPDATE ON feature_flags
      FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
    """

    execute """
    CREATE TRIGGER update_system_configuration_updated_at
      BEFORE UPDATE ON system_configuration
      FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
    """

    # Create function for data archival
    execute """
    CREATE OR REPLACE FUNCTION archive_old_data(retention_days integer)
    RETURNS TABLE(archived_table text, archived_count bigint) AS $$
    DECLARE
      cutoff_date date;
      archive_table_name text;
      row_count bigint;
    BEGIN
      cutoff_date := CURRENT_DATE - (retention_days || ' days')::interval;

      -- Archive old audit events
      archive_table_name := 'audit_events_archive_' || to_char(CURRENT_DATE, 'YYYY_MM');

      EXECUTE format('
        CREATE TABLE IF NOT EXISTS %I (
          LIKE audit_events INCLUDING ALL
        )', archive_table_name
      );

      EXECUTE format('
        INSERT INTO %I SELECT * FROM audit_events WHERE created_at < %L',
        archive_table_name, cutoff_date
      );

      GET DIAGNOSTICS row_count = ROW_COUNT;

      EXECUTE format('DELETE FROM audit_events WHERE created_at < %L', cutoff_date);

      RETURN QUERY SELECT 'audit_events'::text, row_count;

      -- Archive old job performance data
      archive_table_name := 'job_performance_archive_' || to_char(CURRENT_DATE, 'YYYY_MM');

      EXECUTE format('
        CREATE TABLE IF NOT EXISTS %I (
          LIKE job_performance INCLUDING ALL
        )', archive_table_name
      );

      EXECUTE format('
        INSERT INTO %I SELECT * FROM job_performance WHERE created_at < %L',
        archive_table_name, cutoff_date
      );

      GET DIAGNOSTICS row_count = ROW_COUNT;

      EXECUTE format('DELETE FROM job_performance WHERE created_at < %L', cutoff_date);

      RETURN QUERY SELECT 'job_performance'::text, row_count;
    END;
    $$ LANGUAGE plpgsql;
    """

    # Create function for database maintenance
    execute """
    CREATE OR REPLACE FUNCTION perform_database_maintenance()
    RETURNS TABLE(operation text, result text) AS $$
    BEGIN
      -- Update statistics
      PERFORM pg_stat_reset();
      RETURN QUERY SELECT 'statistics_reset'::text, 'completed'::text;

      -- Vacuum and analyze all tables
      PERFORM vacuum_analyze_all_tables();
      RETURN QUERY SELECT 'vacuum_analyze'::text, 'completed'::text;

      -- Reindex all tables
      PERFORM reindex_all_tables();
      RETURN QUERY SELECT 'reindex_all'::text, 'completed'::text;

      -- Update materialized views
      REFRESH MATERIALIZED VIEW territory_daily_stats;
      REFRESH MATERIALIZED VIEW crew_performance_summary;
      REFRESH MATERIALIZED VIEW route_optimization_summary;
      RETURN QUERY SELECT 'materialized_views_refresh'::text, 'completed'::text;
    END;
    $$ LANGUAGE plpgsql;
    """

    # Create helper function for vacuum and analyze
    execute """
    CREATE OR REPLACE FUNCTION vacuum_analyze_all_tables()
    RETURNS void AS $$
    DECLARE
      table_record record;
    BEGIN
      FOR table_record IN
        SELECT schemaname, tablename
        FROM pg_tables
        WHERE schemaname = 'public'
        AND tablename NOT LIKE '%archive%'
      LOOP
        EXECUTE format('VACUUM ANALYZE %I.%I',
          table_record.schemaname, table_record.tablename);
      END LOOP;
    END;
    $$ LANGUAGE plpgsql;
    """

    # Create helper function for reindexing
    execute """
    CREATE OR REPLACE FUNCTION reindex_all_tables()
    RETURNS void AS $$
    DECLARE
      index_record record;
    BEGIN
      FOR index_record IN
        SELECT schemaname, indexname
        FROM pg_indexes
        WHERE schemaname = 'public'
        AND indexname NOT LIKE '%archive%'
      LOOP
        EXECUTE format('REINDEX INDEX %I.%I',
          index_record.schemaname, index_record.indexname);
      END LOOP;
    END;
    $$ LANGUAGE plpgsql;
    """

    # Insert final system configuration
    execute """
    INSERT INTO system_configuration (
      id, config_key, config_value, config_type, description, editable,
      environment, created_by, inserted_at, updated_at
    ) VALUES
    (gen_random_uuid(), 'database_maintenance_interval_hours', '24', 'integer',
     'Hours between database maintenance operations', true, 'all', 'system', NOW(), NOW()),
    (gen_random_uuid(), 'data_archival_retention_days', '365', 'integer',
     'Days before data is archived to separate tables', true, 'all', 'system', NOW(), NOW()),
    (gen_random_uuid(), 'enable_foreign_key_constraints', 'true', 'boolean',
     'Enable foreign key constraints for data integrity', true, 'all', 'system', NOW(), NOW()),
    (gen_random_uuid(), 'enable_check_constraints', 'true', 'boolean',
     'Enable check constraints for data validation', true, 'all', 'system', NOW(), NOW()),
    (gen_random_uuid(), 'enable_auto_triggers', 'true', 'boolean',
     'Enable automatic timestamp update triggers', true, 'all', 'system', NOW(), NOW())
    """
  end

  def down do
    # Drop triggers
    execute "DROP TRIGGER IF EXISTS update_system_configuration_updated_at ON system_configuration"
    execute "DROP TRIGGER IF EXISTS update_feature_flags_updated_at ON feature_flags"
    execute "DROP TRIGGER IF EXISTS update_job_performance_updated_at ON job_performance"
    execute "DROP TRIGGER IF EXISTS update_audit_events_updated_at ON audit_events"
    execute "DROP TRIGGER IF EXISTS update_crews_updated_at ON crews"
    execute "DROP TRIGGER IF EXISTS update_employees_updated_at ON employees"
    execute "DROP TRIGGER IF EXISTS update_time_slots_updated_at ON time_slots"

    # Drop functions
    execute "DROP FUNCTION IF EXISTS reindex_all_tables()"
    execute "DROP FUNCTION IF EXISTS vacuum_analyze_all_tables()"
    execute "DROP FUNCTION IF EXISTS perform_database_maintenance()"
    execute "DROP FUNCTION IF EXISTS archive_old_data(integer)"
    execute "DROP FUNCTION IF EXISTS update_updated_at_column()"

    # Drop check constraints
    execute "ALTER TABLE time_slots DROP CONSTRAINT IF EXISTS check_time_slots_duration"
    execute "ALTER TABLE time_slots DROP CONSTRAINT IF EXISTS check_time_slots_confidence"
    execute "ALTER TABLE job_performance DROP CONSTRAINT IF EXISTS check_job_performance_accuracy"
    execute "ALTER TABLE job_performance DROP CONSTRAINT IF EXISTS check_job_performance_rating"
    execute "ALTER TABLE route_optimization_results DROP CONSTRAINT IF EXISTS check_efficiency_improvement"

    # Drop unique indexes
    execute "DROP INDEX IF EXISTS idx_time_slots_reservation_unique"
    execute "DROP INDEX IF EXISTS idx_time_slots_job_unique"
    execute "DROP INDEX IF EXISTS idx_employees_external_unique"

    # Drop foreign key constraints
    alter table(:route_optimization_results) do
      modify :service_area, :string, null: false
    end

    alter table(:daily_routes) do
      modify :crew_id, :binary_id, null: false
      modify :time_slot_id, :binary_id, null: false
    end

    alter table(:job_performance) do
      modify :crew_id, :binary_id, null: false
      modify :time_slot_id, :binary_id, null: false
    end

    alter table(:audit_events) do
      modify :entity_id, :string, null: false
    end

    alter table(:time_slots) do
      modify :employee_id, :binary_id, null: false
      modify :crew_id, :binary_id, null: false
    end
  end
end
