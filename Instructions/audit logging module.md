\========================================================================  
\# AUDIT LOGGING MODULE \- Complete Event Sourcing & ML Training Data  
\========================================================================

defmodule AuditLogging do  
  @moduledoc """  
  Complete audit trail system with event sourcing for compliance, debugging, and ML training.  
    
  Features:  
  \- Event sourcing for all system changes  
  \- Territory-specific analytics and reporting  
  \- ML training data extraction from job completions  
  \- Performance metrics calculation and caching  
  \- Real-time dashboard feeds via Phoenix PubSub  
  """  
    
  use GenServer  
  import Ecto.Query  
  require Logger  
    
  alias AuditLogging.{Repo, AuditEvent, JobPerformance, PerformanceMetrics}  
    
  \# State structure for metrics caching and real-time processing  
  defstruct \[  
    event\_buffer: \[\],             \# Buffer events for batch processing  
    metrics\_cache: %{},           \# Cached metrics to avoid recalculation  
    territory\_counters: %{        \# Real-time territory counters  
      texas: %{bookings: 0, completions: 0, cancellations: 0},  
      california: %{bookings: 0, completions: 0, cancellations: 0}  
    },  
    last\_metrics\_update: nil,  
    buffer\_size: 0,  
    max\_buffer\_size: 100  
  \]  
    
  \=======================================================================  
  \# PUBLIC API  
  \=======================================================================  
    
  def start\_link(opts \\\\ \[\]) do  
    GenServer.start\_link(\_\_MODULE\_\_, %\_\_MODULE\_\_{},   
      opts \++ \[name: \_\_MODULE\_\_\])  
  end  
    
  @doc """  
  Log system event with territory awareness  
    
  \#\# Examples  
      iex\> AuditLogging.log\_event("created", "booking", "book\_123", %{customer\_id: "cust\_456"}, "ai\_agent")  
      :ok  
  """  
  def log\_event(event\_type, entity\_type, entity\_id, changes, actor\_type, opts \\\\ \[\]) do  
    GenServer.cast(\_\_MODULE\_\_, {:log\_event, event\_type, entity\_type, entity\_id, changes, actor\_type, opts})  
  end  
    
  @doc """  
  Get complete audit trail for entity  
  """  
  def get\_audit\_trail(entity\_type, entity\_id, opts \\\\ \[\]) do  
    GenServer.call(\_\_MODULE\_\_, {:get\_audit\_trail, entity\_type, entity\_id, opts})  
  end  
    
  @doc """  
  Get user actions within date range  
  """  
  def get\_user\_actions(actor\_id, date\_range \\\\ nil) do  
    GenServer.call(\_\_MODULE\_\_, {:get\_user\_actions, actor\_id, date\_range})  
  end  
    
  @doc """  
  Get complete booking history with performance data  
  """  
  def get\_booking\_history(booking\_id) do  
    GenServer.call(\_\_MODULE\_\_, {:get\_booking\_history, booking\_id})  
  end  
    
  @doc """  
  Log job completion from HCP webhook for ML training  
  """  
  def log\_job\_completion(hcp\_job\_data) do  
    GenServer.cast(\_\_MODULE\_\_, {:log\_job\_completion, hcp\_job\_data})  
  end  
    
  @doc """  
  Import historical job performance data for DSPy training  
  """  
  def import\_historical\_job\_performance(job\_data) do  
    GenServer.cast(\_\_MODULE\_\_, {:import\_job\_performance, job\_data})  
  end  
    
  @doc """  
  Get similar completed jobs for DSPy pattern matching  
  """  
  def get\_similar\_completed\_jobs(service\_request, limit \\\\ 10\) do  
    GenServer.call(\_\_MODULE\_\_, {:get\_similar\_jobs, service\_request, limit})  
  end  
    
  @doc """  
  Get crew performance metrics for specific date range  
  """  
  def get\_crew\_performance\_metrics(crew\_id, date\_range \\\\ nil) do  
    GenServer.call(\_\_MODULE\_\_, {:get\_crew\_performance, crew\_id, date\_range})  
  end  
    
  @doc """  
  Get territory-specific analytics  
  """  
  def get\_territory\_analytics(service\_area, date\_range, metrics \\\\ \[:all\]) do  
    GenServer.call(\_\_MODULE\_\_, {:get\_territory\_analytics, service\_area, date\_range, metrics})  
  end  
    
  @doc """  
  Get recent job performance for DSPy retraining  
  """  
  def get\_recent\_job\_performance(opts \\\\ \[\]) do  
    days \= Keyword.get(opts, :days, 30\)  
    service\_area \= Keyword.get(opts, :service\_area, nil)  
    GenServer.call(\_\_MODULE\_\_, {:get\_recent\_performance, days, service\_area})  
  end  
    
  @doc """  
  Calculate and cache performance metrics  
  """  
  def refresh\_performance\_metrics(service\_area \\\\ nil) do  
    GenServer.call(\_\_MODULE\_\_, {:refresh\_metrics, service\_area})  
  end  
    
  \# \==============================================================================  
  \# GENSERVER CALLBACKS  
  \# \==============================================================================  
    
  def init(state) do  
    \# Schedule periodic metrics calculation  
    :timer.send\_interval(300\_000, :calculate\_metrics)  \# Every 5 minutes  
      
    \# Schedule buffer flush  
    :timer.send\_interval(30\_000, :flush\_buffer)  \# Every 30 seconds  
      
    \# Subscribe to all system events  
    Phoenix.PubSub.subscribe(MyApp.PubSub, "booking\_events")  
    Phoenix.PubSub.subscribe(MyApp.PubSub, "inventory\_events")  
    Phoenix.PubSub.subscribe(MyApp.PubSub, "crew\_events")  
    Phoenix.PubSub.subscribe(MyApp.PubSub, "hcp\_webhooks")  
      
    Logger.info("AuditLogging started with territory-specific tracking")  
      
    {:ok, state}  
  end  
    
  def handle\_cast({:log\_event, event\_type, entity\_type, entity\_id, changes, actor\_type, opts}, state) do  
    \# Extract service area for territory tracking  
    service\_area \= extract\_service\_area(changes, opts)  
      
    \# Create audit event  
    event\_data \= %{  
      event\_type: event\_type,  
      entity\_type: entity\_type,  
      entity\_id: entity\_id,  
      actor\_type: actor\_type,  
      actor\_id: Keyword.get(opts, :actor\_id),  
      changes: changes,  
      metadata: Keyword.get(opts, :metadata, %{}),  
      service\_area: service\_area,  
      ip\_address: Keyword.get(opts, :ip\_address),  
      user\_agent: Keyword.get(opts, :user\_agent),  
      created\_at: DateTime.utc\_now()  
    }  
      
    \# Add to buffer for batch processing  
    updated\_buffer \= \[event\_data | state.event\_buffer\]  
    updated\_size \= state.buffer\_size \+ 1  
      
    \# Update territory counters for real-time stats  
    updated\_counters \= update\_territory\_counters(state.territory\_counters, event\_type, service\_area)  
      
    \# Flush buffer if it's getting full  
    if updated\_size \>= state.max\_buffer\_size do  
      flush\_event\_buffer(updated\_buffer)  
        
      {:noreply, %{state |  
        event\_buffer: \[\],  
        buffer\_size: 0,  
        territory\_counters: updated\_counters  
      }}  
    else  
      {:noreply, %{state |  
        event\_buffer: updated\_buffer,  
        buffer\_size: updated\_size,  
        territory\_counters: updated\_counters  
      }}  
    end  
  end  
    
  def handle\_cast({:log\_job\_completion, hcp\_job\_data}, state) do  
    \# Process job completion for performance tracking and ML training  
    spawn\_link(fn \-\> process\_job\_completion(hcp\_job\_data) end)  
    {:noreply, state}  
  end  
    
  def handle\_cast({:import\_job\_performance, job\_data}, state) do  
    \# Import historical performance data  
    spawn\_link(fn \-\> import\_performance\_data(job\_data) end)  
    {:noreply, state}  
  end  
    
  def handle\_call({:get\_audit\_trail, entity\_type, entity\_id, opts}, \_from, state) do  
    limit \= Keyword.get(opts, :limit, 100\)  
    service\_area \= Keyword.get(opts, :service\_area)  
      
    query \= from(ae in AuditEvent,  
      where: ae.entity\_type \== ^entity\_type and ae.entity\_id \== ^entity\_id,  
      order\_by: \[desc: ae.created\_at\],  
      limit: ^limit  
    )  
      
    query \= if service\_area do  
      where(query, \[ae\], ae.service\_area \== ^service\_area)  
    else  
      query  
    end  
      
    events \= Repo.all(query)  
    {:reply, {:ok, events}, state}  
  end  
    
  def handle\_call({:get\_user\_actions, actor\_id, date\_range}, \_from, state) do  
    query \= from(ae in AuditEvent,  
      where: ae.actor\_id \== ^actor\_id,  
      order\_by: \[desc: ae.created\_at\]  
    )  
      
    query \= if date\_range do  
      {start\_date, end\_date} \= date\_range  
      where(query, \[ae\], ae.created\_at \>= ^start\_date and ae.created\_at \<= ^end\_date)  
    else  
      query  
    end  
      
    actions \= Repo.all(query)  
    {:reply, {:ok, actions}, state}  
  end  
    
  def handle\_call({:get\_booking\_history, booking\_id}, \_from, state) do  
    \# Get all events related to a booking  
    booking\_events \= from(ae in AuditEvent,  
      where: ae.entity\_id \== ^booking\_id and ae.entity\_type \== "booking",  
      order\_by: \[asc: ae.created\_at\]  
    )  
    |\> Repo.all()  
      
    \# Get related job performance if available  
    job\_performance \= from(jp in JobPerformance,  
      where: fragment("?-\>\>'booking\_id' \= ?", jp.metadata, ^booking\_id)  
    )  
    |\> Repo.all()  
      
    history \= %{  
      booking\_events: booking\_events,  
      job\_performance: job\_performance,  
      timeline: build\_booking\_timeline(booking\_events, job\_performance)  
    }  
      
    {:reply, {:ok, history}, state}  
  end  
    
  def handle\_call({:get\_similar\_jobs, service\_request, limit}, \_from, state) do  
    service\_area \= determine\_service\_area\_from\_address(service\_request.customer\_address)  
      
    \# Find similar jobs based on service type, area, and house characteristics  
    similar\_jobs \= from(jp in JobPerformance,  
      where: jp.service\_type \== ^service\_request.service\_type and  
             jp.service\_area \== ^service\_area and  
             not is\_nil(jp.actual\_duration),  
      order\_by: \[desc: jp.created\_at\],  
      limit: ^limit  
    )  
    |\> Repo.all()  
      
    {:reply, {:ok, similar\_jobs}, state}  
  end  
    
  def handle\_call({:get\_crew\_performance, crew\_id, date\_range}, \_from, state) do  
    \# Get cached metrics first  
    cache\_key \= "crew\_\#{crew\_id}\_\#{hash\_date\_range(date\_range)}"  
      
    case Map.get(state.metrics\_cache, cache\_key) do  
      nil \-\>  
        \# Calculate fresh metrics  
        performance\_data \= calculate\_crew\_performance(crew\_id, date\_range)  
          
        \# Cache the result  
        updated\_cache \= Map.put(state.metrics\_cache, cache\_key, performance\_data)  
          
        {:reply, {:ok, performance\_data}, %{state | metrics\_cache: updated\_cache}}  
          
      cached\_data \-\>  
        {:reply, {:ok, cached\_data}, state}  
    end  
  end  
    
  def handle\_call({:get\_territory\_analytics, service\_area, date\_range, metrics}, \_from, state) do  
    analytics\_data \= calculate\_territory\_analytics(service\_area, date\_range, metrics)  
    {:reply, {:ok, analytics\_data}, state}  
  end  
    
  def handle\_call({:get\_recent\_performance, days, service\_area}, \_from, state) do  
    cutoff\_date \= DateTime.utc\_now() |\> DateTime.add(-days \* 24 \* 3600, :second)  
      
    query \= from(jp in JobPerformance,  
      where: jp.created\_at \>= ^cutoff\_date and not is\_nil(jp.actual\_duration),  
      order\_by: \[desc: jp.created\_at\]  
    )  
      
    query \= if service\_area do  
      where(query, \[jp\], jp.service\_area \== ^service\_area)  
    else  
      query  
    end  
      
    performance\_data \= Repo.all(query)  
    {:reply, {:ok, performance\_data}, state}  
  end  
    
  def handle\_call({:refresh\_metrics, service\_area}, \_from, state) do  
    \# Trigger metrics recalculation  
    spawn\_link(fn \-\> recalculate\_all\_metrics(service\_area) end)  
      
    \# Clear relevant cache entries  
    cache\_pattern \= if service\_area, do: "\_\#{service\_area}", else: ""  
    updated\_cache \= Enum.reduce(state.metrics\_cache, %{}, fn {key, value}, acc \-\>  
      if String.contains?(key, cache\_pattern) do  
        acc  
      else  
        Map.put(acc, key, value)  
      end  
    end)  
      
    {:reply, :ok, %{state | metrics\_cache: updated\_cache}}  
  end  
    
  \# Handle system events for automatic logging  
  def handle\_info({:booking\_created, event\_data}, state) do  
    log\_event("created", "booking", event\_data.booking\_id, event\_data, "system")  
    {:noreply, state}  
  end  
    
  def handle\_info({:booking\_completed, event\_data}, state) do  
    log\_event("completed", "booking", event\_data.booking\_id, event\_data, "system")  
    {:noreply, state}  
  end  
    
  def handle\_info({:slot\_reserved, event\_data}, state) do  
    log\_event("reserved", "time\_slot", event\_data.reservation\_id, event\_data, "system")  
    {:noreply, state}  
  end  
    
  def handle\_info({:crew\_created, event\_data}, state) do  
    log\_event("created", "crew", event\_data.crew.id, event\_data, "system")  
    {:noreply, state}  
  end  
    
  \# Periodic buffer flush  
  def handle\_info(:flush\_buffer, state) do  
    if state.buffer\_size \> 0 do  
      flush\_event\_buffer(state.event\_buffer)  
        
      {:noreply, %{state |  
        event\_buffer: \[\],  
        buffer\_size: 0  
      }}  
    else  
      {:noreply, state}  
    end  
  end  
    
  \# Periodic metrics calculation  
  def handle\_info(:calculate\_metrics, state) do  
    \# Queue metrics calculation job  
    %{action: "calculate\_daily\_metrics", date: Date.utc\_today()}  
    |\> MetricsCalculationJob.new()  
    |\> Oban.insert()  
      
    {:noreply, %{state | last\_metrics\_update: DateTime.utc\_now()}}  
  end  
    
  \# \==============================================================================  
  \# PRIVATE HELPER FUNCTIONS  
  \# \==============================================================================  
    
  defp extract\_service\_area(changes, opts) do  
    \# Try to extract service area from various sources  
    cond do  
      service\_area \= Keyword.get(opts, :service\_area) \-\> service\_area  
      service\_area \= Map.get(changes, :service\_area) \-\> service\_area  
      service\_area \= Map.get(changes, "service\_area") \-\> service\_area  
      customer\_address \= Map.get(changes, :customer\_address) \-\> determine\_service\_area\_from\_address(customer\_address)  
      customer\_address \= Map.get(changes, "customer\_address") \-\> determine\_service\_area\_from\_address(customer\_address)  
      true \-\> nil  
    end  
  end  
    
  defp determine\_service\_area\_from\_address(address) when is\_binary(address) do  
    address\_lower \= String.downcase(address)  
    cond do  
      String.contains?(address\_lower, "texas") or String.contains?(address\_lower, " tx ") \-\> "texas"  
      String.contains?(address\_lower, "california") or String.contains?(address\_lower, " ca ") \-\> "california"  
      true \-\> nil  
    end  
  end  
  defp determine\_service\_area\_from\_address(\_), do: nil  
    
  defp update\_territory\_counters(counters, event\_type, service\_area) when is\_binary(service\_area) do  
    service\_area\_atom \= String.to\_atom(service\_area)  
    current\_counters \= Map.get(counters, service\_area\_atom, %{bookings: 0, completions: 0, cancellations: 0})  
      
    updated\_counters \= case event\_type do  
      "created" \-\> %{current\_counters | bookings: current\_counters.bookings \+ 1}  
      "completed" \-\> %{current\_counters | completions: current\_counters.completions \+ 1}  
      "cancelled" \-\> %{current\_counters | cancellations: current\_counters.cancellations \+ 1}  
      \_ \-\> current\_counters  
    end  
      
    Map.put(counters, service\_area\_atom, updated\_counters)  
  end  
  defp update\_territory\_counters(counters, \_event\_type, \_service\_area), do: counters  
    
  defp flush\_event\_buffer(events) when length(events) \> 0 do  
    \# Batch insert audit events  
    event\_structs \= Enum.map(events, fn event \-\>  
      %{  
        event\_type: event.event\_type,  
        entity\_type: event.entity\_type,  
        entity\_id: event.entity\_id,  
        actor\_type: event.actor\_type,  
        actor\_id: event.actor\_id,  
        changes: event.changes,  
        metadata: event.metadata,  
        service\_area: event.service\_area,  
        ip\_address: event.ip\_address,  
        user\_agent: event.user\_agent,  
        created\_at: event.created\_at,  
        inserted\_at: DateTime.utc\_now(),  
        updated\_at: DateTime.utc\_now()  
      }  
    end)  
      
    {count, \_} \= Repo.insert\_all(AuditEvent, event\_structs)  
      
    Logger.debug("Flushed \#{count} audit events to database")  
      
    \# Publish real-time updates  
    Phoenix.PubSub.broadcast(  
      MyApp.PubSub,  
      "audit\_updates",  
      {:events\_logged, length(events)}  
    )  
  end  
  defp flush\_event\_buffer(\[\]), do: :ok  
    
  defp process\_job\_completion(hcp\_job\_data) do  
    work\_timestamps \= hcp\_job\_data\["work\_timestamps"\] || %{}  
    assigned\_employees \= hcp\_job\_data\["assigned\_employees"\] || \[\]  
      
    \# Parse timestamps  
    started\_at \= parse\_hcp\_timestamp(work\_timestamps\["started\_at"\])  
    completed\_at \= parse\_hcp\_timestamp(work\_timestamps\["completed\_at"\])  
    on\_my\_way\_at \= parse\_hcp\_timestamp(work\_timestamps\["on\_my\_way\_at"\])  
      
    if started\_at && completed\_at do  
      \# Calculate performance metrics  
      actual\_duration \= DateTime.diff(completed\_at, started\_at, :minute)  
      travel\_time \= if on\_my\_way\_at && started\_at do  
        DateTime.diff(started\_at, on\_my\_way\_at, :minute)  
      end  
        
      \# Extract job details  
      service\_area \= determine\_service\_area\_from\_hcp\_job(hcp\_job\_data)  
      customer\_address \= extract\_customer\_address\_from\_hcp(hcp\_job\_data)  
        
      \# Create performance record for ML training  
      performance\_attrs \= %{  
        hcp\_job\_id: hcp\_job\_data\["id"\],  
        estimated\_duration: extract\_estimated\_duration(hcp\_job\_data),  
        actual\_duration: actual\_duration,  
        travel\_time: travel\_time,  
        crew\_id: extract\_crew\_id\_from\_employees(assigned\_employees),  
        service\_type: extract\_service\_type\_from\_hcp(hcp\_job\_data),  
        service\_area: service\_area,  
        bedrooms: extract\_bedrooms(hcp\_job\_data),  
        bathrooms: extract\_bathrooms(hcp\_job\_data),  
        square\_feet: extract\_square\_feet(hcp\_job\_data),  
        customer\_address: customer\_address,  
        accuracy\_score: calculate\_accuracy\_score(extract\_estimated\_duration(hcp\_job\_data), actual\_duration),  
        customer\_satisfaction: extract\_customer\_satisfaction(hcp\_job\_data),  
        route\_position: extract\_route\_position(hcp\_job\_data),  
        created\_at: DateTime.utc\_now()  
      }  
        
      \# Insert performance data  
      %JobPerformance{}  
      |\> JobPerformance.changeset(performance\_attrs)  
      |\> Repo.insert()  
      |\> case do  
        {:ok, performance} \-\>  
          Logger.info("Logged job performance for ML training: \#{hcp\_job\_data\["id"\]}")  
            
          \# Check if we should trigger DSPy retraining  
          if should\_trigger\_retraining?(performance) do  
            %{action: "retrain\_dspy\_model", service\_area: service\_area}  
            |\> DSPyRetrainingJob.new()  
            |\> Oban.insert()  
          end  
            
        {:error, changeset} \-\>  
          Logger.error("Failed to log job performance: \#{inspect(changeset.errors)}")  
      end  
    end  
  end  
    
  defp import\_performance\_data(job\_data) do  
    \# Import historical performance data (from job\_data parameter, not HCP webhook)  
    performance\_attrs \= %{  
      hcp\_job\_id: job\_data.hcp\_job\_id,  
      estimated\_duration: job\_data\[:estimated\_duration\],  
      actual\_duration: job\_data.actual\_duration,  
      travel\_time: job\_data\[:travel\_time\],  
      crew\_id: List.first(job\_data.crew\_ids || \[\]),  
      service\_type: job\_data.service\_type,  
      service\_area: determine\_service\_area\_from\_address(job\_data.customer\_address),  
      customer\_address: job\_data.customer\_address,  
      accuracy\_score: if(job\_data\[:estimated\_duration\] && job\_data.actual\_duration,  
        do: calculate\_accuracy\_score(job\_data.estimated\_duration, job\_data.actual\_duration)),  
      created\_at: job\_data\[:completion\_timestamp\] || DateTime.utc\_now()  
    }  
      
    %JobPerformance{}  
    |\> JobPerformance.changeset(performance\_attrs)  
    |\> Repo.insert()  
  end  
    
  defp calculate\_crew\_performance(crew\_id, date\_range) do  
    {start\_date, end\_date} \= normalize\_date\_range(date\_range)  
      
    \# Get job performance data for crew  
    performance\_data \= from(jp in JobPerformance,  
      where: jp.crew\_id \== ^crew\_id and  
             jp.created\_at \>= ^start\_date and  
             jp.created\_at \<= ^end\_date and  
             not is\_nil(jp.actual\_duration),  
      order\_by: \[desc: jp.created\_at\]  
    )  
    |\> Repo.all()  
      
    if Enum.empty?(performance\_data) do  
      %{  
        crew\_id: crew\_id,  
        jobs\_completed: 0,  
        avg\_duration\_accuracy: 0,  
        avg\_customer\_satisfaction: 0,  
        total\_revenue: 0,  
        efficiency\_score: 0  
      }  
    else  
      %{  
        crew\_id: crew\_id,  
        jobs\_completed: length(performance\_data),  
        avg\_duration\_accuracy: calculate\_avg\_accuracy(performance\_data),  
        avg\_customer\_satisfaction: calculate\_avg\_satisfaction(performance\_data),  
        avg\_actual\_duration: calculate\_avg\_duration(performance\_data),  
        on\_time\_percentage: calculate\_on\_time\_percentage(performance\_data),  
        efficiency\_score: calculate\_efficiency\_score(performance\_data),  
        service\_areas: Enum.uniq(Enum.map(performance\_data, & &1.service\_area)),  
        date\_range: {start\_date, end\_date}  
      }  
    end  
  end  
    
  defp calculate\_territory\_analytics(service\_area, date\_range, metrics) do  
    {start\_date, end\_date} \= normalize\_date\_range(date\_range)  
      
    base\_analytics \= %{  
      service\_area: service\_area,  
      date\_range: {start\_date, end\_date}  
    }  
      
    \# Calculate requested metrics  
    if :all in metrics or :bookings in metrics do  
      booking\_stats \= get\_booking\_statistics(service\_area, start\_date, end\_date)  
      base\_analytics \= Map.merge(base\_analytics, booking\_stats)  
    end  
      
    if :all in metrics or :performance in metrics do  
      performance\_stats \= get\_performance\_statistics(service\_area, start\_date, end\_date)  
      base\_analytics \= Map.merge(base\_analytics, performance\_stats)  
    end  
      
    if :all in metrics or :crews in metrics do  
      crew\_stats \= get\_crew\_statistics(service\_area, start\_date, end\_date)  
      base\_analytics \= Map.merge(base\_analytics, crew\_stats)  
    end  
      
    base\_analytics  
  end  
    
  defp get\_booking\_statistics(service\_area, start\_date, end\_date) do  
    booking\_events \= from(ae in AuditEvent,  
      where: ae.service\_area \== ^service\_area and  
             ae.entity\_type \== "booking" and  
             ae.created\_at \>= ^start\_date and  
             ae.created\_at \<= ^end\_date  
    )  
    |\> Repo.all()  
      
    %{  
      total\_bookings: count\_events\_by\_type(booking\_events, "created"),  
      completed\_bookings: count\_events\_by\_type(booking\_events, "completed"),  
      cancelled\_bookings: count\_events\_by\_type(booking\_events, "cancelled"),  
      booking\_conversion\_rate: calculate\_conversion\_rate(booking\_events)  
    }  
  end  
    
  defp get\_performance\_statistics(service\_area, start\_date, end\_date) do  
    performance\_data \= from(jp in JobPerformance,  
      where: jp.service\_area \== ^service\_area and  
             jp.created\_at \>= ^start\_date and  
             jp.created\_at \<= ^end\_date and  
             not is\_nil(jp.actual\_duration)  
    )  
    |\> Repo.all()  
      
    if Enum.empty?(performance\_data) do  
      %{avg\_job\_duration: 0, avg\_accuracy\_score: 0, total\_jobs\_completed: 0}  
    else  
      %{  
        avg\_job\_duration: calculate\_avg\_duration(performance\_data),  
        avg\_accuracy\_score: calculate\_avg\_accuracy(performance\_data),  
        total\_jobs\_completed: length(performance\_data),  
        revenue\_per\_job: calculate\_avg\_revenue\_per\_job(performance\_data)  
      }  
    end  
  end  
    
  defp get\_crew\_statistics(service\_area, start\_date, end\_date) do  
    \# Get crew performance from audit events  
    crew\_events \= from(ae in AuditEvent,  
      where: ae.service\_area \== ^service\_area and  
             ae.entity\_type \== "crew" and  
             ae.created\_at \>= ^start\_date and  
             ae.created\_at \<= ^end\_date  
    )  
    |\> Repo.all()  
      
    %{  
      active\_crews: count\_unique\_entities(crew\_events),  
      crew\_utilization: calculate\_crew\_utilization(service\_area, start\_date, end\_date)  
    }  
  end  
    
  \# Utility functions  
  defp parse\_hcp\_timestamp(timestamp\_string) when is\_binary(timestamp\_string) do  
    case DateTime.from\_iso8601(timestamp\_string) do  
      {:ok, datetime, \_} \-\> datetime  
      \_ \-\> nil  
    end  
  end  
  defp parse\_hcp\_timestamp(\_), do: nil  
    
  defp determine\_service\_area\_from\_hcp\_job(job\_data) do  
    if address \= job\_data\["address"\] do  
      address\_string \= "\#{address\["city"\]}, \#{address\["state"\]}"  
      determine\_service\_area\_from\_address(address\_string)  
    else  
      nil  
    end  
  end  
    
  defp extract\_customer\_address\_from\_hcp(job\_data) do  
    if address \= job\_data\["address"\] do  
      "\#{address\["street"\] || ""}, \#{address\["city"\] || ""}, \#{address\["state"\] || ""} \#{address\["zip"\] || ""}"  
      |\> String.trim()  
    else  
      nil  
    end  
  end  
    
  defp extract\_estimated\_duration(job\_data) do  
    \# Try to extract from various HCP fields  
    cond do  
      duration \= job\_data\["estimated\_duration"\] \-\> duration  
      total\_amount \= job\_data\["total\_amount"\] \-\> estimate\_duration\_from\_amount(total\_amount)  
      true \-\> nil  
    end  
  end  
    
  defp extract\_crew\_id\_from\_employees(assigned\_employees) do  
    \# Map HCP employee IDs to crew ID  
    hcp\_employee\_ids \= Enum.map(assigned\_employees, & &1\["id"\])  
      
    case CrewManagement.find\_crew\_by\_hcp\_employees(hcp\_employee\_ids) do  
      {:ok, crew} \-\> crew.id  
      \_ \-\> nil  
    end  
  end  
    
  defp extract\_service\_type\_from\_hcp(job\_data) do  
    \# Extract service type from job description or line items  
    cond do  
      description \= job\_data\["description"\] \-\> classify\_service\_type(description)  
      line\_items \= job\_data\["line\_items"\] \-\> classify\_from\_line\_items(line\_items)  
      true \-\> "unknown"  
    end  
  end  
    
  defp classify\_service\_type(description) when is\_binary(description) do  
    description\_lower \= String.downcase(description)  
    cond do  
      String.contains?(description\_lower, "deep clean") \-\> "whole\_house\_deep\_clean"  
      String.contains?(description\_lower, "move out") \-\> "move\_out\_clean"  
      String.contains?(description\_lower, "standard") \-\> "standard\_house\_clean"  
      true \-\> "general\_clean"  
    end  
  end  
  defp classify\_service\_type(\_), do: "unknown"  
    
  defp classify\_from\_line\_items(line\_items) when is\_list(line\_items) do  
    \# Analyze line items to determine service type  
    "general\_clean"  \# Placeholder implementation  
  end  
  defp classify\_from\_line\_items(\_), do: "unknown"  
    
  defp extract\_bedrooms(job\_data) do  
    \# Extract from job fields or description  
    job\_data\["bedrooms"\] || extract\_number\_from\_description(job\_data\["description"\], "bedroom")  
  end  
    
  defp extract\_bathrooms(job\_data) do  
    job\_data\["bathrooms"\] || extract\_number\_from\_description(job\_data\["description"\], "bathroom")  
  end  
    
  defp extract\_square\_feet(job\_data) do  
    job\_data\["square\_feet"\] || extract\_number\_from\_description(job\_data\["description"\], "sq ft")  
  end  
    
  defp extract\_number\_from\_description(description, term) when is\_binary(description) do  
    \# Use regex to extract numbers near specific terms  
    regex \= \~r/(\\d+)\\s\*\#{term}/i  
    case Regex.run(regex, description) do  
      \[\_, number\] \-\> String.to\_integer(number)  
      \_ \-\> nil  
    end  
  end  
  defp extract\_number\_from\_description(\_, \_), do: nil  
    
  defp calculate\_accuracy\_score(estimated, actual) when is\_number(estimated) and is\_number(actual) do  
    diff\_percentage \= abs(estimated \- actual) / estimated  
    max(0, 1.0 \- diff\_percentage) |\> Decimal.from\_float() |\> Decimal.round(3)  
  end  
  defp calculate\_accuracy\_score(\_, \_), do: nil  
    
  defp extract\_customer\_satisfaction(job\_data) do  
    \# Try to extract from ratings or feedback  
    job\_data\["rating"\] || job\_data\["customer\_rating"\]  
  end  
    
  defp extract\_route\_position(job\_data) do  
    \# Extract route position from metadata if available  
    get\_in(job\_data, \["metadata", "route\_position"\])  
  end  
    
  defp should\_trigger\_retraining?(performance) do  
    \# Simple rule: retrain if we have accumulated enough new data  
    recent\_count \= from(jp in JobPerformance,  
      where: jp.service\_area \== ^performance.service\_area and  
             jp.created\_at \>= ago(7, "day"),  
      select: count(jp.id)  
    )  
    |\> Repo.one()  
      
    recent\_count \>= 10  \# Retrain if we have 10+ new jobs in past week  
  end  
    
  defp estimate\_duration\_from\_amount(amount) when is\_number(amount) do  
    \# Rough estimate: $50/hour average  
    round(amount / 50 \* 60\)  \# Convert to minutes  
  end  
  defp estimate\_duration\_from\_amount(\_), do: nil  
    
  defp normalize\_date\_range(nil) do  
    \# Default to last 30 days  
    end\_date \= DateTime.utc\_now()  
    start\_date \= DateTime.add(end\_date, \-30 \* 24 \* 3600, :second)  
    {start\_date, end\_date}  
  end  
  defp normalize\_date\_range({start\_date, end\_date}) do  
    {start\_date, end\_date}  
  end  
    
  defp hash\_date\_range(date\_range) do  
    :crypto.hash(:md5, inspect(date\_range)) |\> Base.encode16() |\> String.slice(0, 8\)  
  end  
    
  defp calculate\_avg\_accuracy(performance\_data) do  
    accuracies \= Enum.filter(performance\_data, & &1.accuracy\_score)  
                |\> Enum.map(& Decimal.to\_float(&1.accuracy\_score))  
      
    if Enum.empty?(accuracies) do  
      0  
    else  
      Enum.sum(accuracies) / length(accuracies)  
    end  
  end  
    
  defp calculate\_avg\_satisfaction(performance\_data) do  
    satisfactions \= Enum.filter(performance\_data, & &1.customer\_satisfaction)  
                   |\> Enum.map(& &1.customer\_satisfaction)  
      
    if Enum.empty?(satisfactions) do  
      0  
    else  
      Enum.sum(satisfactions) / length(satisfactions)  
    end  
  end  
    
  defp calculate\_avg\_duration(performance\_data) do  
    durations \= Enum.map(performance\_data, & &1.actual\_duration)  
    Enum.sum(durations) / length(durations)  
  end  
    
  defp calculate\_on\_time\_percentage(performance\_data) do  
    \# Calculate percentage of jobs completed within estimated time \+/- 15%  
    on\_time\_jobs \= Enum.count(performance\_data, fn job \-\>  
      if job.estimated\_duration do  
        variance \= abs(job.actual\_duration \- job.estimated\_duration) / job.estimated\_duration  
        variance \<= 0.15  
      else  
        false  
      end  
    end)  
      
    (on\_time\_jobs / length(performance\_data)) \* 100  
  end  
    
  defp calculate\_efficiency\_score(performance\_data) do  
    \# Composite score based on accuracy, satisfaction, and timeliness  
    accuracy\_score \= calculate\_avg\_accuracy(performance\_data)  
    satisfaction\_score \= calculate\_avg\_satisfaction(performance\_data) / 10.0  \# Normalize to 0-1  
    on\_time\_score \= calculate\_on\_time\_percentage(performance\_data) / 100.0    \# Normalize to 0-1  
      
    (accuracy\_score \* 0.4) \+ (satisfaction\_score \* 0.4) \+ (on\_time\_score \* 0.2)  
  end  
    
  defp count\_events\_by\_type(events, event\_type) do  
    Enum.count(events, fn event \-\> event.event\_type \== event\_type end)  
  end  
    
  defp calculate\_conversion\_rate(booking\_events) do  
    created\_count \= count\_events\_by\_type(booking\_events, "created")  
    completed\_count \= count\_events\_by\_type(booking\_events, "completed")  
      
    if created\_count \> 0 do  
      (completed\_count / created\_count) \* 100  
    else  
      0  
    end  
  end  
    
  defp count\_unique\_entities(events) do  
    events |\> Enum.map(& &1.entity\_id) |\> Enum.uniq() |\> length()  
  end  
    
  defp calculate\_crew\_utilization(service\_area, start\_date, end\_date) do  
    \# Calculate crew utilization percentage  
    \# This would need integration with crew schedules  
    0.75  \# Placeholder: 75% utilization  
  end  
    
  defp calculate\_avg\_revenue\_per\_job(performance\_data) do  
    \# Calculate average revenue from job amounts  
    \# This would need integration with pricing data  
    250.0  \# Placeholder average  
  end  
    
  defp build\_booking\_timeline(booking\_events, job\_performance) do  
    \# Build chronological timeline of booking lifecycle  
    all\_events \= booking\_events \++   
      Enum.map(job\_performance, fn jp \-\>  
        %{  
          event\_type: "job\_completed",  
          created\_at: jp.created\_at,  
          data: jp  
        }  
      end)  
      
    Enum.sort\_by(all\_events, & &1.created\_at)  
  end  
    
  defp recalculate\_all\_metrics(service\_area) do  
    \# Background job to recalculate all cached metrics  
    Logger.info("Recalculating performance metrics for \#{service\_area || "all territories"}")  
      
    %{action: "recalculate\_metrics", service\_area: service\_area}  
    |\> MetricsCalculationJob.new()  
    |\> Oban.insert()  
  end  
end

\# \==============================================================================  
\# DATABASE SCHEMAS  
\# \==============================================================================

defmodule AuditLogging.AuditEvent do  
  use Ecto.Schema  
  import Ecto.Changeset  
    
  @primary\_key {:id, :binary\_id, autogenerate: true}  
    
  schema "audit\_events" do  
    field :event\_type, :string  \# "created", "updated", "cancelled", "rescheduled"  
    field :entity\_type, :string  \# "booking", "crew", "time\_slot", "customer"  
    field :entity\_id, :string  
    field :actor\_type, :string  \# "ai\_agent", "owner", "customer", "system", "webhook"  
    field :actor\_id, :string  
    field :changes, :map  \# Before/after state  
    field :metadata, :map  \# Additional context  
    field :service\_area, :string  \# "texas" or "california" for territory analytics  
    field :ip\_address, :string  
    field :user\_agent, :string  
    field :created\_at, :utc\_datetime  
      
    timestamps(type: :utc\_datetime)  
  end  
    
  def changeset(audit\_event, attrs) do  
    audit\_event  
    |\> cast(attrs, \[:event\_type, :entity\_type, :entity\_id, :actor\_type, :actor\_id,  
                   :changes, :metadata, :service\_area, :ip\_address, :user\_agent, :created\_at\])  
    |\> validate\_required(\[:event\_type, :entity\_type, :entity\_id, :actor\_type, :created\_at\])  
    |\> validate\_inclusion(:service\_area, \[nil, "texas", "california"\])  
  end  
end

defmodule AuditLogging.JobPerformance do  
  use Ecto.Schema  
  import Ecto.Changeset  
    
  @primary\_key {:id, :binary\_id, autogenerate: true}  
    
  schema "job\_performance" do  
    field :hcp\_job\_id, :string  
    field :estimated\_duration, :integer  \# Minutes from booking  
    field :actual\_duration, :integer     \# Minutes from work\_timestamps  
    field :travel\_time, :integer         \# From on\_my\_way\_at to started\_at  
    field :crew\_id, :string  
    field :service\_type, :string  
    field :service\_area, :string  
    field :bedrooms, :integer  
    field :bathrooms, :integer  
    field :square\_feet, :integer  
    field :customer\_address, :string  
    field :accuracy\_score, :decimal      \# How close estimate was to actual  
    field :customer\_satisfaction, :integer  \# 1-10 rating if available  
    field :route\_position, :integer      \# Position in daily route  
    field :metadata, :map, default: %{}  
      
    timestamps(type: :utc\_datetime)  
  end  
    
  def changeset(job\_performance, attrs) do  
    job\_performance  
    |\> cast(attrs, \[:hcp\_job\_id, :estimated\_duration, :actual\_duration, :travel\_time,  
                   :crew\_id, :service\_type, :service\_area, :bedrooms, :bathrooms,  
                   :square\_feet, :customer\_address, :accuracy\_score,   
                   :customer\_satisfaction, :route\_position, :metadata, :created\_at\])  
    |\> validate\_required(\[:hcp\_job\_id, :actual\_duration\])  
    |\> validate\_inclusion(:service\_area, \[nil, "texas", "california"\])  
    |\> unique\_constraint(:hcp\_job\_id)  
  end  
end

defmodule AuditLogging.PerformanceMetrics do  
  use Ecto.Schema  
  import Ecto.Changeset  
    
  @primary\_key {:id, :binary\_id, autogenerate: true}  
    
  schema "performance\_metrics" do  
    field :metric\_type, :string  \# "crew\_revenue", "job\_efficiency", etc.  
    field :entity\_id, :string    \# crew\_id, service\_type, etc.  
    field :time\_period, :string  \# "daily", "weekly", "monthly"  
    field :service\_area, :string  
    field :metric\_value, :decimal  
    field :metadata, :map, default: %{}  
    field :calculated\_at, :utc\_datetime  
      
    timestamps(type: :utc\_datetime)  
  end  
    
  def changeset(metrics, attrs) do  
    metrics  
    |\> cast(attrs, \[:metric\_type, :entity\_id, :time\_period, :service\_area,  
                   :metric\_value, :metadata, :calculated\_at\])  
    |\> validate\_required(\[:metric\_type, :entity\_id, :time\_period, :service\_area, :metric\_value\])  
    |\> validate\_inclusion(:service\_area, \["texas", "california"\])  
    |\> validate\_inclusion(:time\_period, \["daily", "weekly", "monthly"\])  
  end  
end

\# \==============================================================================  
\# OBAN BACKGROUND JOBS  
\# \==============================================================================

defmodule MetricsCalculationJob do  
  @moduledoc """  
  Background job for calculating and caching performance metrics  
  """  
    
  use Oban.Worker, queue: :metrics, max\_attempts: 2  
    
  @impl Oban.Worker  
  def perform(%Oban.Job{args: %{"action" \=\> "calculate\_daily\_metrics", "date" \=\> date\_string}}) do  
    date \= Date.from\_iso8601\!(date\_string)  
      
    Logger.info("Calculating daily metrics for \#{date}")  
      
    \# Calculate metrics for both territories  
    calculate\_territory\_daily\_metrics("texas", date)  
    calculate\_territory\_daily\_metrics("california", date)  
      
    Logger.info("Daily metrics calculation completed for \#{date}")  
    :ok  
  end  
    
  def perform(%Oban.Job{args: %{"action" \=\> "recalculate\_metrics", "service\_area" \=\> service\_area}}) do  
    Logger.info("Recalculating all metrics for \#{service\_area || "all territories"}")  
      
    if service\_area do  
      recalculate\_territory\_metrics(service\_area)  
    else  
      recalculate\_territory\_metrics("texas")  
      recalculate\_territory\_metrics("california")  
    end  
      
    :ok  
  end  
    
  defp calculate\_territory\_daily\_metrics(service\_area, date) do  
    start\_datetime \= DateTime.new\!(date, \~T\[00:00:00\])  
    end\_datetime \= DateTime.new\!(date, \~T\[23:59:59\])  
      
    \# Calculate crew efficiency metrics  
    calculate\_crew\_efficiency\_metrics(service\_area, start\_datetime, end\_datetime)  
      
    \# Calculate booking conversion metrics  
    calculate\_booking\_conversion\_metrics(service\_area, start\_datetime, end\_datetime)  
      
    \# Calculate job completion metrics  
    calculate\_job\_completion\_metrics(service\_area, start\_datetime, end\_datetime)  
  end  
    
  defp calculate\_crew\_efficiency\_metrics(service\_area, start\_dt, end\_dt) do  
    \# Get all crews in territory  
    crews \= CrewManagement.get\_crews\_by\_service\_area(service\_area)  
      
    Enum.each(crews, fn crew \-\>  
      performance\_data \= AuditLogging.get\_crew\_performance\_metrics(crew.id, {start\_dt, end\_dt})  
        
      \# Store efficiency metric  
      metric\_attrs \= %{  
        metric\_type: "crew\_efficiency",  
        entity\_id: crew.id,  
        time\_period: "daily",  
        service\_area: service\_area,  
        metric\_value: performance\_data.efficiency\_score || 0,  
        metadata: %{  
          jobs\_completed: performance\_data.jobs\_completed,  
          avg\_duration: performance\_data.avg\_actual\_duration  
        },  
        calculated\_at: DateTime.utc\_now()  
      }  
        
      %AuditLogging.PerformanceMetrics{}  
      |\> AuditLogging.PerformanceMetrics.changeset(metric\_attrs)  
      |\> AuditLogging.Repo.insert\!(on\_conflict: :replace\_all, conflict\_target: \[:metric\_type, :entity\_id, :time\_period, :service\_area\])  
    end)  
  end  
    
  defp calculate\_booking\_conversion\_metrics(service\_area, start\_dt, end\_dt) do  
    analytics \= AuditLogging.get\_territory\_analytics(service\_area, {start\_dt, end\_dt}, \[:bookings\])  
      
    metric\_attrs \= %{  
      metric\_type: "booking\_conversion",  
      entity\_id: service\_area,  
      time\_period: "daily",   
      service\_area: service\_area,  
      metric\_value: analytics.booking\_conversion\_rate || 0,  
      metadata: %{  
        total\_bookings: analytics.total\_bookings,  
        completed\_bookings: analytics.completed\_bookings  
      },  
      calculated\_at: DateTime.utc\_now()  
    }  
      
    %AuditLogging.PerformanceMetrics{}  
    |\> AuditLogging.PerformanceMetrics.changeset(metric\_attrs)  
    |\> AuditLogging.Repo.insert\!(on\_conflict: :replace\_all, conflict\_target: \[:metric\_type, :entity\_id, :time\_period, :service\_area\])  
  end  
    
  defp calculate\_job\_completion\_metrics(service\_area, start\_dt, end\_dt) do  
    performance\_stats \= AuditLogging.get\_territory\_analytics(service\_area, {start\_dt, end\_dt}, \[:performance\])  
      
    metric\_attrs \= %{  
      metric\_type: "job\_completion\_rate",  
      entity\_id: service\_area,  
      time\_period: "daily",  
      service\_area: service\_area,  
      metric\_value: performance\_stats.avg\_accuracy\_score || 0,  
      metadata: %{  
        total\_jobs: performance\_stats.total\_jobs\_completed,  
        avg\_duration: performance\_stats.avg\_job\_duration  
      },  
      calculated\_at: DateTime.utc\_now()  
    }  
      
    %AuditLogging.PerformanceMetrics{}  
    |\> AuditLogging.PerformanceMetrics.changeset(metric\_attrs)  
    |\> AuditLogging.Repo.insert\!(on\_conflict: :replace\_all, conflict\_target: \[:metric\_type, :entity\_id, :time\_period, :service\_area\])  
  end  
    
  defp recalculate\_territory\_metrics(service\_area) do  
    \# Recalculate last 30 days of metrics  
    Enum.each(0..29, fn days\_ago \-\>  
      date \= Date.utc\_today() |\> Date.add(-days\_ago)  
      calculate\_territory\_daily\_metrics(service\_area, date)  
    end)  
  end  
end

defmodule DSPyRetrainingJob do  
  @moduledoc """  
  Background job for retraining DSPy models with new performance data  
  """  
    
  use Oban.Worker, queue: :ml\_training, max\_attempts: 1  
    
  @impl Oban.Worker  
  def perform(%Oban.Job{args: %{"action" \=\> "retrain\_dspy\_model", "service\_area" \=\> service\_area}}) do  
    Logger.info("Starting DSPy model retraining for \#{service\_area}")  
      
    \# Get recent performance data  
    {:ok, training\_data} \= AuditLogging.get\_recent\_job\_performance(days: 30, service\_area: service\_area)  
      
    if length(training\_data) \>= 10 do  
      \# Enough data to retrain  
      case DSPySchedulingService.retrain\_model(service\_area, training\_data) do  
        {:ok, model\_info} \-\>  
          Logger.info("DSPy model retrained successfully for \#{service\_area}: \#{inspect(model\_info)}")  
          :ok  
            
        {:error, reason} \-\>  
          Logger.error("DSPy model retraining failed for \#{service\_area}: \#{inspect(reason)}")  
          {:error, reason}  
      end  
    else  
      Logger.info("Insufficient training data for \#{service\_area}: \#{length(training\_data)} jobs")  
      :ok  
    end  
  end  
end  
