defmodule ManualDispatch.GraphQL.Mutations do
  use Absinthe.Schema.Notation

  @desc "Manual dispatch mutations for human-in-the-loop operations"
  object :manual_dispatch_mutations do
    @desc "Create new customer and get intelligent crew suggestions"
    field :create_customer_and_suggest_crew, :customer_creation_result do
      arg :customer_data, non_null(:customer_input)

      resolve fn args, _info ->
        ManualDispatch.create_customer_and_suggest_crew(args.customer_data)
      end
    end

    @desc "Create manual job with intelligent defaults"
    field :create_manual_job, :manual_booking_result do
      arg :manual_job_input, non_null(:manual_job_input)
      arg :created_by, :string

      resolve fn args, _info ->
        created_by = args.created_by || "manual_dispatcher"
        ManualDispatch.create_manual_job(args.manual_job_input, created_by: created_by)
      end
    end

    @desc "Reserve time slot for manual booking"
    field :reserve_manual_timeslot, :reservation_result do
      arg :crew_id, non_null(:string)
      arg :start_time, non_null(:datetime)
      arg :duration_minutes, non_null(:integer)
      arg :customer_address, non_null(:string)
      arg :service_type, non_null(:string)
      arg :expires_in_seconds, :integer

      resolve fn args, _info ->
        expires_in = args.expires_in_seconds || 1200  # Default 20 minutes

        TimeSlotInventory.InventoryService.reserve_time_slot(
          args.crew_id,
          args.start_time,
          args.duration_minutes,
          customer_address: args.customer_address,
          service_type: args.service_type,
          expires_in_seconds: expires_in,
          created_by: "manual_dispatch"
        )
      end
    end

    @desc "Cancel manual booking reservation"
    field :cancel_manual_reservation, :cancellation_result do
      arg :reservation_id, non_null(:string)
      arg :reason, :string

      resolve fn args, _info ->
        reason = args.reason || "manual_cancellation"

        TimeSlotInventory.InventoryService.cancel_reservation(
          args.reservation_id,
          reason
        )
      end
    end

    @desc "Confirm manual booking reservation"
    field :confirm_manual_reservation, :confirmation_result do
      arg :reservation_id, non_null(:string)
      arg :job_id, non_null(:string)
      arg :customer_id, non_null(:string)
      arg :appointment_id, non_null(:string)

      resolve fn args, _info ->
        TimeSlotInventory.InventoryService.confirm_reservation(
          args.reservation_id,
          %{
            job_id: args.job_id,
            customer_id: args.customer_id,
            appointment_id: args.appointment_id
          }
        )
      end
    end

    @desc "Update manual booking with new details"
    field :update_manual_booking, :manual_booking_result do
      arg :booking_id, non_null(:string)
      arg :updates, non_null(:manual_booking_updates)

      resolve fn args, _info ->
        update_manual_booking(args.booking_id, args.updates)
      end
    end

    @desc "Cancel manual booking"
    field :cancel_manual_booking, :cancellation_result do
      arg :booking_id, non_null(:string)
      arg :reason, :string
      arg :notify_customer, :boolean

      resolve fn args, _info ->
        reason = args.reason || "manual_cancellation"
        notify_customer = args.notify_customer || false

        cancel_manual_booking(args.booking_id, reason, notify_customer)
      end
    end

    @desc "Create customer for manual dispatch"
    field :create_manual_customer, :customer do
      arg :customer_data, non_null(:manual_customer_input)

      resolve fn args, _info ->
        create_manual_customer(args.customer_data)
      end
    end

    @desc "Update customer information"
    field :update_manual_customer, :customer do
      arg :customer_id, non_null(:string)
      arg :updates, non_null(:customer_updates)

      resolve fn args, _info ->
        update_manual_customer(args.customer_id, args.updates)
      end
    end

    @desc "Add special instructions to manual booking"
    field :add_special_instructions, :manual_booking_result do
      arg :booking_id, non_null(:string)
      arg :instructions, non_null(:string)
      arg :notify_crew, :boolean

      resolve fn args, _info ->
        notify_crew = args.notify_crew || false
        add_special_instructions(args.booking_id, args.instructions, notify_crew)
      end
    end

    @desc "Generate manual booking quote"
    field :generate_manual_quote, :quote_result do
      arg :service_type, non_null(:string)
      arg :service_duration, non_null(:integer)
      arg :customer_address, non_null(:string)
      arg :crew_id, non_null(:string)
      arg :territory, non_null(:service_area)

      resolve fn args, _info ->
        generate_manual_quote(
          args.service_type,
          args.service_duration,
          args.customer_address,
          args.crew_id,
          to_string(args.territory)
        )
      end
    end
  end

  @desc "Customer creation result with suggestions"
  object :customer_creation_result do
    field :customer, non_null(:customer)
    field :territory, non_null(:service_area)
    field :suggested_crews, list_of(:crew_suggestion)
    field :service_area_info, :territory_info
    field :next_available_slots, list_of(:time_slot)
  end

  object :territory_info do
    field :territory, non_null(:service_area)
    field :max_crews, non_null(:integer)
    field :max_daily_jobs, non_null(:integer)
    field :timezone, non_null(:string)
    field :traffic_multiplier, non_null(:decimal)
    field :default_eta_window_minutes, non_null(:integer)
  end

  @desc "Manual booking updates"
  input_object :manual_booking_updates do
    field :appointment_time, :datetime
    field :service_duration, :integer
    field :service_type, :string
    field :special_instructions, :string
    field :notes, :string
    field :crew_id, :string
  end

  @desc "Manual customer input"
  input_object :manual_customer_input do
    field :first_name, non_null(:string)
    field :last_name, non_null(:string)
    field :email, non_null(:string)
    field :phone, non_null(:string)
    field :address, non_null(:string)
    field :city, non_null(:string)
    field :state, non_null(:string)
    field :zip_code, non_null(:string)
    field :notes, :string
    field :preferred_contact_method, :string
  end

  input_object :customer_updates do
    field :email, :string
    field :phone, :string
    field :address, :string
    field :notes, :string
    field :preferred_contact_method, :string
  end

  @desc "Reservation result"
  object :reservation_result do
    field :reservation_id, non_null(:string)
    field :status, non_null(:string)
    field :expires_at, non_null(:datetime)
    field :crew_id, non_null(:string)
    field :time_slot, non_null(:time_slot)
    field :message, :string
  end

  @desc "Cancellation result"
  object :cancellation_result do
    field :success, non_null(:boolean)
    field :message, non_null(:string)
    field :refund_amount, :decimal
    field :cancellation_fee, :decimal
  end

  @desc "Confirmation result"
  object :confirmation_result do
    field :success, non_null(:boolean)
    field :booking_id, non_null(:string)
    field :appointment_id, non_null(:string)
    field :message, non_null(:string)
  end

  @desc "Quote result"
  object :quote_result do
    field :base_price, non_null(:decimal)
    field :final_price, non_null(:decimal)
    field :tax_amount, :decimal
    field :service_fee, :decimal
    field :total_amount, non_null(:decimal)
    field :valid_until, non_null(:datetime)
    field :notes, :string
  end

  # Helper functions for mutations
  defp update_manual_booking(booking_id, updates) do
    # This would update an existing manual booking
    # For now, return mock success
    {:ok, %{
      booking_id: booking_id,
      hcp_job_id: "job_#{booking_id}",
      appointment_id: "apt_#{booking_id}",
      customer_id: "cust_123",
      crew_id: updates.crew_id || "crew_456",
      total_price: Decimal.new("150.00"),
      created_via: "manual_dispatch",
      status: "updated",
      created_at: DateTime.utc_now()
    }}
  end

  defp cancel_manual_booking(booking_id, reason, notify_customer) do
    # This would cancel a manual booking
    # For now, return mock success
    {:ok, %{
      success: true,
      message: "Manual booking #{booking_id} cancelled successfully",
      refund_amount: Decimal.new("135.00"),
      cancellation_fee: Decimal.new("15.00")
    }}
  end

  defp create_manual_customer(customer_data) do
    # This would create a customer for manual dispatch
    # For now, return mock customer
    {:ok, %{
      id: "cust_manual_#{System.unique_integer([:positive])}",
      first_name: customer_data.first_name,
      last_name: customer_data.last_name,
      email: customer_data.email,
      phone: customer_data.phone,
      address: customer_data.address,
      city: customer_data.city,
      state: customer_data.state,
      zip_code: customer_data.zip_code,
      created_at: DateTime.utc_now()
    }}
  end

  defp update_manual_customer(customer_id, updates) do
    # This would update customer information
    # For now, return mock success
    {:ok, %{
      id: customer_id,
      email: updates.email || "updated@example.com",
      phone: updates.phone || "555-0123",
      address: updates.address || "123 Updated St",
      updated_at: DateTime.utc_now()
    }}
  end

  defp add_special_instructions(booking_id, instructions, notify_crew) do
    # This would add special instructions to a booking
    # For now, return mock success
    {:ok, %{
      booking_id: booking_id,
      hcp_job_id: "job_#{booking_id}",
      appointment_id: "apt_#{booking_id}",
      customer_id: "cust_123",
      crew_id: "crew_456",
      total_price: Decimal.new("150.00"),
      created_via: "manual_dispatch",
      status: "instructions_added",
      created_at: DateTime.utc_now()
    }}
  end

  defp generate_manual_quote(service_type, service_duration, customer_address, crew_id, territory) do
    # This would generate a quote for manual booking
    # For now, return mock quote
    base_price = case service_type do
      "deep_clean" -> Decimal.new("200.00")
      "standard_clean" -> Decimal.new("120.00")
      "move_out_clean" -> Decimal.new("180.00")
      _ -> Decimal.new("150.00")
    end

    service_fee = Decimal.mult(base_price, Decimal.new("0.15"))
    tax_amount = Decimal.mult(Decimal.add(base_price, service_fee), Decimal.new("0.08"))
    final_price = Decimal.add(Decimal.add(base_price, service_fee), tax_amount)

    {:ok, %{
      base_price: base_price,
      final_price: final_price,
      tax_amount: tax_amount,
      service_fee: service_fee,
      total_amount: final_price,
      valid_until: DateTime.add(DateTime.utc_now(), 3600, :second),
      notes: "Quote generated for #{service_type} in #{territory}"
    }}
  end
end
