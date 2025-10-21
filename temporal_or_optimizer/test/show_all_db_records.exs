alias TimeSlotInventory.{Employee, Repo, TimeSlot, TimeOffEvent}
import Ecto.Query

IO.puts("=== DATABASE RECORDS RETRIEVAL ===")
IO.puts("Retrieving all records from temporal_or_optimizer database...")
IO.puts("")

IO.puts("=== EMPLOYEES TABLE ===")
employees = Repo.all(from e in Employee, select: e, order_by: e.inserted_at)
IO.puts("Total Employees: #{length(employees)}")
IO.puts("")

if length(employees) > 0 do
  employees |> Enum.each(fn emp ->
    IO.puts("• ID: #{emp.id}")
    IO.puts("  Name: #{emp.first_name} #{emp.last_name}")
    IO.puts("  Email: #{emp.email}")
    IO.puts("  Mobile: #{emp.mobile_number}")
    IO.puts("  Active: #{emp.active}")
    IO.puts("  Skills: #{inspect(emp.skills)}")
    IO.puts("  Service Areas: #{inspect(emp.service_areas)}")
    IO.puts("  Certified: #{emp.hcp_data["certified"]}")
    IO.puts("  Created: #{emp.inserted_at}")
    IO.puts("  Updated: #{emp.updated_at}")
    IO.puts("")
  end)
else
  IO.puts("No employee records found.")
  IO.puts("")
end

IO.puts("=== TIME SLOTS TABLE ===")
time_slots = Repo.all(from ts in TimeSlot, select: ts, order_by: ts.start_time)
IO.puts("Total Time Slots: #{length(time_slots)}")
IO.puts("")

if length(time_slots) > 0 do
  time_slots |> Enum.each(fn ts ->
    IO.puts("• ID: #{ts.id}")
    IO.puts("  Employee ID: #{ts.employee_id}")
    IO.puts("  Date: #{ts.date}")
    IO.puts("  Start Time: #{ts.start_time}")
    IO.puts("  End Time: #{ts.end_time}")
    IO.puts("  Duration (min): #{ts.duration_minutes}")
    IO.puts("  Status: #{ts.status}")
    IO.puts("  Slot Type: #{ts.slot_type}")
    IO.puts("  Job ID: #{ts.job_id}")
    IO.puts("  Customer ID: #{ts.customer_id}")
    IO.puts("  Reservation ID: #{ts.reservation_id}")
    IO.puts("  Reservation Expires: #{ts.reservation_expires_at}")
    IO.puts("  Customer Address: #{ts.customer_address}")
    IO.puts("  Service Type: #{ts.service_type}")
    IO.puts("  Estimated Duration: #{ts.estimated_duration}")
    IO.puts("  Travel Time: #{ts.travel_time_from_previous}")
    IO.puts("  Created By: #{ts.created_by}")
    IO.puts("  Metadata: #{inspect(ts.metadata)}")
    IO.puts("  Last Updated: #{ts.last_updated_at}")
    IO.puts("  Created: #{ts.inserted_at}")
    IO.puts("  Updated: #{ts.updated_at}")
    IO.puts("")
  end)
else
  IO.puts("No time slot records found.")
  IO.puts("")
end

IO.puts("=== TIME OFF EVENTS TABLE ===")
time_off_events = Repo.all(from te in TimeOffEvent, select: te, order_by: te.start_datetime)
IO.puts("Total Time Off Events: #{length(time_off_events)}")
IO.puts("")

if length(time_off_events) > 0 do
  time_off_events |> Enum.each(fn te ->
    IO.puts("• ID: #{te.id}")
    IO.puts("  Employee ID: #{te.employee_id}")
    IO.puts("  Start: #{te.start_datetime}")
    IO.puts("  End: #{te.end_datetime}")
    IO.puts("  Reason: #{te.reason}")
    IO.puts("  Approved: #{te.approved}")
    IO.puts("  Created: #{te.inserted_at}")
    IO.puts("")
  end)
else
  IO.puts("No time off event records found.")
  IO.puts("")
end

IO.puts("=== DATABASE SUMMARY ===")
IO.puts("Employees: #{length(employees)}")
IO.puts("Time Slots: #{length(time_slots)}")
IO.puts("Time Off Events: #{length(time_off_events)}")
IO.puts("")
IO.puts("✅ Database retrieval completed successfully!")

if length(employees) > 0 or length(time_slots) > 0 or length(time_off_events) > 0 do
  IO.puts("💾 The database contains operational data and is working properly.")
else
  IO.puts("📭 The database is currently empty of application data.")
  IO.puts("   (Note: Employees were previously inserted but might have been cleared)")
end
