defmodule MyApp.Repo.Migrations.EnhanceAuditTrail do
  use Ecto.Migration

  def up do
    # Enhanced audit events with more detailed tracking
    create table(:audit_events_enhanced, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :event_type, :string, null: false
      add :event_subtype, :string  # More specific event categorization
      add :entity_type, :string, null: false
      add :entity_id, :string, null: false
      add :entity_display_name, :string  # Human-readable name
      add :actor_type, :string, null: false
      add :actor_id, :string
      add :actor_display_name, :string  # Human-readable actor name
      add :changes, :map  # Before/after state
      add :change_summary, :text  # Human-readable summary of changes
      add :metadata, :map, default: %{}
      add :service_area, :string
      add :ip_address, :inet
      add :user_agent, :text
      add :session_id, :string  # For tracking user sessions
      add :request_id, :string  # For request tracing
      add :correlation_id, :string  # For event correlation
      add :processing_time_ms, :integer  # Performance tracking
      add :error_details, :map  # If the event failed
      add :retry_count, :integer, default: 0
      add :created_at, :utc_datetime, null: false
      add :processed_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    # Enhanced audit constraints
    create constraint(:audit_events_enhanced, :enhanced_audit_service_area_check,
      check: "service_area IS NULL OR service_area IN ('texas', 'california')")
    create constraint(:audit_events_enhanced, :event_subtype_check,
      check: "event_subtype IS NULL OR LENGTH(event_subtype) > 0")

    # Enhanced audit indexes for comprehensive querying
    create index(:audit_events_enhanced, [:entity_type, :entity_id], name: :idx_enhanced_audit_entity)
    create index(:audit_events_enhanced, [:actor_type, :actor_id], name: :idx_enhanced_audit_actor)
    create index(:audit_events_enhanced, [:created_at], name: :idx_enhanced_audit_timestamp)
    create index(:audit_events_enhanced, [:service_area, :created_at], name: :idx_enhanced_audit_territory_time)
    create index(:audit_events_enhanced, [:event_type, :event_subtype], name: :idx_enhanced_audit_event_type)
    create index(:audit_events_enhanced, [:session_id], name: :idx_enhanced_audit_session)
    create index(:audit_events_enhanced, [:request_id], name: :idx_enhanced_audit_request)
    create index(:audit_events_enhanced, [:correlation_id], name: :idx_enhanced_audit_correlation)
    create index(:audit_events_enhanced, [:processing_time_ms], name: :idx_enhanced_audit_performance)

    # Audit event types lookup table
    create table(:audit_event_types, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :event_type, :string, null: false
      add :event_subtype, :string
      add :description, :text
      add :category, :string, null: false  # "booking", "crew", "system", "api"
      add :severity, :string, default: "info"  # "debug", "info", "warning", "error", "critical"
      add :retention_days, :integer, default: 90
      add :active, :boolean, default: true, null: false
      add :metadata, :map, default: %{}

      timestamps(type: :utc_datetime)
    end

    # Audit event types constraints
    create constraint(:audit_event_types, :severity_check,
      check: "severity IN ('debug', 'info', 'warning', 'error', 'critical')")
    create constraint(:audit_event_types, :category_check,
      check: "category IN ('booking', 'crew', 'system', 'api', 'ml', 'optimization')")

    # Unique event type combinations
    create unique_index(:audit_event_types, [:event_type, :event_subtype],
      name: :audit_event_types_unique_combo)
    create index(:audit_event_types, [:category], name: :idx_audit_event_types_category)
    create index(:audit_event_types, [:severity], name: :idx_audit_event_types_severity)
    create index(:audit_event_types, [:active], name: :idx_audit_event_types_active)

    # Insert default audit event types
    execute """
    INSERT INTO audit_event_types (
      id, event_type, event_subtype, description, category, severity,
      retention_days, active, inserted_at, updated_at
    ) VALUES
    -- Booking Events
    (gen_random_uuid(), 'booking', 'created', 'New booking created', 'booking', 'info', 90, true, NOW(), NOW()),
    (gen_random_uuid(), 'booking', 'updated', 'Booking details updated', 'booking', 'info', 90, true, NOW(), NOW()),
    (gen_random_uuid(), 'booking', 'cancelled', 'Booking cancelled', 'booking', 'warning', 90, true, NOW(), NOW()),
    (gen_random_uuid(), 'booking', 'rescheduled', 'Booking rescheduled', 'booking', 'info', 90, true, NOW(), NOW()),
    (gen_random_uuid(), 'booking', 'confirmed', 'Booking confirmed', 'booking', 'info', 90, true, NOW(), NOW()),
    (gen_random_uuid(), 'booking', 'failed', 'Booking creation failed', 'booking', 'error', 90, true, NOW(), NOW()),

    -- Crew Events
    (gen_random_uuid(), 'crew', 'assigned', 'Crew assigned to booking', 'crew', 'info', 90, true, NOW(), NOW()),
    (gen_random_uuid(), 'crew', 'unassigned', 'Crew unassigned from booking', 'crew', 'info', 90, true, NOW(), NOW()),
    (gen_random_uuid(), 'crew', 'availability_updated', 'Crew availability updated', 'crew', 'info', 90, true, NOW(), NOW()),
    (gen_random_uuid(), 'crew', 'route_optimized', 'Crew route optimized', 'crew', 'info', 90, true, NOW(), NOW()),

    -- System Events
    (gen_random_uuid(), 'system', 'feature_flag_changed', 'Feature flag status changed', 'system', 'info', 90, true, NOW(), NOW()),
    (gen_random_uuid(), 'system', 'configuration_updated', 'System configuration updated', 'system', 'info', 90, true, NOW(), NOW()),
    (gen_random_uuid(), 'system', 'health_check_failed', 'Health check failed', 'system', 'error', 90, true, NOW(), NOW()),
    (gen_random_uuid(), 'system', 'maintenance_started', 'Maintenance mode started', 'system', 'warning', 90, true, NOW(), NOW()),
    (gen_random_uuid(), 'system', 'maintenance_ended', 'Maintenance mode ended', 'system', 'info', 90, true, NOW(), NOW()),

    -- API Events
    (gen_random_uuid(), 'api', 'webhook_received', 'Webhook received from external service', 'api', 'info', 90, true, NOW(), NOW()),
    (gen_random_uuid(), 'api', 'webhook_processed', 'Webhook processed successfully', 'api', 'info', 90, true, NOW(), NOW()),
    (gen_random_uuid(), 'api', 'webhook_failed', 'Webhook processing failed', 'api', 'error', 90, true, NOW(), NOW()),
    (gen_random_uuid(), 'api', 'external_api_timeout', 'External API call timed out', 'api', 'warning', 90, true, NOW(), NOW()),
    (gen_random_uuid(), 'api', 'external_api_error', 'External API call failed', 'api', 'error', 90, true, NOW(), NOW()),

    -- ML Events
    (gen_random_uuid(), 'ml', 'model_trained', 'ML model training completed', 'ml', 'info', 90, true, NOW(), NOW()),
    (gen_random_uuid(), 'ml', 'prediction_made', 'ML prediction made', 'ml', 'info', 90, true, NOW(), NOW()),
    (gen_random_uuid(), 'ml', 'prediction_failed', 'ML prediction failed', 'ml', 'error', 90, true, NOW(), NOW()),
    (gen_random_uuid(), 'ml', 'model_accuracy_updated', 'ML model accuracy updated', 'ml', 'info', 90, true, NOW(), NOW()),

    -- Optimization Events
    (gen_random_uuid(), 'optimization', 'route_optimization_started', 'Route optimization started', 'optimization', 'info', 90, true, NOW(), NOW()),
    (gen_random_uuid(), 'optimization', 'route_optimization_completed', 'Route optimization completed', 'optimization', 'info', 90, true, NOW(), NOW()),
    (gen_random_uuid(), 'optimization', 'route_optimization_failed', 'Route optimization failed', 'optimization', 'error', 90, true, NOW(), NOW())
    """

    # Audit data retention policy table
    create table(:audit_retention_policies, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :policy_name, :string, null: false
      add :entity_type, :string, null: false  # "booking", "crew", "system", etc.
      add :service_area, :string
      add :retention_days, :integer, null: false
      add :archive_after_days, :integer  # Move to archive after X days
      add :delete_after_days, :integer   # Delete after X days
      add :active, :boolean, default: true, null: false
      add :metadata, :map, default: %{}

      timestamps(type: :utc_datetime)
    end

    # Audit retention constraints
    create constraint(:audit_retention_policies, :retention_service_area_check,
      check: "service_area IS NULL OR service_area IN ('texas', 'california')")
    create constraint(:audit_retention_policies, :retention_days_check,
      check: "retention_days > 0")

    # Unique retention policies
    create unique_index(:audit_retention_policies, [:policy_name],
      name: :audit_retention_policies_unique_name)
    create index(:audit_retention_policies, [:entity_type], name: :idx_retention_policies_entity)
    create index(:audit_retention_policies, [:active], name: :idx_retention_policies_active)

    # Insert default retention policies
    execute """
    INSERT INTO audit_retention_policies (
      id, policy_name, entity_type, service_area, retention_days,
      archive_after_days, delete_after_days, active, inserted_at, updated_at
    ) VALUES
    (gen_random_uuid(), 'booking_audit_retention', 'booking', NULL, 90, 30, 365, true, NOW(), NOW()),
    (gen_random_uuid(), 'crew_audit_retention', 'crew', NULL, 90, 30, 365, true, NOW(), NOW()),
    (gen_random_uuid(), 'system_audit_retention', 'system', NULL, 90, 30, 365, true, NOW(), NOW()),
    (gen_random_uuid(), 'api_audit_retention', 'api', NULL, 30, 7, 90, true, NOW(), NOW()),
    (gen_random_uuid(), 'ml_audit_retention', 'ml', NULL, 180, 90, 730, true, NOW(), NOW()),
    (gen_random_uuid(), 'optimization_audit_retention', 'optimization', NULL, 180, 90, 730, true, NOW(), NOW())
    """
  end

  def down do
    drop table(:audit_retention_policies)
    drop table(:audit_event_types)
    drop table(:audit_events_enhanced)
  end
end
