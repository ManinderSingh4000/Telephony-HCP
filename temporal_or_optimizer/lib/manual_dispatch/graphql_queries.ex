defmodule ManualDispatch.GraphQL.Queries do
  use Absinthe.Schema.Notation

  @desc "Manual dispatch queries for human-in-the-loop operations"
  object :manual_dispatch_queries do
    @desc "Get customer with complete historical context"
    field :customer_with_history, :customer_with_history do
      arg :customer_id, non_null(:string)

      resolve fn args, _info ->
        ManualDispatch.get_customer_with_history(args.customer_id)
      end
    end

    @desc "Get intelligent crew suggestions for specific timeslot"
    field :crew_suggestions, list_of(:crew_suggestion) do
      arg :territory, non_null(:service_area)
      arg :datetime, non_null(:datetime)
      arg :service_duration, non_null(:integer)

      resolve fn args, _info ->
        ManualDispatch.suggest_crew_for_timeslot(
          to_string(args.territory),
          args.datetime,
          args.service_duration
        )
      end
    end

    @desc "Calculate ETA window for crew and customer"
    field :eta_calculation, :eta_calculation do
      arg :crew_id, non_null(:string)
      arg :customer_address, non_null(:string)
      arg :appointment_time, non_null(:datetime)

      resolve fn args, _info ->
        ManualDispatch.calculate_eta_window(
          args.crew_id,
          args.customer_address,
          args.appointment_time
        )
      end
    end

    @desc "Search customers with fuzzy matching"
    field :customer_search, list_of(:customer_search_result) do
      arg :search_query, non_null(:string)
      arg :territory, :service_area

      resolve fn args, _info ->
        territory = if args.territory, do: to_string(args.territory), else: nil
        ManualDispatch.search_customers(args.search_query, territory)
      end
    end

    @desc "Get crew availability summary for date range"
    field :crew_availability_summary, :crew_availability_summary do
      arg :crew_id, non_null(:string)
      arg :date_range, non_null(:date_range_input)

      resolve fn args, _info ->
        ManualDispatch.check_crew_quick_availability(args.crew_id, args.date_range)
      end
    end

    @desc "Get territory capacity overview for planning"
    field :territory_capacity_overview, :territory_capacity_overview do
      arg :territory, non_null(:service_area)
      arg :date_range, non_null(:date_range_input)

      resolve fn args, _info ->
        ManualDispatch.get_territory_capacity_overview(
          to_string(args.territory),
          args.date_range
        )
      end
    end

    @desc "Get available time slots for specific crew"
    field :crew_available_timeslots, list_of(:time_slot) do
      arg :crew_id, non_null(:string)
      arg :date, non_null(:date)
      arg :service_duration, non_null(:integer)

      resolve fn args, _info ->
        ManualDispatch.suggest_timeslots_for_crew(
          args.crew_id,
          args.date,
          args.service_duration
        )
      end
    end

    @desc "Get manual dispatch statistics"
    field :manual_dispatch_stats, :manual_dispatch_stats do
      arg :territory, :service_area
      arg :date_range, :date_range_input

      resolve fn args, _info ->
        territory = if args.territory, do: to_string(args.territory), else: nil
        date_range = args.date_range || %{start_date: Date.utc_today(), end_date: Date.utc_today()}

        calculate_manual_dispatch_stats(territory, date_range)
      end
    end
  end

  @desc "Manual dispatch statistics"
  object :manual_dispatch_stats do
    field :total_manual_bookings, non_null(:integer)
    field :successful_bookings, non_null(:integer)
    field :failed_bookings, non_null(:integer)
    field :average_booking_time_minutes, non_null(:decimal)
    field :most_active_crew, :string
    field :top_service_types, list_of(:service_type_stat)
    field :territory_breakdown, list_of(:territory_stat)
  end

  object :service_type_stat do
    field :service_type, non_null(:string)
    field :count, non_null(:integer)
    field :percentage, non_null(:decimal)
  end

  object :territory_stat do
    field :territory, non_null(:service_area)
    field :bookings, non_null(:integer)
    field :percentage, non_null(:decimal)
  end

  # Helper function to calculate manual dispatch statistics
  defp calculate_manual_dispatch_stats(territory, date_range) do
    # This would query the database for manual dispatch statistics
    # For now, return mock data
    {:ok, %{
      total_manual_bookings: 42,
      successful_bookings: 38,
      failed_bookings: 4,
      average_booking_time_minutes: Decimal.new("8.5"),
      most_active_crew: "crew_123",
      top_service_types: [
        %{service_type: "deep_clean", count: 15, percentage: Decimal.new("35.7")},
        %{service_type: "standard_clean", count: 12, percentage: Decimal.new("28.6")},
        %{service_type: "move_out_clean", count: 8, percentage: Decimal.new("19.0")}
      ],
      territory_breakdown: [
        %{territory: :texas, bookings: 18, percentage: Decimal.new("42.9")},
        %{territory: :california, bookings: 24, percentage: Decimal.new("57.1")}
      ]
    }}
  end
end
