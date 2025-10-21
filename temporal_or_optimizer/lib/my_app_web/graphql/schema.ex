defmodule MyAppWeb.GraphQL.Schema do
  @moduledoc """
  Complete GraphQL schema for AI-first booking system with territory isolation.

  Features:
  - Territory-specific queries and mutations (TX vs CA)
  - Real-time subscriptions for live updates
  - Complete booking workflow operations
  - Manual dispatch with intelligent suggestions
  - Crew management and scheduling
  - Performance analytics per territory
  - Audit trail queries
  """

  use Absinthe.Schema

  import_types MyAppWeb.GraphQL.Types.{
    BookingTypes,
    CrewTypes,
    CustomerTypes,
    ScheduleTypes,
    AnalyticsTypes,
    AuditTypes
  }

  # ============================================================================
  # ROOT QUERY TYPE
  # ============================================================================

  query do
    # ============================================================================
    # BOOKING QUERIES
    # ============================================================================

    @desc "Get list of bookings with filtering and territory isolation"
    field :bookings, list_of(:booking) do
      arg :filter, :booking_filter
      arg :service_area, :service_area_enum
      arg :date_range, :date_range_input
      arg :status, list_of(:booking_status_enum)
      arg :limit, :integer, default_value: 50
      arg :offset, :integer, default_value: 0

      resolve &BookingResolver.list_bookings/3

      middleware Absinthe.Middleware.Dataloader, MyApp.Bookings
    end

    @desc "Get single booking by ID"
    field :booking, :booking do
      arg :id, non_null(:id)

      resolve &BookingResolver.get_booking/3

      middleware Absinthe.Middleware.Dataloader, MyApp.Bookings
    end

    @desc "Get booking progress for active booking workflows"
    field :booking_progress, :booking_progress do
      arg :booking_id, non_null(:id)

      resolve &BookingResolver.get_booking_progress/3
    end

    # ============================================================================
    # CREW QUERIES
    # ============================================================================

    @desc "Get crews filtered by service area"
    field :crews, list_of(:crew) do
      arg :service_area, :service_area_enum
      arg :active_only, :boolean, default_value: true
      arg :with_availability, :boolean, default_value: false

      resolve &CrewResolver.list_crews/3
    end

    @desc "Get single crew with details"
    field :crew, :crew do
      arg :id, non_null(:id)
      arg :include_schedule, :boolean, default_value: false
      arg :schedule_date, :date

      resolve &CrewResolver.get_crew/3
    end

    @desc "Get crew schedule for specific date"
    field :crew_schedule, :crew_schedule do
      arg :crew_id, non_null(:id)
      arg :date, non_null(:date)

      resolve &CrewResolver.get_schedule/3
    end

    @desc "Get crew performance metrics"
    field :crew_performance, :crew_performance_metrics do
      arg :crew_id, non_null(:id)
      arg :date_range, non_null(:date_range_input)
      arg :include_comparisons, :boolean, default_value: false

      resolve &CrewResolver.get_performance_metrics/3
    end

    # ============================================================================
    # MANUAL DISPATCH QUERIES
    # ============================================================================

    @desc "Get intelligent crew suggestions for manual dispatch"
    field :crew_suggestions, list_of(:crew_suggestion) do
      arg :territory, non_null(:service_area_enum)
      arg :customer_address, non_null(:string)
      arg :service_type, non_null(:string)
      arg :preferred_datetime, non_null(:datetime)
      arg :duration_minutes, non_null(:integer)
      arg :max_suggestions, :integer, default_value: 5

      resolve &ManualDispatchResolver.suggest_crews/3
    end

    @desc "Get timeslot suggestions for specific crew"
    field :timeslot_suggestions, list_of(:timeslot_suggestion) do
      arg :crew_id, non_null(:id)
      arg :date, non_null(:date)
      arg :duration_minutes, non_null(:integer)
      arg :preferred_time_range, :time_range_input

      resolve &ManualDispatchResolver.suggest_timeslots/3
    end

    @desc "Get customer with booking history and context"
    field :customer_with_context, :customer_with_context do
      arg :customer_id, :id
      arg :phone, :string
      arg :email, :string

      resolve &ManualDispatchResolver.get_customer_with_context/3
    end

    @desc "Calculate ETA window for crew to customer address"
    field :eta_calculation, :eta_calculation do
      arg :crew_id, non_null(:id)
      arg :customer_address, non_null(:string)
      arg :appointment_time, non_null(:datetime)

      resolve &ManualDispatchResolver.calculate_eta/3
    end

    # ============================================================================
    # SCHEDULE & AVAILABILITY QUERIES
    # ============================================================================

    @desc "Check availability across multiple crews"
    field :multi_crew_availability, list_of(:crew_availability) do
      arg :service_area, non_null(:service_area_enum)
      arg :date_range, non_null(:date_range_input)
      arg :duration_minutes, non_null(:integer)
      arg :crew_ids, list_of(:id)

      resolve &ScheduleResolver.check_multi_crew_availability/3
    end

    @desc "Get time slot inventory for crew on date"
    field :time_slot_inventory, list_of(:time_slot) do
      arg :crew_id, non_null(:id)
      arg :date, non_null(:date)
      arg :include_blocked, :boolean, default_value: false

      resolve &ScheduleResolver.get_time_slot_inventory/3
    end

    @desc "Get crew time off events"
    field :crew_time_off, list_of(:time_off_event) do
      arg :crew_id, :id
      arg :service_area, :service_area_enum
      arg :date_range, :date_range_input

      resolve &ScheduleResolver.get_crew_time_off/3
    end

    # ============================================================================
    # ROUTE OPTIMIZATION QUERIES
    # ============================================================================

    @desc "Get optimized daily routes for territory"
    field :daily_routes, list_of(:route_summary) do
      arg :service_area, non_null(:service_area_enum)
      arg :date, non_null(:date)
      arg :include_optimization_details, :boolean, default_value: false

      resolve &RouteResolver.get_daily_routes/3
    end

    @desc "Get route optimization history and performance"
    field :route_optimization_history, list_of(:route_optimization_result) do
      arg :service_area, non_null(:service_area_enum)
      arg :date_range, non_null(:date_range_input)
      arg :crew_id, :id

      resolve &RouteResolver.get_optimization_history/3
    end

    # ============================================================================
    # ANALYTICS QUERIES
    # ============================================================================

    @desc "Territory summary analytics"
    field :territory_analytics, :territory_analytics do
      arg :service_area, non_null(:service_area_enum)
      arg :date_range, non_null(:date_range_input)
      arg :include_forecasts, :boolean, default_value: false

      resolve &AnalyticsResolver.territory_summary/3
    end

    @desc "Booking conversion metrics"
    field :booking_conversion_metrics, :booking_conversion_metrics do
      arg :service_area, :service_area_enum
      arg :date_range, non_null(:date_range_input)
      arg :breakdown_by, :conversion_breakdown_enum

      resolve &AnalyticsResolver.booking_conversion_metrics/3
    end

    @desc "Revenue analytics per territory"
    field :revenue_analytics, :revenue_analytics do
      arg :service_area, non_null(:service_area_enum)
      arg :date_range, non_null(:date_range_input)
      arg :group_by, :revenue_group_by_enum, default_value: :daily

      resolve &AnalyticsResolver.revenue_analytics/3
    end

    @desc "AI performance metrics - how well AI booking vs manual"
    field :ai_performance_metrics, :ai_performance_metrics do
      arg :service_area, :service_area_enum
      arg :date_range, non_null(:date_range_input)

      resolve &AnalyticsResolver.ai_performance_metrics/3
    end

    # ============================================================================
    # AUDIT & COMPLIANCE QUERIES
    # ============================================================================

    @desc "Audit trail for specific entity"
    field :audit_trail, list_of(:audit_event) do
      arg :entity_type, non_null(:audit_entity_type_enum)
      arg :entity_id, non_null(:string)
      arg :date_range, :date_range_input
      arg :actor_type, :audit_actor_type_enum
      arg :limit, :integer, default_value: 100

      resolve &AuditResolver.get_audit_trail/3
    end

    @desc "User activity log"
    field :user_activity, list_of(:audit_event) do
      arg :user_id, non_null(:string)
      arg :date_range, non_null(:date_range_input)
      arg :action_types, list_of(:audit_action_type_enum)

      resolve &AuditResolver.get_user_activity/3
    end

    @desc "System health and webhook processing status"
    field :system_health, :system_health do
      resolve &SystemResolver.get_system_health/3
    end

    # ============================================================================
    # WEBHOOK & INTEGRATION QUERIES
    # ============================================================================

    @desc "Webhook processing status"
    field :webhook_processing_status, list_of(:webhook_event_status) do
      arg :date_range, :date_range_input
      arg :event_type, :string
      arg :status, :webhook_status_enum
      arg :service_area, :service_area_enum

      resolve &WebhookResolver.get_webhook_status/3
    end
  end

  # ============================================================================
  # ROOT MUTATION TYPE
  # ============================================================================

  mutation do
    # ============================================================================
    # BOOKING MUTATIONS
    # ============================================================================

    @desc "Create AI-powered booking with intelligent crew selection"
    field :create_booking, :booking_result do
      arg :input, non_null(:booking_input)

      resolve &BookingResolver.create_booking/3

      middleware &build_context/2
    end

    @desc "Create manual booking with human override"
    field :create_manual_booking, :booking_result do
      arg :input, non_null(:manual_booking_input)

      resolve &BookingResolver.create_manual_booking/3
    end

    @desc "Reschedule existing booking"
    field :reschedule_booking, :booking_result do
      arg :booking_id, non_null(:id)
      arg :new_datetime, non_null(:datetime)
      arg :reason, :string
      arg :notify_customer, :boolean, default_value: true

      resolve &BookingResolver.reschedule_booking/3
    end

    @desc "Cancel booking"
    field :cancel_booking, :booking_result do
      arg :booking_id, non_null(:id)
      arg :reason, non_null(:string)
      arg :refund_amount, :decimal
      arg :notify_customer, :boolean, default_value: true

      resolve &BookingResolver.cancel_booking/3
    end

    @desc "Update booking details"
    field :update_booking, :booking_result do
      arg :booking_id, non_null(:id)
      arg :updates, non_null(:booking_update_input)

      resolve &BookingResolver.update_booking/3
    end

    # ============================================================================
    # MANUAL DISPATCH MUTATIONS
    # ============================================================================

    @desc "Create manual job with intelligent suggestions"
    field :create_manual_job, :manual_job_result do
      arg :input, non_null(:manual_job_input)

      resolve &ManualDispatchResolver.create_manual_job/3
    end

    @desc "Assign crew to existing job"
    field :assign_crew_to_job, :crew_assignment_result do
      arg :job_id, non_null(:string)  # HCP job ID
      arg :crew_id, non_null(:id)
      arg :scheduled_start, non_null(:datetime)
      arg :estimated_duration, non_null(:integer)

      resolve &ManualDispatchResolver.assign_crew_to_job/3
    end

    # ============================================================================
    # CREW MANAGEMENT MUTATIONS
    # ============================================================================

    @desc "Create new crew pair"
    field :create_crew_pair, :crew_result do
      arg :input, non_null(:crew_pair_input)

      resolve &CrewResolver.create_crew_pair/3
    end

    @desc "Update crew information"
    field :update_crew, :crew_result do
      arg :crew_id, non_null(:id)
      arg :updates, non_null(:crew_update_input)

      resolve &CrewResolver.update_crew/3
    end

    @desc "Set crew time off"
    field :set_crew_time_off, :time_off_result do
      arg :input, non_null(:crew_time_off_input)

      resolve &CrewResolver.set_time_off/3
    end

    @desc "Update crew home address for routing"
    field :update_crew_home_address, :crew_result do
      arg :crew_id, non_null(:id)
      arg :new_address, non_null(:string)

      resolve &CrewResolver.update_home_address/3
    end

    # ============================================================================
    # SCHEDULE MUTATIONS
    # ============================================================================

    @desc "Block time slots for crew"
    field :block_time_slots, :time_slot_result do
      arg :crew_id, non_null(:id)
      arg :start_datetime, non_null(:datetime)
      arg :end_datetime, non_null(:datetime)
      arg :reason, non_null(:string)

      resolve &ScheduleResolver.block_time_slots/3
    end

    @desc "Generate daily time slot inventory"
    field :generate_daily_inventory, :inventory_generation_result do
      arg :crew_id, non_null(:id)
      arg :date, non_null(:date)
      arg :force_regenerate, :boolean, default_value: false

      resolve &ScheduleResolver.generate_daily_inventory/3
    end

    # ============================================================================
    # ROUTE OPTIMIZATION MUTATIONS
    # ============================================================================

    @desc "Trigger route optimization for territory"
    field :optimize_territory_routes, :route_optimization_result do
      arg :service_area, non_null(:service_area_enum)
      arg :date, non_null(:date)
      arg :force_recalculation, :boolean, default_value: false

      resolve &RouteResolver.optimize_routes/3
    end

    @desc "Override route optimization with manual route"
    field :set_manual_route, :route_override_result do
      arg :crew_id, non_null(:id)
      arg :date, non_null(:date)
      arg :job_sequence, non_null(list_of(:string))  # HCP job IDs in order

      resolve &RouteResolver.set_manual_route/3
    end

    # ============================================================================
    # CUSTOMER MUTATIONS
    # ============================================================================

    @desc "Create customer with AI context"
    field :create_customer_with_context, :customer_result do
      arg :input, non_null(:customer_input)

      resolve &CustomerResolver.create_customer_with_context/3
    end

    @desc "Update customer preferences and context"
    field :update_customer_context, :customer_result do
      arg :customer_id, non_null(:string)
      arg :preferences, :customer_preferences_input
      arg :notes, :string

      resolve &CustomerResolver.update_customer_context/3
    end

    # ============================================================================
    # SYSTEM MUTATIONS
    # ============================================================================

    @desc "Retry failed webhook processing"
    field :retry_webhook_processing, :webhook_retry_result do
      arg :webhook_id, non_null(:string)

      resolve &WebhookResolver.retry_webhook_processing/3
    end

    @desc "Trigger DSPy model retraining"
    field :trigger_dspy_retraining, :dspy_retraining_result do
      arg :service_area, :service_area_enum
      arg :force_retrain, :boolean, default_value: false

      resolve &AIResolver.trigger_dspy_retraining/3
    end

    @desc "Update feature flag configuration"
    field :update_feature_flag, :feature_flag_result do
      arg :flag_name, non_null(:string)
      arg :enabled, non_null(:boolean)
      arg :service_area, :service_area_enum

      resolve &SystemResolver.update_feature_flag/3
    end
  end

  # ============================================================================
  # ROOT SUBSCRIPTION TYPE
  # ============================================================================

  subscription do
    # ============================================================================
    # BOOKING SUBSCRIPTIONS
    # ============================================================================

    @desc "Real-time booking progress updates"
    field :booking_updates, :booking_progress_update do
      arg :booking_id, :id
      arg :service_area, :service_area_enum

      config fn args, %{context: %{current_user: user}} ->
        case args do
          %{booking_id: booking_id} ->
            {:ok, topic: "booking_updates:#{booking_id}"}

          %{service_area: service_area} ->
            {:ok, topic: "territory_bookings:#{service_area}"}

          _ ->
            {:ok, topic: "all_bookings"}
        end
      end
    end

    @desc "Booking status changes"
    field :booking_status_changes, :booking_status_change do
      arg :service_area, :service_area_enum

      config fn args, _info ->
        case args do
          %{service_area: service_area} ->
            {:ok, topic: "booking_status:#{service_area}"}
          _ ->
            {:ok, topic: "booking_status:all"}
        end
      end
    end

    # ============================================================================
    # CREW SCHEDULE SUBSCRIPTIONS
    # ============================================================================

    @desc "Real-time crew schedule updates"
    field :crew_schedule_updates, :crew_schedule_update do
      arg :crew_id, :id
      arg :service_area, :service_area_enum

      config fn args, _info ->
        case args do
          %{crew_id: crew_id} ->
            {:ok, topic: "crew_schedule:#{crew_id}"}

          %{service_area: service_area} ->
            {:ok, topic: "territory_schedules:#{service_area}"}

          _ ->
            {:ok, topic: "all_schedules"}
        end
      end
    end

    @desc "Time slot availability changes"
    field :availability_updates, :availability_update do
      arg :service_area, non_null(:service_area_enum)
      arg :date, :date

      config fn args, _info ->
        topic = case args do
          %{service_area: area, date: date} ->
            "availability:#{area}:#{Date.to_string(date)}"
          %{service_area: area} ->
            "availability:#{area}"
        end

        {:ok, topic: topic}
      end
    end

    # ============================================================================
    # ROUTE OPTIMIZATION SUBSCRIPTIONS
    # ============================================================================

    @desc "Route optimization progress and results"
    field :route_optimization_updates, :route_optimization_update do
      arg :service_area, non_null(:service_area_enum)

      config fn args, _info ->
        {:ok, topic: "route_optimization:#{args.service_area}"}
      end
    end

    # ============================================================================
    # SYSTEM HEALTH SUBSCRIPTIONS
    # ============================================================================

    @desc "System health and performance monitoring"
    field :system_health_updates, :system_health_update do
      config fn _args, %{context: %{current_user: %{role: role}}} ->
        if role in ["admin", "owner"] do
          {:ok, topic: "system_health"}
        else
          {:error, "Unauthorized"}
        end
      end
    end

    @desc "Webhook processing status updates"
    field :webhook_processing_updates, :webhook_processing_update do
      arg :service_area, :service_area_enum

      config fn args, %{context: %{current_user: %{role: role}}} ->
        if role in ["admin", "owner"] do
          topic = case args do
            %{service_area: area} -> "webhook_processing:#{area}"
            _ -> "webhook_processing:all"
          end
          {:ok, topic: topic}
        else
          {:error, "Unauthorized"}
        end
      end
    end

    # ============================================================================
    # TERRITORY-SPECIFIC SUBSCRIPTIONS
    # ============================================================================

    @desc "All territory updates for dashboard"
    field :territory_updates, :territory_update do
      arg :service_area, non_null(:service_area_enum)

      config fn args, _info ->
        {:ok, topic: "territory:#{args.service_area}"}
      end
    end
  end

  # ============================================================================
  # ENUMS
  # ============================================================================

  enum :service_area_enum do
    description "Service area territories"

    value :texas, description: "The Woodlands, TX - 3 crews, light traffic"
    value :california, description: "Orange County, CA - 9 crews, heavy traffic"
  end

  enum :booking_status_enum do
    value :pending
    value :confirmed
    value :in_progress
    value :completed
    value :cancelled
    value :rescheduled
  end

  enum :webhook_status_enum do
    value :pending
    value :processing
    value :completed
    value :failed
  end

  enum :audit_entity_type_enum do
    value :booking
    value :crew
    value :customer
    value :time_slot
    value :route
    value :webhook
  end

  enum :audit_actor_type_enum do
    value :ai_agent
    value :owner
    value :customer
    value :system
    value :webhook
  end

  enum :audit_action_type_enum do
    value :created
    value :updated
    value :cancelled
    value :rescheduled
    value :completed
    value :assigned
  end

  enum :conversion_breakdown_enum do
    value :daily
    value :weekly
    value :by_source
    value :by_service_type
  end

  enum :revenue_group_by_enum do
    value :daily
    value :weekly
    value :monthly
    value :by_crew
    value :by_service_type
  end

  # ============================================================================
  # CONTEXT BUILDER
  # ============================================================================

  defp build_context(resolution, _config) do
    # Add territory isolation context
    resolution
    |> Map.put(:context, Map.put(resolution.context, :territory_aware, true))
  end

  # ============================================================================
  # MIDDLEWARE CONFIGURATION
  # ============================================================================

  def middleware(middleware, field, object) do
    # Add territory filtering middleware for all queries
    middleware = case object.identifier do
      :query ->
        [Absinthe.Middleware.Dataloader | middleware]

      :mutation ->
        [MyAppWeb.Middleware.AuditLogger | middleware] ++
        [MyAppWeb.Middleware.TerritoryValidator | middleware]

      _ ->
        middleware
    end

    # Add rate limiting for mutations
    case field.identifier do
      field when field in [:create_booking, :create_manual_booking] ->
        [MyAppWeb.Middleware.RateLimit | middleware]

      _ ->
        middleware
    end
  end

  def plugins do
    [Absinthe.Middleware.Dataloader | Absinthe.Plugin.defaults()]
  end

  def dataloader() do
    Dataloader.new()
    |> Dataloader.add_source(MyApp.Bookings, MyApp.Bookings.datasource())
    |> Dataloader.add_source(MyApp.Crews, MyApp.Crews.datasource())
    |> Dataloader.add_source(MyApp.Analytics, MyApp.Analytics.datasource())
  end

  def context(ctx) do
    Map.put(ctx, :loader, dataloader())
  end
end
