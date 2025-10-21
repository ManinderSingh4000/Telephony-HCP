defmodule MyAppWeb.GraphQL.Types do
  @moduledoc """
  GraphQL type definitions for the AI-first booking system.
  Organized by domain to maintain clean separation of concerns.
  """

  use Absinthe.Schema.Notation

  # Define scalar types first
  scalar :datetime do
    description "DateTime in ISO 8601 format"

    serialize &DateTime.to_iso8601/1
    parse fn input ->
      case input do
        %Absinthe.Blueprint.Input.String{value: value} ->
          case DateTime.from_iso8601(value) do
            {:ok, datetime, _} -> {:ok, datetime}
            _ -> :error
          end
        %Absinthe.Blueprint.Input.Null{} -> {:ok, nil}
        _ -> :error
      end
    end
  end

  scalar :date do
    description "Date in ISO 8601 format (YYYY-MM-DD)"

    serialize &Date.to_iso8601/1
    parse fn input ->
      case input do
        %Absinthe.Blueprint.Input.String{value: value} ->
          case Date.from_iso8601(value) do
            {:ok, date} -> {:ok, date}
            _ -> :error
          end
        %Absinthe.Blueprint.Input.Null{} -> {:ok, nil}
        _ -> :error
      end
    end
  end

  scalar :time do
    description "Time in ISO 8601 format (HH:MM:SS)"

    serialize &Time.to_iso8601/1
    parse fn input ->
      case input do
        %Absinthe.Blueprint.Input.String{value: value} ->
          case Time.from_iso8601(value) do
            {:ok, time} -> {:ok, time}
            _ -> :error
          end
        %Absinthe.Blueprint.Input.Null{} -> {:ok, nil}
        _ -> :error
      end
    end
  end

  scalar :decimal do
    description "Decimal number"

    serialize &Decimal.to_string/1
    parse fn input ->
      case input do
        %Absinthe.Blueprint.Input.String{value: value} ->
          case Decimal.parse(value) do
            {decimal, ""} -> {:ok, decimal}
            _ -> :error
          end
        %Absinthe.Blueprint.Input.Float{value: value} ->
          {:ok, Decimal.from_float(value)}
        %Absinthe.Blueprint.Input.Integer{value: value} ->
          {:ok, Decimal.new(value)}
        %Absinthe.Blueprint.Input.Null{} -> {:ok, nil}
        _ -> :error
      end
    end
  end

  scalar :json do
    description "JSON data"

    serialize &Jason.encode!/1
    parse fn input ->
      case input do
        %Absinthe.Blueprint.Input.String{value: value} ->
          case Jason.decode(value) do
            {:ok, data} -> {:ok, data}
            _ -> :error
          end
        %Absinthe.Blueprint.Input.Null{} -> {:ok, nil}
        _ -> :error
      end
    end
  end

  # Define service area enum
  enum :service_area_enum do
    description "Service area territories"

    value :texas, description: "The Woodlands, TX - 3 crews, light traffic"
    value :california, description: "Orange County, CA - 9 crews, heavy traffic"
  end

  # Define common types first
  object :field_error do
    field :field, :string
    field :message, non_null(:string)
    field :code, :string
  end

  input_object :date_range_input do
    field :start_date, non_null(:date)
    field :end_date, non_null(:date)
  end

  # Import all type modules
  import_types MyAppWeb.GraphQL.Types.BookingTypes
  import_types MyAppWeb.GraphQL.Types.CrewTypes
  import_types MyAppWeb.GraphQL.Types.CustomerTypes
  import_types MyAppWeb.GraphQL.Types.ScheduleTypes
  import_types MyAppWeb.GraphQL.Types.AnalyticsTypes
  import_types MyAppWeb.GraphQL.Types.AuditTypes
  import_types MyAppWeb.GraphQL.Types.RouteTypes
  import_types MyAppWeb.GraphQL.Types.ManualDispatchTypes
  import_types MyAppWeb.GraphQL.Types.SystemTypes
end

# ============================================================================
# BOOKING TYPES
# ============================================================================

defmodule MyAppWeb.GraphQL.Types.BookingTypes do
  use Absinthe.Schema.Notation

  # Booking Object Types

  object :booking do
    field :id, non_null(:id)
    field :booking_id, non_null(:string)
    field :status, non_null(:booking_status_enum)
    field :service_area, non_null(:service_area_enum)

    field :customer, :customer do
      resolve fn booking, _args, _resolution ->
        # Simple resolver for customer - in real implementation would fetch from HCP
        {:ok, %{id: booking.customer_id, first_name: "Customer", last_name: "Name"}}
      end
    end

    field :crew, :crew do
      resolve fn booking, _args, _resolution ->
        # Simple resolver for crew - in real implementation would fetch from CrewManagement
        {:ok, %{id: booking.crew_id, name: "Crew #{booking.crew_id}", service_area: booking.service_area}}
      end
    end

    field :service_details, :service_details
    field :scheduling, :booking_scheduling
    field :pricing, :booking_pricing
    field :ai_metadata, :ai_booking_metadata

    field :created_at, non_null(:datetime)
    field :updated_at, non_null(:datetime)
  end

  object :booking_result do
    field :success, non_null(:boolean)
    field :booking, :booking
    field :errors, list_of(:booking_error)
    field :workflow_id, :string
  end

  object :booking_progress do
    field :booking_id, non_null(:string)
    field :current_step, non_null(:string)
    field :steps_completed, list_of(:string)
    field :progress_percentage, non_null(:integer)
    field :estimated_completion, :datetime
    field :metadata, :json
  end

  object :service_details do
    field :service_type, non_null(:string)
    field :description, non_null(:string)
    field :estimated_duration, non_null(:integer)
    field :special_requirements, list_of(:string)
  end

  object :booking_scheduling do
    field :preferred_datetime, :datetime
    field :scheduled_datetime, :datetime
    field :arrival_window_start, :datetime
    field :arrival_window_end, :datetime
    field :route_position, :integer
  end

  object :booking_pricing do
    field :base_price, non_null(:decimal)
    field :tax_amount, non_null(:decimal)
    field :total_amount, non_null(:decimal)
    field :currency, non_null(:string)
    field :quote_id, :string
  end

  object :ai_booking_metadata do
    field :crew_selection_method, :string
    field :confidence_score, :float
    field :alternative_crews, list_of(:crew_suggestion)
    field :route_optimization_used, :boolean
    field :ml_predictions, :json
  end

  # Booking Input Types

  input_object :booking_input do
    field :customer, non_null(:customer_input)
    field :service_type, non_null(:string)
    field :preferred_datetime, non_null(:datetime)
    field :special_requirements, list_of(:string)
    field :duration_override, :integer
    field :crew_preference, :id
  end

  input_object :manual_booking_input do
    field :customer, non_null(:customer_input)
    field :service_type, non_null(:string)
    field :scheduled_datetime, non_null(:datetime)
    field :crew_id, non_null(:id)
    field :duration_minutes, non_null(:integer)
    field :override_ai_suggestions, :boolean
    field :notes, :string
  end

  input_object :booking_update_input do
    field :service_type, :string
    field :special_requirements, list_of(:string)
    field :notes, :string
  end

  input_object :booking_filter do
    field :status, :booking_status_enum
    field :service_type, :string
    field :crew_id, :id
    field :customer_id, :string
    field :date_from, :date
    field :date_to, :date
  end

  object :booking_error do
    field :field, :string
    field :message, non_null(:string)
    field :code, :string
  end

  # Enums

  enum :booking_status_enum do
    value :pending
    value :confirmed
    value :in_progress
    value :completed
    value :cancelled
    value :rescheduled
  end
end

# ============================================================================
# CREW TYPES
# ============================================================================

defmodule MyAppWeb.GraphQL.Types.CrewTypes do
  use Absinthe.Schema.Notation

  object :crew do
    field :id, non_null(:id)
    field :name, non_null(:string)
    field :service_area, non_null(:service_area_enum)
    field :home_address, non_null(:string)
    field :active, non_null(:boolean)

    field :members, list_of(:crew_member) do
      resolve fn crew, _args, _resolution ->
        # Simple resolver for crew members - in real implementation would fetch from CrewManagement
        {:ok, [
          %{
            id: "1",
            hcp_employee_id: "emp_123",
            first_name: "John",
            last_name: "Doe",
            role: :lead,
            hourly_rate: Decimal.new("25.00"),
            benefits_multiplier: Decimal.new("1.2")
          }
        ]}
      end
    end

    field :current_schedule, :crew_schedule do
      arg :date, :date
      resolve &CrewResolver.get_current_schedule/3
    end

    field :performance_metrics, :crew_performance_metrics do
      arg :date_range, :date_range_input
      resolve &CrewResolver.get_performance_metrics/3
    end

    field :created_at, non_null(:datetime)
    field :updated_at, non_null(:datetime)
  end

  object :crew_member do
    field :id, non_null(:id)
    field :hcp_employee_id, non_null(:string)
    field :first_name, non_null(:string)
    field :last_name, non_null(:string)
    field :role, non_null(:crew_role_enum)
    field :hourly_rate, :decimal
    field :benefits_multiplier, :decimal
  end

  object :crew_schedule do
    field :crew_id, non_null(:id)
    field :date, non_null(:date)
    field :jobs, list_of(:scheduled_job)
    field :time_off, list_of(:time_off_event)
    field :utilization_percentage, :float
    field :route_optimization, :route_summary
  end

  object :scheduled_job do
    field :hcp_job_id, non_null(:string)
    field :customer_name, non_null(:string)
    field :customer_address, non_null(:string)
    field :start_time, non_null(:datetime)
    field :end_time, non_null(:datetime)
    field :duration_minutes, non_null(:integer)
    field :route_position, :integer
    field :service_type, :string
    field :status, :string
  end

  object :crew_suggestion do
    field :crew, non_null(:crew)
    field :confidence_score, non_null(:float)
    field :travel_time_minutes, :integer
    field :travel_distance_miles, :float
    field :availability_score, :float
    field :experience_score, :float
    field :recommendation_reason, :string
  end

  object :crew_availability do
    field :crew, non_null(:crew)
    field :available_slots, list_of(:available_time_slot)
    field :utilization_percentage, :float
    field :next_available_datetime, :datetime
  end

  object :available_time_slot do
    field :start_time, non_null(:datetime)
    field :end_time, non_null(:datetime)
    field :duration_minutes, non_null(:integer)
  end

  object :crew_performance_metrics do
    field :crew_id, non_null(:id)
    field :total_jobs, :integer
    field :completed_jobs, :integer
    field :cancelled_jobs, :integer
    field :average_rating, :float
    field :utilization_percentage, :float
    field :efficiency_score, :float
    field :revenue_generated, :decimal
    field :date_range, :date_range_input
  end

  # Input types
  input_object :crew_pair_input do
    field :name, non_null(:string)
    field :service_area, non_null(:service_area_enum)
    field :home_address, non_null(:string)
    field :lead_employee_hcp_id, non_null(:string)
    field :assistant_employee_hcp_id, non_null(:string)
    field :lead_hourly_rate, :decimal
    field :assistant_hourly_rate, :decimal
  end

  input_object :crew_update_input do
    field :name, :string
    field :home_address, :string
    field :active, :boolean
  end

  input_object :crew_time_off_input do
    field :crew_id, non_null(:id)
    field :start_date, non_null(:date)
    field :end_date, non_null(:date)
    field :reason, :string
    field :all_day, :boolean
  end

  object :crew_result do
    field :success, non_null(:boolean)
    field :crew, :crew
    field :errors, list_of(:field_error)
  end

  object :time_off_result do
    field :success, non_null(:boolean)
    field :time_off_event, :time_off_event
    field :errors, list_of(:field_error)
  end

  enum :crew_role_enum do
    value :lead
    value :assistant
  end
end

# ============================================================================
# CUSTOMER TYPES
# ============================================================================

defmodule MyAppWeb.GraphQL.Types.CustomerTypes do
  use Absinthe.Schema.Notation

  object :customer do
    field :id, non_null(:string)  # HCP customer ID
    field :first_name, non_null(:string)
    field :last_name, non_null(:string)
    field :email, :string
    field :phone, :string
    field :addresses, list_of(:customer_address)
    field :preferences, :customer_preferences
    field :created_at, :datetime
  end

  object :customer_with_context do
    field :customer, non_null(:customer)
    field :booking_history, list_of(:historical_booking)
    field :preferences, :customer_preferences
    field :ai_context, :customer_ai_context
    field :total_bookings, :integer
    field :total_revenue, :decimal
    field :average_satisfaction, :float
  end

  object :customer_address do
    field :id, :string
    field :street, non_null(:string)
    field :city, non_null(:string)
    field :state, non_null(:string)
    field :zip, non_null(:string)
    field :type, :string
  end

  object :customer_preferences do
    field :preferred_crew_id, :id
    field :preferred_time_of_day, :string
    field :special_instructions, :string
    field :communication_preference, :string
    field :service_frequency, :string
  end

  object :customer_ai_context do
    field :sentiment_score, :float
    field :booking_patterns, list_of(:string)
    field :service_preferences, list_of(:string)
    field :predicted_satisfaction, :float
    field :churn_risk_score, :float
  end

  object :historical_booking do
    field :booking_id, non_null(:string)
    field :service_type, non_null(:string)
    field :scheduled_date, non_null(:date)
    field :completion_status, :string
    field :satisfaction_rating, :integer
    field :crew_name, :string
  end

  input_object :customer_input do
    field :first_name, non_null(:string)
    field :last_name, non_null(:string)
    field :email, :string
    field :phone, non_null(:string)
    field :address, non_null(:address_input)
  end

  input_object :address_input do
    field :street, non_null(:string)
    field :city, non_null(:string)
    field :state, non_null(:string)
    field :zip, non_null(:string)
  end

  input_object :customer_preferences_input do
    field :preferred_crew_id, :id
    field :preferred_time_of_day, :string
    field :special_instructions, :string
    field :communication_preference, :string
  end

  object :customer_result do
    field :success, non_null(:boolean)
    field :customer, :customer
    field :errors, list_of(:field_error)
  end
end

# ============================================================================
# SCHEDULE TYPES
# ============================================================================

defmodule MyAppWeb.GraphQL.Types.ScheduleTypes do
  use Absinthe.Schema.Notation

  object :time_slot do
    field :id, non_null(:id)
    field :crew_id, non_null(:id)
    field :date, non_null(:date)
    field :start_time, non_null(:time)
    field :end_time, non_null(:time)
    field :duration_minutes, non_null(:integer)
    field :status, non_null(:time_slot_status_enum)
    field :slot_type, non_null(:time_slot_type_enum)
    field :booking_info, :time_slot_booking_info
  end

  object :time_slot_booking_info do
    field :hcp_job_id, :string
    field :customer_name, :string
    field :customer_address, :string
    field :service_type, :string
    field :estimated_duration, :integer
  end

  object :time_off_event do
    field :id, non_null(:id)
    field :crew_id, non_null(:id)
    field :event_name, non_null(:string)
    field :start_datetime, non_null(:datetime)
    field :end_datetime, non_null(:datetime)
    field :all_day, non_null(:boolean)
    field :recurring, non_null(:boolean)
    field :source, :string
  end

  object :timeslot_suggestion do
    field :suggested_time, non_null(:datetime)
    field :confidence_score, non_null(:float)
    field :reasoning, :string
    field :alternative_times, list_of(:datetime)
    field :route_impact, :route_impact_analysis
  end

  object :route_impact_analysis do
    field :travel_time_change, :integer
    field :route_efficiency_score, :float
    field :total_jobs_in_route, :integer
  end

  object :eta_calculation do
    field :estimated_arrival, non_null(:datetime)
    field :window_start, non_null(:datetime)
    field :window_end, non_null(:datetime)
    field :travel_time_minutes, :integer
    field :confidence_level, :string
    field :traffic_conditions, :string
  end

  enum :time_slot_status_enum do
    value :available
    value :reserved
    value :booked
    value :blocked
  end

  enum :time_slot_type_enum do
    value :work_hours
    value :break
    value :travel_buffer
  end

  input_object :time_range_input do
    field :start_time, non_null(:time)
    field :end_time, non_null(:time)
  end

  object :time_slot_result do
    field :success, non_null(:boolean)
    field :time_slots, list_of(:time_slot)
    field :errors, list_of(:field_error)
  end

  object :inventory_generation_result do
    field :success, non_null(:boolean)
    field :slots_created, :integer
    field :date, :date
    field :crew_id, :id
  end
end

# ============================================================================
# ANALYTICS TYPES
# ============================================================================

defmodule MyAppWeb.GraphQL.Types.AnalyticsTypes do
  use Absinthe.Schema.Notation

  object :territory_analytics do
    field :service_area, non_null(:service_area_enum)
    field :date_range, :date_range_input
    field :total_bookings, :integer
    field :completed_bookings, :integer
    field :cancelled_bookings, :integer
    field :total_revenue, :decimal
    field :average_booking_value, :decimal
    field :crew_utilization, :float
    field :customer_satisfaction, :float
    field :ai_automation_rate, :float
    field :forecasts, :territory_forecasts
  end

  object :territory_forecasts do
    field :next_week_bookings, :integer
    field :next_month_revenue, :decimal
    field :crew_demand_forecast, :float
    field :peak_demand_dates, list_of(:date)
  end

  object :booking_conversion_metrics do
    field :total_inquiries, :integer
    field :successful_bookings, :integer
    field :conversion_rate, :float
    field :breakdown_by, :conversion_breakdown_enum
    field :ai_vs_manual_conversion, :ai_manual_comparison
  end

  object :ai_manual_comparison do
    field :ai_conversion_rate, :float
    field :manual_conversion_rate, :float
    field :ai_average_time_to_book, :integer
    field :manual_average_time_to_book, :integer
  end

  object :revenue_analytics do
    field :service_area, :service_area_enum
    field :date_range, :date_range_input
    field :total_revenue, :decimal
    field :daily_revenue, list_of(:daily_revenue)
    field :top_performing_crews, list_of(:crew_revenue)
    field :service_type_breakdown, list_of(:service_type_revenue)
    field :growth_percentage, :float
  end

  object :daily_revenue do
    field :date, :date
    field :revenue, :decimal
    field :booking_count, :integer
    field :average_booking_value, :decimal
  end

  object :crew_revenue do
    field :crew, :crew
    field :total_revenue, :decimal
    field :booking_count, :integer
    field :average_booking_value, :decimal
  end

  object :service_type_revenue do
    field :service_type, :string
    field :revenue, :decimal
    field :booking_count, :integer
    field :percentage_of_total, :float
  end

  object :ai_performance_metrics do
    field :service_area, :service_area_enum
    field :date_range, :date_range_input
    field :ai_booking_success_rate, :float
    field :manual_booking_success_rate, :float
    field :ai_crew_selection_accuracy, :float
    field :ai_duration_estimation_accuracy, :float
    field :customer_satisfaction_ai, :float
    field :customer_satisfaction_manual, :float
    field :efficiency_improvement_percentage, :float
  end

  # Enums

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
end

# ============================================================================
# AUDIT TYPES
# ============================================================================

defmodule MyAppWeb.GraphQL.Types.AuditTypes do
  use Absinthe.Schema.Notation

  object :audit_event do
    field :id, non_null(:id)
    field :entity_type, non_null(:audit_entity_type_enum)
    field :entity_id, non_null(:string)
    field :action, non_null(:audit_action_type_enum)
    field :actor_type, non_null(:audit_actor_type_enum)
    field :actor_id, :string
    field :service_area, :service_area_enum
    field :old_values, :json
    field :new_values, :json
    field :metadata, :json
    field :created_at, non_null(:datetime)
  end

  object :system_health do
    field :status, non_null(:string)
    field :database_health, :health_component
    field :external_apis_health, :health_component
    field :webhook_processing_health, :health_component
    field :ai_services_health, :health_component
    field :last_updated, non_null(:datetime)
  end

  object :health_component do
    field :status, non_null(:string)
    field :response_time_ms, :integer
    field :error_rate, :float
    field :last_error, :string
    field :uptime_percentage, :float
  end

  object :webhook_event_status do
    field :webhook_id, non_null(:string)
    field :event_type, non_null(:string)
    field :status, non_null(:webhook_status_enum)
    field :service_area, :service_area_enum
    field :processing_attempts, :integer
    field :last_error, :string
    field :created_at, non_null(:datetime)
    field :processed_at, :datetime
  end

  object :webhook_retry_result do
    field :success, non_null(:boolean)
    field :webhook_id, :string
    field :new_status, :webhook_status_enum
    field :message, :string
  end

  object :dspy_retraining_result do
    field :success, non_null(:boolean)
    field :model_version, :string
    field :training_samples_used, :integer
    field :accuracy_improvement, :float
    field :message, :string
  end

  object :feature_flag_result do
    field :success, non_null(:boolean)
    field :flag_name, :string
    field :enabled, :boolean
    field :service_area, :service_area_enum
    field :message, :string
  end

  # Enums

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

  enum :webhook_status_enum do
    value :pending
    value :processing
    value :completed
    value :failed
  end
end

# ============================================================================
# ROUTE TYPES
# ============================================================================

defmodule MyAppWeb.GraphQL.Types.RouteTypes do
  use Absinthe.Schema.Notation

  object :route_summary do
    field :crew_id, non_null(:id)
    field :date, non_null(:date)
    field :total_distance_miles, :float
    field :total_duration_minutes, :integer
    field :fuel_cost_estimate, :decimal
    field :efficiency_score, :float
    field :jobs, list_of(:route_job)
    field :optimization_applied, :boolean
  end

  object :route_job do
    field :hcp_job_id, non_null(:string)
    field :customer_name, non_null(:string)
    field :customer_address, non_null(:string)
    field :scheduled_start, non_null(:datetime)
    field :estimated_duration, non_null(:integer)
    field :travel_time_to_next, :integer
    field :route_position, non_null(:integer)
  end

  object :route_optimization_result do
    field :id, non_null(:id)
    field :service_area, non_null(:service_area_enum)
    field :date, non_null(:date)
    field :crew_id, non_null(:id)
    field :original_distance_miles, :float
    field :optimized_distance_miles, :float
    field :distance_saved_percentage, :float
    field :original_duration_minutes, :integer
    field :optimized_duration_minutes, :integer
    field :time_saved_percentage, :float
    field :optimization_algorithm, :string
    field :created_at, non_null(:datetime)
  end

  object :route_optimization_update do
    field :service_area, non_null(:service_area_enum)
    field :date, non_null(:date)
    field :status, non_null(:string)
    field :progress_percentage, :integer
    field :current_step, :string
    field :estimated_completion, :datetime
    field :optimization_result, :route_optimization_result
  end

  object :route_override_result do
    field :success, non_null(:boolean)
    field :crew_id, :id
    field :date, :date
    field :manual_sequence_applied, :boolean
    field :message, :string
  end

  object :system_health_update do
    field :timestamp, non_null(:datetime)
    field :component, non_null(:string)
    field :status, non_null(:string)
    field :message, :string
    field :metrics, :json
  end

  object :webhook_processing_update do
    field :service_area, :service_area_enum
    field :timestamp, non_null(:datetime)
    field :processed_count, :integer
    field :failed_count, :integer
    field :queue_size, :integer
    field :processing_rate, :float
  end

  object :territory_update do
    field :service_area, non_null(:service_area_enum)
    field :timestamp, non_null(:datetime)
    field :update_type, non_null(:string)
    field :data, :json
    field :affected_entities, list_of(:string)
  end
end

# ============================================================================
# MANUAL DISPATCH TYPES
# ============================================================================

defmodule MyAppWeb.GraphQL.Types.ManualDispatchTypes do
  use Absinthe.Schema.Notation

  object :manual_job_result do
    field :success, non_null(:boolean)
    field :job_id, :string
    field :crew_suggestions, list_of(:crew_suggestion)
    field :timeslot_suggestions, list_of(:timeslot_suggestion)
    field :errors, list_of(:field_error)
  end

  object :crew_assignment_result do
    field :success, non_null(:boolean)
    field :job_id, :string
    field :crew_id, :id
    field :scheduled_start, :datetime
    field :message, :string
  end

  object :booking_progress_update do
    field :booking_id, non_null(:string)
    field :previous_step, :string
    field :current_step, non_null(:string)
    field :progress_percentage, non_null(:integer)
    field :timestamp, non_null(:datetime)
    field :metadata, :json
  end

  object :booking_status_change do
    field :booking_id, non_null(:string)
    field :previous_status, :booking_status_enum
    field :new_status, non_null(:booking_status_enum)
    field :changed_by, :string
    field :timestamp, non_null(:datetime)
    field :reason, :string
  end

  object :crew_schedule_update do
    field :crew_id, non_null(:id)
    field :date, non_null(:date)
    field :update_type, non_null(:string)
    field :affected_slots, list_of(:time_slot)
    field :timestamp, non_null(:datetime)
  end

  object :availability_update do
    field :service_area, non_null(:service_area_enum)
    field :date, :date
    field :crew_id, :id
    field :available_slots_changed, list_of(:time_slot)
    field :timestamp, non_null(:datetime)
  end

  input_object :manual_job_input do
    field :customer, non_null(:customer_input)
    field :service_type, non_null(:string)
    field :preferred_date, non_null(:date)
    field :preferred_time_range, :time_range_input
    field :duration_minutes, non_null(:integer)
    field :territory, non_null(:service_area_enum)
    field :special_requirements, list_of(:string)
  end
end

# ============================================================================
# SYSTEM TYPES
# ============================================================================

defmodule MyAppWeb.GraphQL.Types.SystemTypes do
  use Absinthe.Schema.Notation

  object :system_health_update do
    field :timestamp, non_null(:datetime)
    field :component, non_null(:string)
    field :status, non_null(:string)
    field :message, :string
    field :metrics, :json
  end

  object :webhook_processing_update do
    field :service_area, :service_area_enum
    field :timestamp, non_null(:datetime)
    field :processed_count, :integer
    field :failed_count, :integer
    field :queue_size, :integer
    field :processing_rate, :float
  end

  object :territory_update do
    field :service_area, non_null(:service_area_enum)
    field :timestamp, non_null(:datetime)
    field :update_type, non_null(:string)
    field :data, :json
    field :affected_entities, list_of(:string)
  end
end

# ============================================================================
# COMMON TYPES
# ============================================================================

defmodule MyAppWeb.GraphQL.Types.CommonTypes do
  use Absinthe.Schema.Notation

  input_object :date_range_input do
    field :start_date, non_null(:date)
    field :end_date, non_null(:date)
  end

  object :field_error do
    field :field, :string
    field :message, non_null(:string)
    field :code, :string
  end
end

# ============================================================================
# SERVICE AREA ENUM
# ============================================================================

defmodule MyAppWeb.GraphQL.Types.ServiceAreaEnum do
  use Absinthe.Schema.Notation

  enum :service_area_enum do
    description "Service area territories"

    value :texas, description: "The Woodlands, TX - 3 crews, light traffic"
    value :california, description: "Orange County, CA - 9 crews, heavy traffic"
  end
end
