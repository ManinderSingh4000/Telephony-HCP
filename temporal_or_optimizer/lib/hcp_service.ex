defmodule BookingOrchestrator.HCPService do
  @api_base "https://api.housecallpro.com"
  @api_key System.get_env("HCP_API_KEY")

  defp headers do
    [
      {"Authorization", "Bearer #{@api_key}"},
      {"Content-Type", "application/json"}
    ]
  end

  def create_customer(customer_data) do
    payload = %{
      first_name: customer_data.first_name,
      last_name: customer_data.last_name,
      email: customer_data.email,
      mobile_number: customer_data.phone,
      addresses: [%{
        street: customer_data.address.street,
        city: customer_data.address.city,
        state: customer_data.address.state,
        zip: customer_data.address.zip,
        type: "service"
      }]
    }
    case HTTPoison.post("#{@api_base}/customers", Jason.encode!(payload), headers()) do
      {:ok, %{status_code: 201, body: body}} ->
        response = Jason.decode!(body)
        {:ok, response["customer"]}
      {:error, reason} ->
        {:error, reason}
    end
  end

  def create_job(job_data) do
    payload = %{
      customer_id: job_data.customer_id,
      description: job_data.description
    }
    case HTTPoison.post("#{@api_base}/jobs", Jason.encode!(payload), headers()) do
      {:ok, %{status_code: 201, body: body}} ->
        response = Jason.decode!(body)
        {:ok, response["job"]}
      {:error, reason} ->
        {:error, reason}
    end
  end

  def add_line_item(job_id, line_item) do
    payload = %{
      name: line_item.name,
      description: line_item.description,
      unit_price: line_item.unit_price,
      quantity: line_item.quantity
    }
    case HTTPoison.post("#{@api_base}/jobs/#{job_id}/line_items", Jason.encode!(payload), headers()) do
      {:ok, %{status_code: 201, body: body}} ->
        response = Jason.decode!(body)
        {:ok, response["line_item"]}
      {:error, reason} ->
        {:error, reason}
    end
  end

  def create_appointment(appointment_data) do
    payload = %{
      job_id: appointment_data.job_id,
      start_time: DateTime.to_iso8601(appointment_data.start_time),
      end_time: DateTime.to_iso8601(appointment_data.end_time),
      dispatched_employee_ids: [appointment_data.employee_id],
      notes: appointment_data.notes
    }
    case HTTPoison.post("#{@api_base}/appointments", Jason.encode!(payload), headers()) do
      {:ok, %{status_code: 201, body: body}} ->
        response = Jason.decode!(body)
        {:ok, response["appointment"]}
      {:error, reason} ->
        {:error, reason}
    end
  end

  def dispatch_job(job_id, employee_ids) do
    payload = %{
      dispatched_employees: employee_ids
    }
    case HTTPoison.post("#{@api_base}/jobs/#{job_id}/dispatch", Jason.encode!(payload), headers()) do
      {:ok, %{status_code: 200, body: body}} ->
        response = Jason.decode!(body)
        {:ok, response}
      {:error, reason} ->
        {:error, reason}
    end
  end
end
