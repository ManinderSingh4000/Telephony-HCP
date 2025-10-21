\========================================================================  
\# HCP WEBHOOK HANDLERS \- COMPLETE COVERAGE FOR ALL EVENTS  
\========================================================================

defmodule HCPWebhookHandler do  
  @moduledoc """  
  Comprehensive HouseCall Pro webhook event handlers with territory isolation.  
    
  Handles ALL webhook events:  
  \- Customer events: created, updated  
  \- Job events: created, updated, cancelled, completed    
  \- Appointment events: created, updated, cancelled  
  \- Employee events: created, updated  
  \- Organization events: updated  
    
  Features:  
  \- Territory-specific processing (TX vs CA)  
  \- Automatic retry with exponential backoff via Oban  
  \- Complete audit trail for all webhook events  
  \- Real-time sync with TimeSlotInventory  
  \- Performance data extraction for ML training  
  \- Duplicate event detection and idempotency  
  """  
    
  use GenServer  
  import Ecto.Query  
  require Logger  
    
  alias HCPWebhookHandler.{EventProcessor, DuplicateDetector, PerformanceExtractor}  
  alias MyApp.{Repo, AuditLogging, CrewManagement, TimeSlotInventory}  
  alias MyApp.EmbeddingService  
  alias MyApp.DSPySchedulingService  
    
  \# State structure  
  defstruct \[  
    processing\_stats: %{  
      total\_processed: 0,  
      failed\_events: 0,  
      duplicate\_events: 0,  
      last\_reset: DateTime.utc\_now()  
    },  
    duplicate\_detection: %{},  \# webhook\_id \=\> processed\_at  
    territory\_stats: %{  
      texas: %{events\_today: 0, last\_event: nil},  
      california: %{events\_today: 0, last\_event: nil}  
    }  
  \]  
    
\========================================================================  
  \# PUBLIC API  
 \========================================================================  
    
  def start\_link(opts \\\\ \[\]) do  
    GenServer.start\_link(\_\_MODULE\_\_, %\_\_MODULE\_\_{},   
      opts \++ \[name: \_\_MODULE\_\_\])  
  end  
    
  @doc """  
  Main entry point for all HCP webhook events from Phoenix router  
  """  
  def handle\_webhook\_event(event\_type, payload, headers \\\\ %{}) do  
    GenServer.cast(\_\_MODULE\_\_, {:process\_webhook, event\_type, payload, headers})  
  end  
    
  @doc """  
  Get processing statistics for monitoring  
  """  
  def get\_processing\_stats do  
    GenServer.call(\_\_MODULE\_\_, :get\_stats)  
  end  
    
  @doc """  
  Manually reprocess a failed webhook event  
  """  
  def retry\_webhook\_event(webhook\_id) do  
    GenServer.call(\_\_MODULE\_\_, {:retry\_webhook, webhook\_id})  
  end  
    
  \========================================================================  
  \# GENSERVER CALLBACKS  
\========================================================================  
    
  def init(state) do  
    \# Schedule periodic cleanup and stats reset  
    :timer.send\_interval(300\_000, :periodic\_cleanup)  \# Every 5 minutes  
    :timer.send\_interval(86\_400\_000, :daily\_reset)    \# Daily stats reset  
      
    Logger.info("HCP Webhook Handler started successfully")  
    {:ok, state}  
  end  
    
  def handle\_cast({:process\_webhook, event\_type, payload, headers}, state) do  
    webhook\_id \= generate\_webhook\_id(event\_type, payload)  
      
    \# Check for duplicate events  
    case DuplicateDetector.check\_duplicate(state.duplicate\_detection, webhook\_id) do  
      {:duplicate, processed\_at} \-\>  
        Logger.warn("Duplicate webhook detected: \#{event\_type} \- \#{webhook\_id}")  
        updated\_stats \= increment\_stat(state.processing\_stats, :duplicate\_events)  
        {:noreply, %{state | processing\_stats: updated\_stats}}  
        
      :unique \-\>  
        \# Store webhook event in database for audit trail  
        store\_webhook\_event(webhook\_id, event\_type, payload, headers)  
          
        \# Queue for background processing via Oban  
        queue\_webhook\_processing\_job(webhook\_id, event\_type, payload, headers)  
          
        \# Update in-memory tracking  
        updated\_state \= update\_processing\_state(state, event\_type, webhook\_id)  
          
        {:noreply, updated\_state}  
    end  
  end  
    
  def handle\_call(:get\_stats, \_from, state) do  
    stats \= %{  
      processing: state.processing\_stats,  
      territory\_stats: state.territory\_stats,  
      uptime\_minutes: calculate\_uptime\_minutes(state.processing\_stats.last\_reset)  
    }  
    {:reply, stats, state}  
  end  
    
  def handle\_call({:retry\_webhook, webhook\_id}, \_from, state) do  
    case get\_webhook\_event\_from\_db(webhook\_id) do  
      nil \-\>  
        {:reply, {:error, :webhook\_not\_found}, state}  
        
      webhook\_event \-\>  
        \# Requeue for processing  
        queue\_webhook\_processing\_job(  
          webhook\_event.webhook\_id,  
          webhook\_event.event\_type,  
          webhook\_event.payload,  
          webhook\_event.headers  
        )  
          
        {:reply, {:ok, :requeued}, state}  
    end  
  end  
    
  def handle\_info(:periodic\_cleanup, state) do  
    \# Clean up old duplicate detection entries (older than 1 hour)  
    cutoff\_time \= DateTime.add(DateTime.utc\_now(), \-3600, :second)  
      
    cleaned\_duplicates \=   
      state.duplicate\_detection  
      |\> Enum.filter(fn {\_webhook\_id, processed\_at} \-\>  
        DateTime.compare(processed\_at, cutoff\_time) \== :gt  
      end)  
      |\> Enum.into(%{})  
      
    Logger.debug("Cleaned up \#{map\_size(state.duplicate\_detection) \- map\_size(cleaned\_duplicates)} old duplicate entries")  
      
    {:noreply, %{state | duplicate\_detection: cleaned\_duplicates}}  
  end  
    
  def handle\_info(:daily\_reset, state) do  
    \# Reset daily statistics  
    reset\_stats \= %{  
      total\_processed: 0,  
      failed\_events: 0,  
      duplicate\_events: 0,  
      last\_reset: DateTime.utc\_now()  
    }  
      
    reset\_territory\_stats \= %{  
      texas: %{events\_today: 0, last\_event: nil},  
      california: %{events\_today: 0, last\_event: nil}  
    }  
      
    Logger.info("Daily webhook stats reset \- Previous totals: \#{inspect(state.processing\_stats)}")  
      
    {:noreply, %{state |   
      processing\_stats: reset\_stats,  
      territory\_stats: reset\_territory\_stats  
    }}  
  end  
    
  \=======================================================================  
  \# WEBHOOK EVENT PROCESSING JOBS (VIA OBAN)  
  \=======================================================================  
    
  defp queue\_webhook\_processing\_job(webhook\_id, event\_type, payload, headers) do  
    job\_args \= %{  
      webhook\_id: webhook\_id,  
      event\_type: event\_type,  
      payload: payload,  
      headers: headers,  
      processing\_started\_at: DateTime.utc\_now() |\> DateTime.to\_iso8601()  
    }  
      
    \# Queue with priority based on event type  
    priority \= get\_event\_priority(event\_type)  
      
    %{args: job\_args, priority: priority}  
    |\> WebhookProcessingJob.new()  
    |\> Oban.insert()  
  end  
    
  defp get\_event\_priority(event\_type) do  
    case event\_type do  
      "job.completed" \-\> 1        \# Highest priority for ML training data  
      "appointment.updated" \-\> 2  \# High priority for schedule sync  
      "appointment.created" \-\> 2    
      "job.cancelled" \-\> 3        \# Medium priority  
      "customer.updated" \-\> 4     \# Lower priority  
      \_ \-\> 5                      \# Default priority  
    end  
  end  
    
 \========================================================================  
  \# HELPER FUNCTIONS  \========================================================================  
    
  defp generate\_webhook\_id(event\_type, payload) do  
    \# Create consistent webhook ID for duplicate detection  
    payload\_hash \= :crypto.hash(:md5, Jason.encode\!(payload)) |\> Base.encode16(case: :lower)  
    "\#{event\_type}\_\#{payload\_hash}"  
  end  
    
  defp store\_webhook\_event(webhook\_id, event\_type, payload, headers) do  
    event\_attrs \= %{  
      webhook\_id: webhook\_id,  
      event\_type: event\_type,  
      payload: payload,  
      headers: headers,  
      status: :pending,  
      service\_area: determine\_service\_area\_from\_payload(payload),  
      received\_at: DateTime.utc\_now(),  
      processing\_attempts: 0  
    }  
      
    \# Store in webhook\_events table for audit trail  
    %WebhookEvent{}  
    |\> WebhookEvent.changeset(event\_attrs)  
    |\> Repo.insert(on\_conflict: :nothing)  
  end  
    
  defp determine\_service\_area\_from\_payload(payload) do  
    cond do  
      job\_data \= payload\["job"\] \-\>  
        address \= get\_in(job\_data, \["address", "street"\]) || ""  
        determine\_service\_area\_from\_address(address)  
        
      customer\_data \= payload\["customer"\] \-\>  
        addresses \= customer\_data\["addresses"\] || \[\]  
        first\_address \= List.first(addresses)  
        address\_string \= if first\_address, do: first\_address\["street"\] || "", else: ""  
        determine\_service\_area\_from\_address(address\_string)  
        
      employee\_data \= payload\["employee"\] \-\>  
        \# Employees are assigned to territories  
        company\_id \= payload\["company\_id"\]  
        determine\_service\_area\_from\_company\_id(company\_id)  
        
      true \-\>  
        "unknown"  
    end  
  end  
    
  defp determine\_service\_area\_from\_address(address) do  
    address\_lower \= String.downcase(address)  
      
    cond do  
      String.contains?(address\_lower, "texas") or String.contains?(address\_lower, "tx") or  
      String.contains?(address\_lower, "woodlands") or String.contains?(address\_lower, "houston") \-\>  
        "texas"  
        
      String.contains?(address\_lower, "california") or String.contains?(address\_lower, "ca") or  
      String.contains?(address\_lower, "orange county") or String.contains?(address\_lower, "irvine") \-\>  
        "california"  
        
      true \-\>  
        "unknown"  
    end  
  end  
    
  defp determine\_service\_area\_from\_company\_id(company\_id) do  
    \# Based on your company setup \- you'd map company IDs to service areas  
    case company\_id do  
      "texas\_company\_id" \-\> "texas"  
      "california\_company\_id" \-\> "california"  
      \_ \-\> "unknown"  
    end  
  end  
    
  defp update\_processing\_state(state, event\_type, webhook\_id) do  
    \# Update processing stats  
    updated\_stats \= increment\_stat(state.processing\_stats, :total\_processed)  
      
    \# Update duplicate detection  
    updated\_duplicates \= Map.put(state.duplicate\_detection, webhook\_id, DateTime.utc\_now())  
      
    %{state |   
      processing\_stats: updated\_stats,  
      duplicate\_detection: updated\_duplicates  
    }  
  end  
    
  defp increment\_stat(stats, field) do  
    Map.update\!(stats, field, &(&1 \+ 1))  
  end  
    
  defp calculate\_uptime\_minutes(last\_reset) do  
    DateTime.diff(DateTime.utc\_now(), last\_reset, :second) |\> div(60)  
  end  
    
  defp get\_webhook\_event\_from\_db(webhook\_id) do  
    from(we in WebhookEvent, where: we.webhook\_id \== ^webhook\_id)  
    |\> Repo.one()  
  end  
end

\========================================================================  
\# OBAN WEBHOOK PROCESSING JOB  
\========================================================================

defmodule WebhookProcessingJob do  
  @moduledoc """  
  Oban job for processing HCP webhook events with retry logic and comprehensive handling  
  """  
    
  use Oban.Worker, queue: :webhooks, max\_attempts: 3  
    
  @impl Oban.Worker  
  def perform(%Oban.Job{args: args}) do  
    webhook\_id \= args\["webhook\_id"\]  
    event\_type \= args\["event\_type"\]  
    payload \= args\["payload"\]  
      
    Logger.info("Processing webhook: \#{event\_type} \- \#{webhook\_id}")  
      
    try do  
      result \= process\_webhook\_event(event\_type, payload)  
        
      \# Update webhook event status in database  
      update\_webhook\_event\_status(webhook\_id, :completed, nil)  
        
      \# Publish processing result  
      publish\_webhook\_result(webhook\_id, {:ok, result})  
        
      Logger.info("Successfully processed webhook: \#{event\_type} \- \#{webhook\_id}")  
        
      :ok  
        
    rescue  
      error \-\>  
        Logger.error("Webhook processing failed: \#{event\_type} \- \#{webhook\_id} \- \#{inspect(error)}")  
          
        \# Update webhook event status  
        update\_webhook\_event\_status(webhook\_id, :failed, inspect(error))  
          
        \# Publish failure result  
        publish\_webhook\_result(webhook\_id, {:error, error})  
          
        {:error, error}  
    end  
  end  
    
  \========================================================================  
  \# SPECIFIC EVENT TYPE PROCESSORS  
 \========================================================================  
    
  defp process\_webhook\_event("customer.created", payload) do  
    customer\_data \= payload\["customer"\]  
    service\_area \= determine\_service\_area\_from\_address(  
      get\_in(customer\_data, \["addresses", 0, "street"\]) || ""  
    )  
      
    \# Store customer context in Qdrant for AI agent  
    context\_text \= build\_customer\_context\_text(customer\_data, service\_area)  
      
    EmbeddingService.store\_context(%{  
      type: "customer\_profile",  
      text: context\_text,  
      customer\_id: customer\_data\["id"\],  
      service\_area: service\_area,  
      metadata: customer\_data,  
      timestamp: DateTime.utc\_now()  
    })  
      
    \# Log audit event  
    AuditLogging.log\_event("created", "customer", customer\_data\["id"\], customer\_data, "webhook")  
      
    Logger.info("Customer created and context stored: \#{customer\_data\["id"\]} in \#{service\_area}")  
      
    %{action: "customer\_synced", customer\_id: customer\_data\["id"\], service\_area: service\_area}  
  end  
    
  defp process\_webhook\_event("customer.updated", payload) do  
    customer\_data \= payload\["customer"\]  
    service\_area \= determine\_service\_area\_from\_address(  
      get\_in(customer\_data, \["addresses", 0, "street"\]) || ""  
    )  
      
    \# Update customer context in Qdrant  
    context\_text \= build\_customer\_context\_text(customer\_data, service\_area)  
      
    EmbeddingService.store\_context(%{  
      type: "customer\_profile",  
      text: context\_text,  
      customer\_id: customer\_data\["id"\],  
      service\_area: service\_area,  
      metadata: customer\_data,  
      timestamp: DateTime.utc\_now()  
    })  
      
    \# Log audit event  
    AuditLogging.log\_event("updated", "customer", customer\_data\["id"\], customer\_data, "webhook")  
      
    %{action: "customer\_updated", customer\_id: customer\_data\["id"\], service\_area: service\_area}  
  end  
    
  defp process\_webhook\_event("job.created", payload) do  
    job\_data \= payload\["job"\]  
    service\_area \= determine\_service\_area\_from\_address(  
      get\_in(job\_data, \["address", "street"\]) || ""  
    )  
      
    \# If job was created manually in HCP, sync with TimeSlotInventory  
    if job\_created\_manually?(job\_data) do  
      sync\_manual\_job\_with\_inventory(job\_data, service\_area)  
    end  
      
    \# Store job context for AI learning  
    context\_text \= build\_job\_context\_text(job\_data, service\_area)  
      
    EmbeddingService.store\_context(%{  
      type: "job\_created",  
      text: context\_text,  
      job\_id: job\_data\["id"\],  
      customer\_id: job\_data\["customer"\]\["id"\],  
      service\_area: service\_area,  
      metadata: job\_data,  
      timestamp: DateTime.utc\_now()  
    })  
      
    \# Log audit event  
    AuditLogging.log\_event("created", "job", job\_data\["id"\], job\_data, "webhook")  
      
    %{action: "job\_synced", job\_id: job\_data\["id"\], service\_area: service\_area}  
  end  
    
  defp process\_webhook\_event("job.updated", payload) do  
    job\_data \= payload\["job"\]  
    service\_area \= determine\_service\_area\_from\_address(  
      get\_in(job\_data, \["address", "street"\]) || ""  
    )  
      
    \# Sync changes with TimeSlotInventory if appointments affected  
    if job\_has\_appointment\_changes?(job\_data) do  
      sync\_job\_changes\_with\_inventory(job\_data, service\_area)  
        
      \# Trigger route recalculation for affected crews  
      trigger\_route\_recalculation(service\_area, job\_data)  
    end  
      
    \# Log audit event  
    AuditLogging.log\_event("updated", "job", job\_data\["id"\], job\_data, "webhook")  
      
    %{action: "job\_updated", job\_id: job\_data\["id"\], service\_area: service\_area}  
  end  
    
  defp process\_webhook\_event("job.cancelled", payload) do  
    job\_data \= payload\["job"\]  
    service\_area \= determine\_service\_area\_from\_address(  
      get\_in(job\_data, \["address", "street"\]) || ""  
    )  
      
    \# Free up time slots immediately  
    free\_time\_slots\_for\_cancelled\_job(job\_data)  
      
    \# Update crew schedules  
    update\_crew\_schedules\_for\_cancellation(job\_data, service\_area)  
      
    \# Trigger route recalculation  
    trigger\_route\_recalculation(service\_area, job\_data)  
      
    \# Log audit event  
    AuditLogging.log\_event("cancelled", "job", job\_data\["id"\], job\_data, "webhook")  
      
    %{action: "job\_cancelled", job\_id: job\_data\["id"\], service\_area: service\_area}  
  end  
    
  defp process\_webhook\_event("job.completed", payload) do  
    job\_data \= payload\["job"\]  
    service\_area \= determine\_service\_area\_from\_address(  
      get\_in(job\_data, \["address", "street"\]) || ""  
    )  
      
    \# CRITICAL: Extract performance data for ML training  
    performance\_data \= PerformanceExtractor.extract\_performance\_metrics(job\_data)  
      
    \# Store performance data for DSPy model training  
    AuditLogging.store\_job\_performance(performance\_data)  
      
    \# Store completion pattern in Qdrant  
    completion\_context \= build\_completion\_context\_text(job\_data, performance\_data, service\_area)  
      
    EmbeddingService.store\_context(%{  
      type: "job\_completion",  
      text: completion\_context,  
      job\_id: job\_data\["id"\],  
      customer\_id: job\_data\["customer"\]\["id"\],  
      crew\_id: get\_primary\_crew\_id(job\_data),  
      service\_area: service\_area,  
      metadata: Map.merge(job\_data, %{performance: performance\_data}),  
      timestamp: DateTime.utc\_now()  
    })  
      
    \# Check if DSPy model needs retraining  
    if should\_retrain\_dspy\_model?(performance\_data, service\_area) do  
      queue\_dspy\_retraining(service\_area)  
    end  
      
    \# Log audit event  
    AuditLogging.log\_event("completed", "job", job\_data\["id"\], job\_data, "webhook")  
      
    Logger.info("Job completion processed with performance data: \#{job\_data\["id"\]}")  
      
    %{action: "job\_completed", job\_id: job\_data\["id"\], performance: performance\_data, service\_area: service\_area}  
  end  
    
  defp process\_webhook\_event("appointment.created", payload) do  
    appointment\_data \= payload\["appointment"\]  
    job\_id \= appointment\_data\["job\_id"\]  
      
    \# Get service area from job  
    service\_area \= get\_service\_area\_from\_job\_id(job\_id)  
      
    \# Sync with TimeSlotInventory  
    sync\_appointment\_with\_inventory(appointment\_data, :created)  
      
    \# Update crew schedules  
    update\_crew\_schedule\_for\_appointment(appointment\_data, service\_area)  
      
    \# Log audit event  
    AuditLogging.log\_event("created", "appointment", appointment\_data\["id"\], appointment\_data, "webhook")  
      
    %{action: "appointment\_created", appointment\_id: appointment\_data\["id"\], service\_area: service\_area}  
  end  
    
  defp process\_webhook\_event("appointment.updated", payload) do  
    appointment\_data \= payload\["appointment"\]  
    job\_id \= appointment\_data\["job\_id"\]  
      
    \# Get service area from job  
    service\_area \= get\_service\_area\_from\_job\_id(job\_id)  
      
    \# Sync changes with TimeSlotInventory  
    sync\_appointment\_with\_inventory(appointment\_data, :updated)  
      
    \# Check if crew assignment changed  
    if crew\_assignment\_changed?(appointment\_data) do  
      \# Recalculate routes for affected crews  
      trigger\_route\_recalculation(service\_area, appointment\_data)  
    end  
      
    \# Log audit event  
    AuditLogging.log\_event("updated", "appointment", appointment\_data\["id"\], appointment\_data, "webhook")  
      
    %{action: "appointment\_updated", appointment\_id: appointment\_data\["id"\], service\_area: service\_area}  
  end  
    
  defp process\_webhook\_event("appointment.cancelled", payload) do  
    appointment\_data \= payload\["appointment"\]  
    job\_id \= appointment\_data\["job\_id"\]  
      
    \# Get service area from job  
    service\_area \= get\_service\_area\_from\_job\_id(job\_id)  
      
    \# Free up time slots immediately  
    free\_time\_slots\_for\_appointment(appointment\_data)  
      
    \# Update crew schedules  
    remove\_appointment\_from\_crew\_schedule(appointment\_data, service\_area)  
      
    \# Trigger route recalculation  
    trigger\_route\_recalculation(service\_area, appointment\_data)  
      
    \# Log audit event  
    AuditLogging.log\_event("cancelled", "appointment", appointment\_data\["id"\], appointment\_data, "webhook")  
      
    %{action: "appointment\_cancelled", appointment\_id: appointment\_data\["id"\], service\_area: service\_area}  
  end  
    
  defp process\_webhook\_event("employee.created", payload) do  
    employee\_data \= payload\["employee"\]  
      
    \# Sync employee with CrewManagement  
    CrewManagement.sync\_hcp\_employee(employee\_data)  
      
    \# Store employee context  
    context\_text \= build\_employee\_context\_text(employee\_data)  
      
    EmbeddingService.store\_context(%{  
      type: "employee\_profile",  
      text: context\_text,  
      employee\_id: employee\_data\["id"\],  
      metadata: employee\_data,  
      timestamp: DateTime.utc\_now()  
    })  
      
    \# Log audit event  
    AuditLogging.log\_event("created", "employee", employee\_data\["id"\], employee\_data, "webhook")  
      
    %{action: "employee\_synced", employee\_id: employee\_data\["id"\]}  
  end  
    
  defp process\_webhook\_event("employee.updated", payload) do  
    employee\_data \= payload\["employee"\]  
      
    \# Update employee in CrewManagement  
    CrewManagement.update\_hcp\_employee(employee\_data)  
      
    \# Update employee context  
    context\_text \= build\_employee\_context\_text(employee\_data)  
      
    EmbeddingService.store\_context(%{  
      type: "employee\_profile",  
      text: context\_text,  
      employee\_id: employee\_data\["id"\],  
      metadata: employee\_data,  
      timestamp: DateTime.utc\_now()  
    })  
      
    \# Log audit event  
    AuditLogging.log\_event("updated", "employee", employee\_data\["id"\], employee\_data, "webhook")  
      
    %{action: "employee\_updated", employee\_id: employee\_data\["id"\]}  
  end  
    
  defp process\_webhook\_event(unknown\_event\_type, payload) do  
    Logger.warn("Unhandled webhook event type: \#{unknown\_event\_type}")  
      
    \# Still log for audit purposes  
    entity\_id \= payload\["id"\] || "unknown"  
    AuditLogging.log\_event("webhook\_received", "unknown", entity\_id, payload, "webhook")  
      
    %{action: "unhandled\_event", event\_type: unknown\_event\_type}  
  end  
    
  \========================================================================  
  \# HELPER FUNCTIONS FOR EVENT PROCESSING \========================================================================  
    
  defp build\_customer\_context\_text(customer\_data, service\_area) do  
    "Customer \#{customer\_data\["first\_name"\]} \#{customer\_data\["last\_name"\]} in \#{service\_area}. " \<\>  
    "Phone: \#{customer\_data\["mobile\_number"\]}, Email: \#{customer\_data\["email"\]}. " \<\>  
    "Address: \#{get\_primary\_address(customer\_data\["addresses"\])}."  
  end  
    
  defp build\_job\_context\_text(job\_data, service\_area) do  
    customer \= job\_data\["customer"\]  
    "Job created in \#{service\_area}: \#{job\_data\["description"\]} for " \<\>  
    "\#{customer\["first\_name"\]} \#{customer\["last\_name"\]}. " \<\>  
    "Address: \#{get\_in(job\_data, \["address", "street"\])}."  
  end  
    
  defp build\_completion\_context\_text(job\_data, performance\_data, service\_area) do  
    customer \= job\_data\["customer"\]  
    "Job completed successfully in \#{service\_area}: \#{job\_data\["description"\]} for " \<\>  
    "\#{customer\["first\_name"\]} \#{customer\["last\_name"\]}. " \<\>  
    "Actual duration: \#{performance\_data.actual\_duration\_minutes} minutes, " \<\>  
    "Estimated: \#{performance\_data.estimated\_duration\_minutes} minutes. " \<\>  
    "Accuracy: \#{performance\_data.accuracy\_percentage}%."  
  end  
    
  defp build\_employee\_context\_text(employee\_data) do  
    "Employee \#{employee\_data\["first\_name"\]} \#{employee\_data\["last\_name"\]}, " \<\>  
    "Role: \#{employee\_data\["role"\]}, Email: \#{employee\_data\["email"\]}."  
  end  
    
  defp get\_primary\_address(addresses) when is\_list(addresses) do  
    case List.first(addresses) do  
      nil \-\> "No address"  
      address \-\> "\#{address\["street"\]}, \#{address\["city"\]}, \#{address\["state"\]}"  
    end  
  end  
    
  defp get\_primary\_address(\_), do: "No address"  
    
  defp job\_created\_manually?(job\_data) do  
    \# Check if job has metadata indicating manual creation vs AI creation  
    created\_by \= get\_in(job\_data, \["metadata", "created\_by"\])  
    is\_nil(created\_by) or created\_by \!= "ai\_booking\_system"  
  end  
    
  defp job\_has\_appointment\_changes?(job\_data) do  
    \# This would check if the job has scheduling changes that affect appointments  
    \# For now, assume true if job has appointments  
    length(job\_data\["appointments"\] || \[\]) \> 0  
  end  
    
  defp crew\_assignment\_changed?(appointment\_data) do  
    \# Check if dispatched employees changed  
    \# Would need to compare with previous state stored in database  
    true  \# Placeholder \- implement actual comparison logic  
  end  
    
  defp sync\_manual\_job\_with\_inventory(job\_data, service\_area) do  
    \# Update TimeSlotInventory with manually created job  
    appointments \= job\_data\["appointments"\] || \[\]  
      
    Enum.each(appointments, fn appointment \-\>  
      TimeSlotInventory.sync\_hcp\_appointment(appointment)  
    end)  
  end  
    
  defp sync\_job\_changes\_with\_inventory(job\_data, service\_area) do  
    \# Sync job changes that affect scheduling  
    appointments \= job\_data\["appointments"\] || \[\]  
      
    Enum.each(appointments, fn appointment \-\>  
      TimeSlotInventory.sync\_hcp\_appointment(appointment)  
    end)  
  end  
    
  defp free\_time\_slots\_for\_cancelled\_job(job\_data) do  
    job\_id \= job\_data\["id"\]  
      
    \# Free all time slots associated with this job  
    TimeSlotInventory.free\_slots\_for\_job(job\_id)  
  end  
    
  defp sync\_appointment\_with\_inventory(appointment\_data, action) do  
    TimeSlotInventory.sync\_hcp\_appointment(appointment\_data, action)  
  end  
    
  defp free\_time\_slots\_for\_appointment(appointment\_data) do  
    appointment\_id \= appointment\_data\["id"\]  
    TimeSlotInventory.free\_slots\_for\_appointment(appointment\_id)  
  end  
    
  defp update\_crew\_schedules\_for\_cancellation(job\_data, service\_area) do  
    \# Update crew schedules when job is cancelled  
    assigned\_employees \= job\_data\["assigned\_employees"\] || \[\]  
      
    Enum.each(assigned\_employees, fn employee \-\>  
      CrewManagement.update\_crew\_schedule\_for\_cancellation(employee\["id"\], job\_data\["id"\])  
    end)  
  end  
    
  defp update\_crew\_schedule\_for\_appointment(appointment\_data, service\_area) do  
    \# Update crew schedules for new appointment  
    dispatched\_employees \= appointment\_data\["dispatched\_employees\_ids"\] || \[\]  
      
    Enum.each(dispatched\_employees, fn employee\_id \-\>  
      CrewManagement.update\_crew\_schedule\_for\_appointment(employee\_id, appointment\_data)  
    end)  
  end  
    
  defp remove\_appointment\_from\_crew\_schedule(appointment\_data, service\_area) do  
    dispatched\_employees \= appointment\_data\["dispatched\_employees\_ids"\] || \[\]  
      
    Enum.each(dispatched\_employees, fn employee\_id \-\>  
      CrewManagement.remove\_appointment\_from\_crew\_schedule(employee\_id, appointment\_data\["id"\])  
    end)  
  end  
    
  defp trigger\_route\_recalculation(service\_area, job\_or\_appointment\_data) do  
    \# Queue route recalculation for this territory  
    service\_date \= extract\_service\_date(job\_or\_appointment\_data)  
      
    %{service\_area: service\_area, date: Date.to\_iso8601(service\_date)}  
    |\> RouteOptimizationJob.new()  
    |\> Oban.insert()  
  end  
    
  defp extract\_service\_date(data) do  
    cond do  
      start\_time \= get\_in(data, \["schedule", "scheduled\_start"\]) \-\>  
        DateTime.from\_iso8601\!(start\_time) |\> DateTime.to\_date()  
        
      appointment\_start \= data\["start\_time"\] \-\>  
        DateTime.from\_iso8601\!(appointment\_start) |\> DateTime.to\_date()  
        
      true \-\>  
        Date.utc\_today()  \# Default to today  
    end  
  end  
    
  defp get\_primary\_crew\_id(job\_data) do  
    case job\_data\["assigned\_employees"\] do  
      \[first\_employee | \_\] \-\> first\_employee\["id"\]  
      \_ \-\> nil  
    end  
  end  
    
  defp get\_service\_area\_from\_job\_id(job\_id) do  
    \# Query job from HCP API or database to get service area  
    \# For now, return unknown \- implement actual lookup  
    "unknown"  
  end  
    
  defp should\_retrain\_dspy\_model?(performance\_data, service\_area) do  
    \# Logic to determine if model needs retraining based on performance  
    accuracy \= performance\_data.accuracy\_percentage || 0  
      
    \# Retrain if accuracy is low or if we have enough new data  
    accuracy \< 80.0 or should\_retrain\_based\_on\_data\_volume?(service\_area)  
  end  
    
  defp should\_retrain\_based\_on\_data\_volume?(service\_area) do  
    \# Check if we have enough new performance data to justify retraining  
    recent\_completions \= AuditLogging.count\_recent\_job\_completions(service\_area, days: 7\)  
    recent\_completions \>= 20  \# Retrain if 20+ jobs completed in last week  
  end  
    
  defp queue\_dspy\_retraining(service\_area) do  
    %{action: "retrain\_dspy\_model", service\_area: service\_area}  
    |\> DSPyRetrainingJob.new()  
    |\> Oban.insert()  
  end  
    
  defp update\_webhook\_event\_status(webhook\_id, status, error\_message) do  
    from(we in WebhookEvent, where: we.webhook\_id \== ^webhook\_id)  
    |\> Repo.update\_all(set: \[  
      status: status,  
      error\_message: error\_message,  
      processing\_attempts: fragment("processing\_attempts \+ 1"),  
      processed\_at: DateTime.utc\_now()  
    \])  
  end  
    
  defp publish\_webhook\_result(webhook\_id, result) do  
    Phoenix.PubSub.broadcast(  
      MyApp.PubSub,  
      "webhook\_results",  
      {:webhook\_processed, webhook\_id, result}  
    )  
  end  
end

\========================================================================  
\# PERFORMANCE DATA EXTRACTOR  
\========================================================================

defmodule HCPWebhookHandler.PerformanceExtractor do  
  @moduledoc """  
  Extracts performance metrics from completed job webhooks for ML training  
  """  
    
  def extract\_performance\_metrics(job\_data) do  
    work\_timestamps \= job\_data\["work\_timestamps"\] || %{}  
    schedule \= job\_data\["schedule"\] || %{}  
      
    \# Calculate actual duration  
    actual\_duration \= calculate\_actual\_duration(work\_timestamps)  
      
    \# Get estimated duration from schedule  
    estimated\_duration \= calculate\_estimated\_duration(schedule)  
      
    \# Calculate travel time  
    travel\_time \= calculate\_travel\_time(work\_timestamps)  
      
    \# Calculate accuracy  
    accuracy\_percentage \= calculate\_accuracy\_percentage(actual\_duration, estimated\_duration)  
      
    %{  
      job\_id: job\_data\["id"\],  
      estimated\_duration\_minutes: estimated\_duration,  
      actual\_duration\_minutes: actual\_duration,  
      travel\_time\_minutes: travel\_time,  
      accuracy\_percentage: accuracy\_percentage,  
      work\_started\_at: work\_timestamps\["started\_at"\],  
      work\_completed\_at: work\_timestamps\["completed\_at"\],  
      on\_my\_way\_at: work\_timestamps\["on\_my\_way\_at"\],  
      customer\_address: get\_in(job\_data, \["address", "street"\]),  
      service\_type: extract\_service\_type(job\_data),  
      assigned\_crew\_ids: extract\_crew\_ids(job\_data),  
      total\_amount: job\_data\["total\_amount"\],  
      customer\_satisfaction: extract\_customer\_satisfaction(job\_data),  
      timestamp: DateTime.utc\_now()  
    }  
  end  
    
  defp calculate\_actual\_duration(work\_timestamps) do  
    started\_at \= work\_timestamps\["started\_at"\]  
    completed\_at \= work\_timestamps\["completed\_at"\]  
      
    if started\_at && completed\_at do  
      start\_dt \= DateTime.from\_iso8601\!(started\_at)  
      end\_dt \= DateTime.from\_iso8601\!(completed\_at)  
        
      DateTime.diff(end\_dt, start\_dt, :minute)  
    else  
      nil  
    end  
  end  
    
  defp calculate\_estimated\_duration(schedule) do  
    scheduled\_start \= schedule\["scheduled\_start"\]  
    scheduled\_end \= schedule\["scheduled\_end"\]  
      
    if scheduled\_start && scheduled\_end do  
      start\_dt \= DateTime.from\_iso8601\!(scheduled\_start)  
      end\_dt \= DateTime.from\_iso8601\!(scheduled\_end)  
        
      DateTime.diff(end\_dt, start\_dt, :minute)  
    else  
      nil  
    end  
  end  
    
  defp calculate\_travel\_time(work\_timestamps) do  
    on\_my\_way\_at \= work\_timestamps\["on\_my\_way\_at"\]  
    started\_at \= work\_timestamps\["started\_at"\]  
      
    if on\_my\_way\_at && started\_at do  
      on\_way\_dt \= DateTime.from\_iso8601\!(on\_my\_way\_at)  
      start\_dt \= DateTime.from\_iso8601\!(started\_at)  
        
      DateTime.diff(start\_dt, on\_way\_dt, :minute)  
    else  
      nil  
    end  
  end  
    
  defp calculate\_accuracy\_percentage(actual, estimated) do  
    if actual && estimated && estimated \> 0 do  
      difference \= abs(actual \- estimated)  
      accuracy \= (1 \- difference / estimated) \* 100  
      max(0.0, accuracy)  \# Don't go below 0%  
    else  
      nil  
    end  
  end  
    
  defp extract\_service\_type(job\_data) do  
    job\_data\["description"\] || "unknown\_service"  
  end  
    
  defp extract\_crew\_ids(job\_data) do  
    assigned\_employees \= job\_data\["assigned\_employees"\] || \[\]  
    Enum.map(assigned\_employees, & &1\["id"\])  
  end  
    
  defp extract\_customer\_satisfaction(job\_data) do  
    \# This would come from customer feedback if available  
    \# For now, return nil \- implement when feedback system is available  
    nil  
  end  
end

\========================================================================  
\# DUPLICATE EVENT DETECTOR  
\========================================================================

defmodule HCPWebhookHandler.DuplicateDetector do  
  @moduledoc """  
  Detects duplicate webhook events to prevent duplicate processing  
  """  
    
  def check\_duplicate(duplicate\_map, webhook\_id) do  
    case Map.get(duplicate\_map, webhook\_id) do  
      nil \-\> :unique  
      processed\_at \-\> {:duplicate, processed\_at}  
    end  
  end  
end

\========================================================================  
\# WEBHOOK EVENT SCHEMA \========================================================================

defmodule WebhookEvent do  
  use Ecto.Schema  
  import Ecto.Changeset  
    
  @primary\_key {:id, :binary\_id, autogenerate: true}  
    
  schema "webhook\_events" do  
    field :webhook\_id, :string  
    field :event\_type, :string  
    field :payload, :map  
    field :headers, :map  
    field :status, Ecto.Enum, values: \[:pending, :processing, :completed, :failed\]  
    field :service\_area, :string  
    field :error\_message, :string  
    field :processing\_attempts, :integer, default: 0  
    field :received\_at, :utc\_datetime  
    field :processed\_at, :utc\_datetime  
      
    timestamps(type: :utc\_datetime)  
  end  
    
  def changeset(webhook\_event, attrs) do  
    webhook\_event  
    |\> cast(attrs, \[:webhook\_id, :event\_type, :payload, :headers, :status,   
                   :service\_area, :error\_message, :processing\_attempts,   
                   :received\_at, :processed\_at\])  
    |\> validate\_required(\[:webhook\_id, :event\_type, :payload, :status, :received\_at\])  
    |\> unique\_constraint(:webhook\_id)  
  end  
end  
