defmodule ManualDispatch.GraphQL.Types do
  use Absinthe.Schema.Notation

  @desc "Customer with historical context"
  object :customer_with_history do
    field :customer, non_null(:customer)
    field :history, list_of(:booking_history)
    field :preferences, list_of(:string)
    field :notes, list_of(:string)
    field :suggested_service, :string
    field :last_service_date, :datetime
    field :preferred_crew, :string
    field :territory, non_null(:service_area)
  end

  @desc "Intelligent crew suggestion"
  object :crew_suggestion do
    field :crew, non_null(:crew)
    field :total_score, non_null(:decimal)
    field :distance_miles, :decimal
    field :current_availability, non_null(:decimal)
    field :specialization_match, non_null(:decimal)
    field :recommended_slots, list_of(:string)
    field :eta_window, :string
  end

  @desc "ETA calculation with territory specifics"
  object :eta_calculation do
    field :base_travel_minutes, non_null(:integer)
    field :adjusted_travel_minutes, non_null(:integer)
    field :eta_window_minutes, non_null(:integer)
    field :earliest_arrival, non_null(:datetime)
    field :latest_arrival, non_null(:datetime)
    field :confidence_level, non_null(:decimal)
    field :territory_factors, :territory_factors
  end

  object :territory_factors do
    field :traffic_buffer, non_null(:decimal)
    field :peak_hours, non_null(:boolean)
    field :weather_impact, non_null(:decimal)
  end

  @desc "Manual job creation parameters"
  input_object :manual_job_input do
    field :customer_id, non_null(:string)
    field :crew_id, non_null(:string)
    field :appointment_time, non_null(:datetime)
    field :service_duration, non_null(:integer)
    field :service_type, non_null(:string)
    field :customer_address, non_null(:string)
    field :special_instructions, :string
    field :notes, :string
    field :custom_pricing, :boolean
    field :quote, :quote_input
  end

  input_object :quote_input do
    field :base_price, non_null(:decimal)
    field :final_price, non_null(:decimal)
    field :tax_amount, :decimal
  end

  @desc "Crew availability summary for quick checks"
  object :crew_availability_summary do
    field :crew_id, non_null(:string)
    field :territory, non_null(:service_area)
    field :date_range, non_null(:date_range)
    field :availability_summary, non_null(:availability_data)
    field :utilization_percentage, non_null(:decimal)
    field :recommended_slots, list_of(:time_slot)
    field :conflicts, list_of(:conflict_info)
    field :time_off_periods, list_of(:time_off_period)
  end

  object :availability_data do
    field :total_slots, non_null(:integer)
    field :available_slots, non_null(:integer)
    field :booked_slots, non_null(:integer)
    field :blocked_slots, non_null(:integer)
  end

  object :conflict_info do
    field :type, non_null(:string)
    field :description, non_null(:string)
    field :severity, non_null(:string)
    field :suggested_resolution, :string
  end

  object :time_off_period do
    field :start_time, non_null(:datetime)
    field :end_time, non_null(:datetime)
    field :reason, :string
    field :type, non_null(:string)
  end

  @desc "Territory capacity overview for planning"
  object :territory_capacity_overview do
    field :territory, non_null(:service_area)
    field :date_range, non_null(:date_range)
    field :total_capacity, non_null(:integer)
    field :booked_capacity, non_null(:integer)
    field :available_capacity, non_null(:integer)
    field :utilization_percentage, non_null(:decimal)
    field :crew_utilization, list_of(:crew_utilization_data)
    field :peak_days, list_of(:date)
    field :low_capacity_days, list_of(:date)
  end

  object :crew_utilization_data do
    field :crew_id, non_null(:string)
    field :crew_name, non_null(:string)
    field :utilization_percentage, non_null(:decimal)
    field :booked_slots, non_null(:integer)
    field :available_slots, non_null(:integer)
    field :efficiency_score, non_null(:decimal)
  end

  @desc "Customer search result with context"
  object :customer_search_result do
    field :customer, non_null(:customer)
    field :match_score, non_null(:decimal)
    field :match_type, non_null(:string)
    field :last_service_date, :datetime
    field :preferred_crew, :string
    field :service_history_count, non_null(:integer)
  end

  @desc "Manual booking result"
  object :manual_booking_result do
    field :booking_id, non_null(:string)
    field :hcp_job_id, non_null(:string)
    field :appointment_id, non_null(:string)
    field :customer_id, non_null(:string)
    field :crew_id, non_null(:string)
    field :total_price, non_null(:decimal)
    field :created_via, non_null(:string)
    field :status, non_null(:string)
    field :created_at, non_null(:datetime)
  end

  @desc "Date range for queries"
  input_object :date_range_input do
    field :start_date, non_null(:date)
    field :end_date, non_null(:date)
  end

  object :date_range do
    field :start_date, non_null(:date)
    field :end_date, non_null(:date)
  end
end
