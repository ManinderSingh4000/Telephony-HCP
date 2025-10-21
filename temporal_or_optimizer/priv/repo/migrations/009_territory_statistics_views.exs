defmodule MyApp.Repo.Migrations.TerritoryStatisticsViews do
  use Ecto.Migration

  def up do
    # Territory statistics views for business intelligence and reporting

    # Daily territory statistics view
    execute """
    CREATE OR REPLACE VIEW territory_daily_statistics AS
    SELECT
      service_area,
      date_trunc('day', created_at) as date,
      COUNT(*) as total_bookings,
      COUNT(CASE WHEN status = 'booked' THEN 1 END) as confirmed_bookings,
      COUNT(CASE WHEN status = 'cancelled' THEN 1 END) as cancelled_bookings,
      COUNT(CASE WHEN status = 'reserved' THEN 1 END) as reserved_bookings,
      COUNT(CASE WHEN status = 'completed' THEN 1 END) as completed_bookings,
      COUNT(DISTINCT employee_id) as unique_crews_active,
      AVG(dspy_confidence) as avg_dspy_confidence,
      MIN(start_time) as first_booking_time,
      MAX(end_time) as last_booking_time,
      SUM(EXTRACT(EPOCH FROM (end_time - start_time))/60) as total_booked_hours,
      AVG(EXTRACT(EPOCH FROM (end_time - start_time))/60) as avg_booking_duration_minutes,
      COUNT(CASE WHEN EXTRACT(DOW FROM date) IN (0,6) THEN 1 END) as weekend_bookings,
      COUNT(CASE WHEN EXTRACT(DOW FROM date) NOT IN (0,6) THEN 1 END) as weekday_bookings,
      NOW() as last_updated
    FROM time_slots
    WHERE created_at >= CURRENT_DATE - INTERVAL '365 days'
    GROUP BY service_area, date_trunc('day', created_at)
    ORDER BY service_area, date DESC
    """

    # Weekly territory statistics view
    execute """
    CREATE OR REPLACE VIEW territory_weekly_statistics AS
    SELECT
      service_area,
      date_trunc('week', created_at) as week_start,
      date_trunc('week', created_at) + INTERVAL '6 days' as week_end,
      COUNT(*) as total_bookings,
      COUNT(CASE WHEN status = 'booked' THEN 1 END) as confirmed_bookings,
      COUNT(CASE WHEN status = 'cancelled' THEN 1 END) as cancelled_bookings,
      COUNT(DISTINCT employee_id) as unique_crews_active,
      COUNT(DISTINCT date_trunc('day', created_at)) as days_with_bookings,
      AVG(dspy_confidence) as avg_dspy_confidence,
      SUM(EXTRACT(EPOCH FROM (end_time - start_time))/60) as total_booked_hours,
      AVG(EXTRACT(EPOCH FROM (end_time - start_time))/60) as avg_booking_duration_minutes,
      COUNT(CASE WHEN EXTRACT(DOW FROM date) IN (0,6) THEN 1 END) as weekend_bookings,
      COUNT(CASE WHEN EXTRACT(DOW FROM date) NOT IN (0,6) THEN 1 END) as weekday_bookings,
      NOW() as last_updated
    FROM time_slots
    WHERE created_at >= CURRENT_DATE - INTERVAL '52 weeks'
    GROUP BY service_area, date_trunc('week', created_at)
    ORDER BY service_area, week_start DESC
    """

    # Monthly territory statistics view
    execute """
    CREATE OR REPLACE VIEW territory_monthly_statistics AS
    SELECT
      service_area,
      date_trunc('month', created_at) as month,
      COUNT(*) as total_bookings,
      COUNT(CASE WHEN status = 'booked' THEN 1 END) as confirmed_bookings,
      COUNT(CASE WHEN status = 'cancelled' THEN 1 END) as cancelled_bookings,
      COUNT(DISTINCT employee_id) as unique_crews_active,
      COUNT(DISTINCT date_trunc('day', created_at)) as days_with_bookings,
      AVG(dspy_confidence) as avg_dspy_confidence,
      SUM(EXTRACT(EPOCH FROM (end_time - start_time))/60) as total_booked_hours,
      AVG(EXTRACT(EPOCH FROM (end_time - start_time))/60) as avg_booking_duration_minutes,
      COUNT(CASE WHEN EXTRACT(DOW FROM date) IN (0,6) THEN 1 END) as weekend_bookings,
      COUNT(CASE WHEN EXTRACT(DOW FROM date) NOT IN (0,6) THEN 1 END) as weekday_bookings,
      NOW() as last_updated
    FROM time_slots
    WHERE created_at >= CURRENT_DATE - INTERVAL '24 months'
    GROUP BY service_area, date_trunc('month', created_at)
    ORDER BY service_area, month DESC
    """

    # Crew performance statistics view
    execute """
    CREATE OR REPLACE VIEW crew_performance_statistics AS
    SELECT
      crew_id,
      service_area,
      date_trunc('week', created_at) as week,
      COUNT(*) as total_jobs,
      AVG(accuracy_score) as avg_accuracy,
      AVG(actual_duration_minutes) as avg_actual_duration,
      AVG(estimated_duration_minutes) as avg_estimated_duration,
      AVG(CASE WHEN actual_duration_minutes > 0 THEN
        ABS(actual_duration_minutes - estimated_duration_minutes)::float / actual_duration_minutes * 100
        ELSE NULL END) as duration_accuracy_percentage,
      COUNT(CASE WHEN accuracy_score >= 0.8 THEN 1 END) as high_accuracy_jobs,
      COUNT(CASE WHEN accuracy_score < 0.6 THEN 1 END) as low_accuracy_jobs,
      AVG(customer_rating) as avg_customer_rating,
      COUNT(CASE WHEN customer_rating >= 4 THEN 1 END) as high_rating_jobs,
      COUNT(CASE WHEN customer_rating < 3 THEN 1 END) as low_rating_jobs,
      NOW() as last_updated
    FROM job_performance
    WHERE created_at >= CURRENT_DATE - INTERVAL '52 weeks'
    GROUP BY crew_id, service_area, date_trunc('week', created_at)
    ORDER BY crew_id, week DESC
    """

    # Route optimization statistics view
    execute """
    CREATE OR REPLACE VIEW route_optimization_statistics AS
    SELECT
      service_area,
      date_trunc('week', optimization_date) as week,
      COUNT(*) as total_optimizations,
      AVG(efficiency_improvement) as avg_efficiency_improvement,
      SUM(total_travel_time_saved) as total_time_saved_minutes,
      AVG(crews_optimized) as avg_crews_optimized,
      AVG(total_travel_time_original) as avg_original_travel_time,
      AVG(total_travel_time_optimized) as avg_optimized_travel_time,
      AVG(total_distance_original) as avg_original_distance,
      AVG(total_distance_optimized) as avg_optimized_distance,
      SUM(total_distance_saved) as total_distance_saved_miles,
      COUNT(CASE WHEN efficiency_improvement >= 0.2 THEN 1 END) as high_efficiency_optimizations,
      COUNT(CASE WHEN efficiency_improvement < 0.1 THEN 1 END) as low_efficiency_optimizations,
      NOW() as last_updated
    FROM route_optimization_results
    WHERE optimization_date >= CURRENT_DATE - INTERVAL '52 weeks'
    GROUP BY service_area, date_trunc('week', optimization_date)
    ORDER BY service_area, week DESC
    """

    # Feature flag usage statistics view
    execute """
    CREATE OR REPLACE VIEW feature_flag_usage_statistics AS
    SELECT
      name as feature_name,
      service_area,
      COUNT(CASE WHEN enabled THEN 1 END) as enabled_count,
      COUNT(*) as total_count,
      ROUND(COUNT(CASE WHEN enabled THEN 1 END)::float / COUNT(*) * 100, 2) as enabled_percentage,
      AVG(rollout_percentage) as avg_rollout_percentage,
      COUNT(CASE WHEN expires_at IS NOT NULL THEN 1 END) as expiring_flags,
      MAX(updated_at) as last_updated
    FROM feature_flags
    GROUP BY name, service_area
    ORDER BY name, service_area
    """

    # System health statistics view
    execute """
    CREATE OR REPLACE VIEW system_health_statistics AS
    SELECT
      date_trunc('hour', created_at) as hour,
      COUNT(*) as total_events,
      COUNT(CASE WHEN severity = 'error' THEN 1 END) as error_events,
      COUNT(CASE WHEN severity = 'warning' THEN 1 END) as warning_events,
      COUNT(CASE WHEN severity = 'info' THEN 1 END) as info_events,
      COUNT(CASE WHEN severity = 'debug' THEN 1 END) as debug_events,
      COUNT(CASE WHEN severity = 'critical' THEN 1 END) as critical_events,
      AVG(processing_time_ms) as avg_processing_time_ms,
      MAX(processing_time_ms) as max_processing_time_ms,
      MIN(processing_time_ms) as min_processing_time_ms,
      COUNT(CASE WHEN processing_time_ms > 5000 THEN 1 END) as slow_events,
      COUNT(DISTINCT service_area) as territories_active,
      NOW() as last_updated
    FROM audit_events_enhanced
    WHERE created_at >= CURRENT_DATE - INTERVAL '7 days'
    GROUP BY date_trunc('hour', created_at)
    ORDER BY hour DESC
    """

    # Business metrics summary view
    execute """
    CREATE OR REPLACE VIEW business_metrics_summary AS
    SELECT
      'daily' as period_type,
      service_area,
      date as period_start,
      date as period_end,
      total_bookings,
      confirmed_bookings,
      cancelled_bookings,
      unique_crews_active,
      avg_dspy_confidence,
      total_booked_hours,
      avg_booking_duration_minutes,
      weekend_bookings,
      weekday_bookings,
      NOW() as last_updated
    FROM territory_daily_statistics

    UNION ALL

    SELECT
      'weekly' as period_type,
      service_area,
      week_start as period_start,
      week_end as period_end,
      total_bookings,
      confirmed_bookings,
      cancelled_bookings,
      unique_crews_active,
      avg_dspy_confidence,
      total_booked_hours,
      avg_booking_duration_minutes,
      weekend_bookings,
      weekday_bookings,
      NOW() as last_updated
    FROM territory_weekly_statistics

    UNION ALL

    SELECT
      'monthly' as period_type,
      service_area,
      month as period_start,
      (month + INTERVAL '1 month' - INTERVAL '1 day') as period_end,
      total_bookings,
      confirmed_bookings,
      cancelled_bookings,
      unique_crews_active,
      avg_dspy_confidence,
      total_booked_hours,
      avg_booking_duration_minutes,
      weekend_bookings,
      weekday_bookings,
      NOW() as last_updated
    FROM territory_monthly_statistics
    ORDER BY period_type, service_area, period_start DESC
    """

    # Create indexes for the views (on underlying tables)
    create index(:time_slots, [:service_area, :created_at], name: :idx_territory_stats_lookup)
    create index(:job_performance, [:crew_id, :created_at], name: :idx_crew_performance_lookup)
    create index(:route_optimization_results, [:service_area, :optimization_date], name: :idx_route_stats_lookup)

    # Insert system configuration for statistics
    execute """
    INSERT INTO system_configuration (
      id, config_key, config_value, config_type, description, editable,
      environment, created_by, inserted_at, updated_at
    ) VALUES
    (gen_random_uuid(), 'statistics_retention_days', '730', 'integer',
     'Number of days to retain statistics data', true, 'all', 'system', NOW(), NOW()),
    (gen_random_uuid(), 'daily_stats_refresh_hour', '2', 'integer',
     'Hour of day to refresh daily statistics', true, 'all', 'system', NOW(), NOW()),
    (gen_random_uuid(), 'weekly_stats_refresh_day', '0', 'integer',
     'Day of week to refresh weekly statistics (0=Sunday)', true, 'all', 'system', NOW(), NOW()),
    (gen_random_uuid(), 'monthly_stats_refresh_day', '1', 'integer',
     'Day of month to refresh monthly statistics', true, 'all', 'system', NOW(), NOW())
    """
  end

  def down do
    # Drop views in reverse order
    execute "DROP VIEW IF EXISTS business_metrics_summary"
    execute "DROP VIEW IF EXISTS system_health_statistics"
    execute "DROP VIEW IF EXISTS feature_flag_usage_statistics"
    execute "DROP VIEW IF EXISTS route_optimization_statistics"
    execute "DROP VIEW IF EXISTS crew_performance_statistics"
    execute "DROP VIEW IF EXISTS territory_monthly_statistics"
    execute "DROP VIEW IF EXISTS territory_weekly_statistics"
    execute "DROP VIEW IF EXISTS territory_daily_statistics"

    # Drop indexes
    execute "DROP INDEX IF EXISTS idx_route_stats_lookup"
    execute "DROP INDEX IF EXISTS idx_crew_performance_lookup"
    execute "DROP INDEX IF EXISTS idx_territory_stats_lookup"
  end
end
