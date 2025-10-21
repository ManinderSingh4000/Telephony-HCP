defmodule MyAppWeb.GraphQL.Resolvers.TimeSlotResolver do
  alias TimeSlotInventory.Repo
  alias TimeSlotInventory.TimeSlot
  alias TimeSlotInventory.InventoryService
  import Ecto.Query

  def available_time_slots(_parent, args, _resolution) do
    service_area = args[:service_area]
    date = args[:date] || Date.utc_today()

    query = from(t in TimeSlot,
      where: t.service_area == ^service_area and t.date == ^date and t.status == "available",
      order_by: [asc: t.start_time])

    query = if args[:crew_id] do
      from(t in query, where: t.employee_id == ^args[:crew_id])
    else
      query
    end

    query = if args[:service_type] do
      from(t in query, where: t.service_type == ^args[:service_type])
    else
      query
    end

    time_slots = Repo.all(query)
    {:ok, time_slots}
  end

  def crew_schedule(_parent, args, _resolution) do
    crew_id = args[:crew_id]
    date = args[:date]

    query = from(t in TimeSlot,
      where: t.employee_id == ^crew_id and t.date == ^date,
      order_by: [asc: t.start_time])

    time_slots = Repo.all(query)
    {:ok, time_slots}
  end

  def reserve_time_slot(_parent, args, _resolution) do
    time_slot_id = args[:time_slot_id]
    customer_id = args[:customer_id]
    expires_in_minutes = args[:expires_in_minutes] || 15

    case InventoryService.reserve_time_slot(time_slot_id, customer_id, expires_in_minutes) do
      {:ok, time_slot} -> {:ok, time_slot}
      {:error, reason} -> {:error, reason}
    end
  end

  def release_time_slot(_parent, args, _resolution) do
    time_slot_id = args[:time_slot_id]

    case InventoryService.release_time_slot(time_slot_id) do
      {:ok, time_slot} -> {:ok, time_slot}
      {:error, reason} -> {:error, reason}
    end
  end
end
