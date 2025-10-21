 \========================================================================  
\# TIME SLOT INVENTORY SYSTEM \- REFACTORED WITH TERRITORY ISOLATION  
\========================================================================

\# Enhanced version of existing TimeSlotInventory with:  
\# \- Territory isolation (Texas vs California)  
\# \- HCP webhook integration   
\# \- Crew ID mapping to HCP employees  
\# \- Route position tracking for OR-Tools  
\# \- Double-booking prevention  
\# \- GraphQL integration  
\# \- Phoenix PubSub audit events

defmodule TimeSlotInventory.InventoryService do  
  @moduledoc """  
  Core time slot inventory management service with territory isolation  
    
  Business Rules:  
  \- Texas crews NEVER work California jobs (and vice versa)  
  \- Crew IDs map to HCP employee IDs for webhook sync  
  \- Route positions tracked for OR-Tools optimization  
  \- Complete audit trail via Phoenix PubSub  
  """  
    
  use GenServer  
  import Ecto.Query  
  require Logger  
    
  alias TimeSlotInventory.{Repo, TimeSlot, Employee, TimeOffEvent, CrewMember}  
  alias AuditLogging  
  alias CrewManagement  
    
  \# Enhanced state structure with territory caches  
  defstruct \[  
    \# Territory-specific in-memory caches for fast lookups  
    employee\_cache\_tx: %{},       \# Texas employees  
    employee\_cache\_ca: %{},       \# California employees  
    slot\_cache: %{},              \# {employee\_id, date} \=\> \[slots\]  
    reservation\_timers: %{},      \# reservation\_id \=\> timer\_ref  
    crew\_hcp\_mapping: %{},        \# crew\_id \=\> \[hcp\_employee\_id1, hcp\_employee\_id2\]  
    double\_booking\_warnings: %{}, \# Track potential conflicts  
    webhook\_sync\_status: %{},     \# Track webhook processing status  
    last\_cache\_refresh: nil,  
    territory\_stats: %{           \# Track stats per territory  
      texas: %{slots\_generated: 0, reservations: 0, conflicts: 0},  
      california: %{slots\_generated: 0, reservations: 0, conflicts: 0}  
    }  
  \]  
    
  \# Public API  
  def start\_link(opts \\\\ \[\]) do  
    GenServer.start\_link(\_\_MODULE\_\_, %\_\_MODULE\_\_{},   
      opts \++ \[name: \_\_MODULE\_\_\])  
  end  
    
  @doc """  
  Generate daily inventory for employee with territory validation  
  """  
  def generate\_daily\_inventory(employee\_id, date, service\_area \\\\ nil) do  
    GenServer.call(\_\_MODULE\_\_, {:generate\_daily\_inventory, employee\_id, date, service\_area})  
  end  
    
  @doc """  
  Check availability with territory filtering  
  """  
  def check\_availability(employee\_id, start\_datetime, duration\_minutes, opts \\\\ \[\]) do  
    GenServer.call(\_\_MODULE\_\_, {:check\_availability, employee\_id, start\_datetime, duration\_minutes, opts})  
  end  
    
  @doc """  
  Reserve time slot with enhanced metadata for route optimization  
  """  
  def reserve\_time\_slot(employee\_id, start\_datetime, duration\_minutes, opts \\\\ \[\]) do  
    GenServer.call(\_\_MODULE\_\_, {:reserve\_slot, employee\_id, start\_datetime, duration\_minutes, opts})  
  end  
    
  @doc """  
  Confirm reservation with HCP job mapping  
  """  
  def confirm\_reservation(reservation\_id, booking\_details) do  
    GenServer.call(\_\_MODULE\_\_, {:confirm\_reservation, reservation\_id, booking\_details})  
  end  
    
  @doc """  
  Cancel reservation with audit trail  
  """  
  def cancel\_reservation(reservation\_id, reason \\\\ "cancelled") do  
    GenServer.call(\_\_MODULE\_\_, {:cancel\_reservation, reservation\_id, reason})  
  end  
    
  @doc """  
  Get employee schedule with GraphQL-friendly format  
  """  
  def get\_employee\_schedule(employee\_id, date) do  
    GenServer.call(\_\_MODULE\_\_, {:get\_schedule, employee\_id, date})  
  end  
    
  @doc """  
  Sync HCP appointment from webhook  
  """  
  def sync\_hcp\_appointment(appointment\_data) do  
    GenServer.call(\_\_MODULE\_\_, {:sync\_hcp\_appointment, appointment\_data})  
  end  
    
  @doc """  
  Block time slot for maintenance/time-off  
  """  
  def block\_time\_slot(employee\_id, start\_datetime, end\_datetime, reason, service\_area \\\\ nil) do  
    GenServer.call(\_\_MODULE\_\_, {:block\_slot, employee\_id, start\_datetime, end\_datetime, reason, service\_area})  
  end  
    
  @doc """  
  Get territory-specific availability statistics  
  """  
  def get\_territory\_stats(service\_area) do  
    GenServer.call(\_\_MODULE\_\_, {:get\_territory\_stats, service\_area})  
  end  
    
  @doc """  
  Check for potential double-booking conflicts  
  """  
  def check\_double\_booking\_warnings(employee\_id, date) do  
    GenServer.call(\_\_MODULE\_\_, {:check\_double\_booking\_warnings, employee\_id, date})  
  end  
    
  \# GenServer Callbacks  
  def init(state) do  
    \# Schedule periodic cache refresh  
    :timer.send\_interval(60\_000, :refresh\_cache)  \# Every minute  
      
    \# Schedule expired reservation cleanup  
    :timer.send\_interval(30\_000, :cleanup\_expired\_reservations)  \# Every 30 seconds  
      
    \# Subscribe to HCP webhook events  
    Phoenix.PubSub.subscribe(MyApp.PubSub, "hcp\_webhooks")  
    Phoenix.PubSub.subscribe(MyApp.PubSub, "crew\_updates")  
      
    \# Load initial data with territory separation  
    {:ok, state, {:continue, :load\_initial\_data}}  
  end  
    
  def handle\_continue(:load\_initial\_data, state) do  
    \# Load employees separated by territory  
    texas\_employees \= load\_territory\_employees("texas")  
    california\_employees \= load\_territory\_employees("california")  
      
    employee\_cache\_tx \= Map.new(texas\_employees, fn emp \-\> {emp.id, emp} end)  
    employee\_cache\_ca \= Map.new(california\_employees, fn emp \-\> {emp.id, emp} end)  
      
    \# Load crew to HCP employee mapping  
    crew\_mapping \= load\_crew\_hcp\_mapping()  
      
    {:noreply, %{state |   
      employee\_cache\_tx: employee\_cache\_tx,  
      employee\_cache\_ca: employee\_cache\_ca,  
      crew\_hcp\_mapping: crew\_mapping,  
      last\_cache\_refresh: DateTime.utc\_now()  
    }}  
  end  
    
  \# Generate daily time slot inventory with territory validation  
  def handle\_call({:generate\_daily\_inventory, employee\_id, date, service\_area}, \_from, state) do  
    \# Validate employee exists in correct territory  
    employee \= find\_employee\_in\_caches(state, employee\_id)  
      
    case employee do  
      nil \-\>  
        {:reply, {:error, :employee\_not\_found}, state}  
        
      emp when service\_area \!= nil and emp.service\_area \!= service\_area \-\>  
        Logger.warn("Territory mismatch: Employee \#{employee\_id} in \#{emp.service\_area}, requested \#{service\_area}")  
        {:reply, {:error, :territory\_mismatch}, state}  
        
      emp \-\>  
        \# Check if inventory already exists for this date  
        existing\_slots \= get\_existing\_slots(employee\_id, date)  
          
        if Enum.empty?(existing\_slots) do  
          slots \= generate\_slots\_for\_date(emp, date)  
            
          \# Update territory stats  
          updated\_stats \= increment\_territory\_stat(state.territory\_stats, emp.service\_area, :slots\_generated, length(slots))  
            
          \# Publish event  
          publish\_inventory\_event(:slots\_generated, %{  
            employee\_id: employee\_id,  
            date: date,  
            service\_area: emp.service\_area,  
            slot\_count: length(slots)  
          })  
            
          {:reply, {:ok, slots}, %{state |   
            territory\_stats: updated\_stats,  
            slot\_cache: update\_slot\_cache(state.slot\_cache, employee\_id, date, slots)  
          }}  
        else  
          {:reply, {:ok, existing\_slots}, state}  
        end  
    end  
  end  
    
  \# Check availability with enhanced conflict detection  
  def handle\_call({:check\_availability, employee\_id, start\_datetime, duration\_minutes, opts}, \_from, state) do  
    employee \= find\_employee\_in\_caches(state, employee\_id)  
      
    case employee do  
      nil \-\>  
        {:reply, {:error, :employee\_not\_found}, state}  
        
      emp \-\>  
        date \= DateTime.to\_date(start\_datetime)  
        start\_time \= DateTime.to\_time(start\_datetime)  
        end\_time \= Time.add(start\_time, duration\_minutes \* 60, :second)  
          
        \# Get slots from cache or database  
        slots \= get\_slots\_for\_date(state, employee\_id, date)  
          
        \# Check availability with double-booking detection  
        availability\_result \= check\_time\_availability\_enhanced(slots, start\_time, end\_time, duration\_minutes, opts)  
          
        \# Log potential conflicts for dashboard warnings  
        case availability\_result do  
          {:unavailable, {:conflicts, conflicts}} \-\>  
            log\_double\_booking\_warning(state, employee\_id, start\_datetime, conflicts)  
          \_ \-\> :ok  
        end  
          
        {:reply, availability\_result, state}  
    end  
  end  
    
  \# Reserve time slot with enhanced metadata  
  def handle\_call({:reserve\_slot, employee\_id, start\_datetime, duration\_minutes, opts}, \_from, state) do  
    employee \= find\_employee\_in\_caches(state, employee\_id)  
      
    case employee do  
      nil \-\>  
        {:reply, {:error, :employee\_not\_found}, state}  
        
      emp \-\>  
        case check\_and\_reserve\_slot\_enhanced(employee\_id, start\_datetime, duration\_minutes, opts, emp.service\_area) do  
          {:ok, reservation} \-\>  
            \# Set expiry timer  
            expiry\_ms \= Keyword.get(opts, :expires\_in\_seconds, 300\) \* 1000  \# Default 5 minutes  
            timer\_ref \= Process.send\_after(self(), {:expire\_reservation, reservation.id}, expiry\_ms)  
              
            updated\_timers \= Map.put(state.reservation\_timers, reservation.id, timer\_ref)  
              
            \# Update territory stats  
            updated\_stats \= increment\_territory\_stat(state.territory\_stats, emp.service\_area, :reservations, 1\)  
              
            \# Publish reservation event  
            publish\_inventory\_event(:slot\_reserved, %{  
              reservation\_id: reservation.id,  
              employee\_id: employee\_id,  
              service\_area: emp.service\_area,  
              start\_time: start\_datetime,  
              duration: duration\_minutes,  
              route\_position: Keyword.get(opts, :route\_position),  
              created\_by: Keyword.get(opts, :created\_by, "system")  
            })  
              
            {:reply, {:ok, reservation}, %{state |   
              reservation\_timers: updated\_timers,  
              territory\_stats: updated\_stats  
            }}  
            
          error \-\>  
            {:reply, error, state}  
        end  
    end  
  end  
    
  \# Confirm reservation with HCP job mapping  
  def handle\_call({:confirm\_reservation, reservation\_id, booking\_details}, \_from, state) do  
    case confirm\_reservation\_in\_db\_enhanced(reservation\_id, booking\_details) do  
      {:ok, booked\_slot} \-\>  
        \# Cancel expiry timer  
        case Map.get(state.reservation\_timers, reservation\_id) do  
          nil \-\> :ok  
          timer\_ref \-\> Process.cancel\_timer(timer\_ref)  
        end  
          
        updated\_timers \= Map.delete(state.reservation\_timers, reservation\_id)  
          
        \# Publish booking confirmed event  
        publish\_inventory\_event(:slot\_booked, %{  
          time\_slot: booked\_slot,  
          booking\_details: booking\_details,  
          hcp\_job\_id: booking\_details\[:job\_id\],  
          hcp\_customer\_id: booking\_details\[:customer\_id\]  
        })  
          
        \# Update cache  
        updated\_cache \= invalidate\_slot\_cache\_for\_employee(state.slot\_cache, booked\_slot.employee\_id, booked\_slot.date)  
          
        {:reply, {:ok, booked\_slot}, %{state |   
          reservation\_timers: updated\_timers,  
          slot\_cache: updated\_cache  
        }}  
        
      error \-\>  
        {:reply, error, state}  
    end  
  end  
    
  \# Sync HCP appointment from webhook  
  def handle\_call({:sync\_hcp\_appointment, appointment\_data}, \_from, state) do  
    Logger.info("Syncing HCP appointment: \#{appointment\_data\["id"\]}")  
      
    \# Extract employee IDs from dispatched\_employees\_ids  
    hcp\_employee\_ids \= appointment\_data\["dispatched\_employees\_ids"\] || \[\]  
      
    \# Find local crew from HCP employee mapping  
    crew\_id \= find\_crew\_by\_hcp\_employees(state.crew\_hcp\_mapping, hcp\_employee\_ids)  
      
    case crew\_id do  
      nil \-\>  
        Logger.warn("No crew found for HCP employees: \#{inspect(hcp\_employee\_ids)}")  
        {:reply, {:error, :crew\_not\_found}, state}  
        
      crew\_id \-\>  
        \# Update or create time slots based on HCP appointment  
        sync\_result \= sync\_appointment\_to\_slots(appointment\_data, crew\_id)  
          
        \# Update webhook sync status  
        updated\_status \= Map.put(state.webhook\_sync\_status, appointment\_data\["id"\], %{  
          synced\_at: DateTime.utc\_now(),  
          crew\_id: crew\_id,  
          result: sync\_result  
        })  
          
        \# Publish sync event  
        publish\_inventory\_event(:hcp\_appointment\_synced, %{  
          hcp\_appointment\_id: appointment\_data\["id"\],  
          crew\_id: crew\_id,  
          sync\_result: sync\_result  
        })  
          
        {:reply, sync\_result, %{state | webhook\_sync\_status: updated\_status}}  
    end  
  end  
    
  \# Get territory-specific statistics  
  def handle\_call({:get\_territory\_stats, service\_area}, \_from, state) do  
    stats \= Map.get(state.territory\_stats, String.to\_atom(service\_area), %{})  
    {:reply, {:ok, stats}, state}  
  end  
    
  \# Check for double-booking warnings  
  def handle\_call({:check\_double\_booking\_warnings, employee\_id, date}, \_from, state) do  
    warnings \= get\_double\_booking\_warnings\_for\_employee(state, employee\_id, date)  
    {:reply, {:ok, warnings}, state}  
  end  
    
  \# Handle reservation expiry  
  def handle\_info({:expire\_reservation, reservation\_id}, state) do  
    cancel\_reservation\_in\_db(reservation\_id, "expired")  
      
    \# Publish expiry event  
    publish\_inventory\_event(:reservation\_expired, %{  
      reservation\_id: reservation\_id,  
      expired\_at: DateTime.utc\_now()  
    })  
      
    \# Remove from timers  
    updated\_timers \= Map.delete(state.reservation\_timers, reservation\_id)  
      
    {:noreply, %{state | reservation\_timers: updated\_timers}}  
  end  
    
  \# Handle HCP webhook events  
  def handle\_info({:hcp\_webhook, "appointment.updated", payload}, state) do  
    \# Queue sync job to avoid blocking GenServer  
    %{action: "sync\_appointment", payload: payload}  
    |\> HCPSyncJob.new()  
    |\> Oban.insert()  
      
    {:noreply, state}  
  end  
    
  def handle\_info({:hcp\_webhook, "job.completed", payload}, state) do  
    \# Extract performance data for ML learning  
    job\_data \= payload\["job"\]  
    work\_timestamps \= job\_data\["work\_timestamps"\]  
      
    \# Store completion data for DSPy training  
    if work\_timestamps do  
      AuditLogging.log\_job\_completion(job\_data)  
    end  
      
    {:noreply, state}  
  end  
    
  \# Periodic cache refresh  
  def handle\_info(:refresh\_cache, state) do  
    \# Refresh employee caches per territory  
    texas\_employees \= load\_territory\_employees("texas")  
    california\_employees \= load\_territory\_employees("california")   
      
    employee\_cache\_tx \= Map.new(texas\_employees, fn emp \-\> {emp.id, emp} end)  
    employee\_cache\_ca \= Map.new(california\_employees, fn emp \-\> {emp.id, emp} end)  
      
    \# Refresh crew mapping  
    crew\_mapping \= load\_crew\_hcp\_mapping()  
      
    {:noreply, %{state |   
      employee\_cache\_tx: employee\_cache\_tx,  
      employee\_cache\_ca: employee\_cache\_ca,  
      crew\_hcp\_mapping: crew\_mapping,  
      last\_cache\_refresh: DateTime.utc\_now()  
    }}  
  end  
    
  \# Cleanup expired reservations  
  def handle\_info(:cleanup\_expired\_reservations, state) do  
    cleanup\_expired\_reservations\_in\_db()  
    {:noreply, state}  
  end  
    
  \# Private helper functions enhanced for territories  
    
  defp find\_employee\_in\_caches(state, employee\_id) do  
    case Map.get(state.employee\_cache\_tx, employee\_id) do  
      nil \-\> Map.get(state.employee\_cache\_ca, employee\_id)  
      employee \-\> employee  
    end  
  end  
    
  defp load\_territory\_employees(service\_area) do  
    from(e in Employee,  
      where: e.active \== true and e.service\_area \== ^service\_area  
    )  
    |\> Repo.all()  
  end  
    
  defp load\_crew\_hcp\_mapping do  
    \# Load crew to HCP employee ID mapping from CrewMember table  
    crew\_members \= from(cm in CrewMember,  
      join: c in assoc(cm, :crew),  
      where: c.active \== true,  
      select: {c.id, cm.hcp\_employee\_id}  
    )  
    |\> Repo.all()  
      
    \# Group by crew\_id  
    Enum.group\_by(crew\_members, fn {crew\_id, \_} \-\> crew\_id end, fn {\_, hcp\_id} \-\> hcp\_id end)  
  end  
    
  defp find\_crew\_by\_hcp\_employees(crew\_mapping, hcp\_employee\_ids) do  
    \# Find crew that has any of these HCP employees  
    Enum.find\_value(crew\_mapping, fn {crew\_id, crew\_hcp\_ids} \-\>  
      if Enum.any?(hcp\_employee\_ids, fn id \-\> id in crew\_hcp\_ids end) do  
        crew\_id  
      end  
    end)  
  end  
    
  defp check\_time\_availability\_enhanced(slots, start\_time, end\_time, duration\_minutes, opts) do  
    \# Find slots that overlap with requested time  
    overlapping\_slots \= Enum.filter(slots, fn slot \-\>  
      time\_ranges\_overlap?(start\_time, end\_time, slot.start\_time, slot.end\_time)  
    end)  
      
    \# Check if all overlapping slots are available  
    all\_available \= Enum.all?(overlapping\_slots, fn slot \-\>  
      slot.status \== "available"  
    end)  
      
    \# Check if we have enough consecutive available time  
    has\_enough\_time \= calculate\_available\_duration(overlapping\_slots) \>= duration\_minutes  
      
    \# Enhanced conflict detection  
    conflicts \= if not all\_available do  
      Enum.reject(overlapping\_slots, fn slot \-\> slot.status \== "available" end)  
    else  
      \[\]  
    end  
      
    cond do  
      Enum.empty?(overlapping\_slots) \-\>  
        {:unavailable, :outside\_business\_hours}  
        
      not all\_available \-\>  
        \# Enhanced conflict reporting with more details  
        conflict\_details \= Enum.map(conflicts, fn slot \-\>  
          %{  
            slot\_id: slot.id,  
            status: slot.status,  
            start\_time: slot.start\_time,  
            end\_time: slot.end\_time,  
            job\_id: slot.job\_id,  
            customer\_id: slot.customer\_id,  
            reservation\_id: slot.reservation\_id  
          }  
        end)  
        {:unavailable, {:conflicts, conflict\_details}}  
        
      not has\_enough\_time \-\>  
        {:unavailable, :insufficient\_time}  
        
      true \-\>  
        {:available, overlapping\_slots}  
    end  
  end  
    
  defp check\_and\_reserve\_slot\_enhanced(employee\_id, start\_datetime, duration\_minutes, opts, service\_area) do  
    Repo.transaction(fn \-\>  
      date \= DateTime.to\_date(start\_datetime)  
      start\_time \= DateTime.to\_time(start\_datetime)  
      end\_time \= Time.add(start\_time, duration\_minutes \* 60, :second)  
        
      \# Lock relevant slots for update with territory filtering  
      overlapping\_slots \=   
        from(s in TimeSlot,  
          join: e in Employee, on: s.employee\_id \== e.id,  
          where: s.employee\_id \== ^employee\_id and   
                 s.date \== ^date and  
                 e.service\_area \== ^service\_area and  
                 fragment("? \< ? AND ? \> ?", s.start\_time, ^end\_time, s.end\_time, ^start\_time),  
          lock: "FOR UPDATE"  
        )  
        |\> Repo.all()  
        
      \# Verify availability  
      case check\_time\_availability\_enhanced(overlapping\_slots, start\_time, end\_time, duration\_minutes, opts) do  
        {:available, available\_slots} \-\>  
          \# Mark slots as reserved with enhanced metadata  
          reservation\_id \= Ecto.UUID.generate()  
          expires\_at \= DateTime.add(DateTime.utc\_now(),   
            Keyword.get(opts, :expires\_in\_seconds, 300), :second)  
            
          reservation\_attrs \= %{  
            status: "reserved",  
            reservation\_id: reservation\_id,  
            reservation\_expires\_at: expires\_at,  
            customer\_address: Keyword.get(opts, :customer\_address),  
            service\_type: Keyword.get(opts, :service\_type),  
            estimated\_duration: duration\_minutes,  
            route\_position: Keyword.get(opts, :route\_position),  
            daily\_route\_id: Keyword.get(opts, :daily\_route\_id),  
            service\_area: service\_area,  
            dspy\_confidence: Keyword.get(opts, :dspy\_confidence),  
            created\_by: Keyword.get(opts, :created\_by, "system"),  
            metadata: Keyword.get(opts, :metadata, %{})  
          }  
            
          updated\_slots \= Enum.map(available\_slots, fn slot \-\>  
            slot  
            |\> TimeSlot.changeset(reservation\_attrs)  
            |\> Repo.update\!()  
          end)  
            
          \# Create audit log entry  
          log\_time\_slot\_action(List.first(updated\_slots), "reserved", reservation\_attrs.created\_by)  
            
          %{  
            id: reservation\_id,  
            employee\_id: employee\_id,  
            start\_datetime: start\_datetime,  
            duration\_minutes: duration\_minutes,  
            expires\_at: expires\_at,  
            service\_area: service\_area,  
            slots: updated\_slots,  
            route\_position: reservation\_attrs.route\_position  
          }  
          
        error \-\>  
          Repo.rollback(error)  
      end  
    end)  
  end  
    
  defp confirm\_reservation\_in\_db\_enhanced(reservation\_id, booking\_details) do  
    Repo.transaction(fn \-\>  
      \# Find reserved slots  
      reserved\_slots \= from(s in TimeSlot,  
        where: s.reservation\_id \== ^reservation\_id and s.status \== "reserved"  
      )  
      |\> Repo.all()  
        
      if Enum.empty?(reserved\_slots) do  
        Repo.rollback({:error, :reservation\_not\_found})  
      else  
        \# Update slots to booked status with HCP details  
        confirmation\_attrs \= %{  
          status: "booked",  
          job\_id: booking\_details\[:job\_id\],  
          customer\_id: booking\_details\[:customer\_id\],  
          appointment\_id: booking\_details\[:appointment\_id\],  
          quote\_id: booking\_details\[:quote\_id\],  
          reservation\_id: nil,  
          reservation\_expires\_at: nil,  
          last\_updated\_at: DateTime.utc\_now()  
        }  
          
        confirmed\_slots \= Enum.map(reserved\_slots, fn slot \-\>  
          slot  
          |\> TimeSlot.changeset(confirmation\_attrs)  
          |\> Repo.update\!()  
        end)  
          
        \# Log confirmation  
        Enum.each(confirmed\_slots, fn slot \-\>  
          log\_time\_slot\_action(slot, "confirmed", "booking\_orchestrator")  
        end)  
          
        List.first(confirmed\_slots)  
      end  
    end)  
  end  
    
  defp sync\_appointment\_to\_slots(appointment\_data, crew\_id) do  
    \# Convert HCP appointment to time slots  
    start\_time \= parse\_hcp\_datetime(appointment\_data\["start\_time"\])  
    end\_time \= parse\_hcp\_datetime(appointment\_data\["end\_time"\])  
      
    if start\_time && end\_time do  
      date \= DateTime.to\_date(start\_time)  
      duration\_minutes \= DateTime.diff(end\_time, start\_time, :second) |\> div(60)  
        
      \# Find or create corresponding time slots  
      case InventoryService.check\_availability(crew\_id, start\_time, duration\_minutes) do  
        {:available, \_slots} \-\>  
          \# Reserve and confirm in one step for HCP sync  
          case InventoryService.reserve\_time\_slot(crew\_id, start\_time, duration\_minutes,   
            expires\_in\_seconds: 1,  \# Immediate expiry  
            created\_by: "hcp\_sync"  
          ) do  
            {:ok, reservation} \-\>  
              InventoryService.confirm\_reservation(reservation.id, %{  
                job\_id: appointment\_data\["job\_id"\],  
                customer\_id: appointment\_data\["customer\_id"\] || "hcp\_import",  
                appointment\_id: appointment\_data\["id"\]  
              })  
                
            error \-\> error  
          end  
            
        {:unavailable, reason} \-\>  
          Logger.warn("HCP appointment sync conflict: \#{inspect(reason)}")  
          {:error, {:sync\_conflict, reason}}  
      end  
    else  
      {:error, :invalid\_appointment\_times}  
    end  
  end  
    
  defp parse\_hcp\_datetime(datetime\_string) when is\_binary(datetime\_string) do  
    case DateTime.from\_iso8601(datetime\_string) do  
      {:ok, datetime, \_} \-\> datetime  
      {:error, \_} \-\> nil  
    end  
  end  
  defp parse\_hcp\_datetime(\_), do: nil  
    
  defp increment\_territory\_stat(territory\_stats, service\_area, stat\_key, increment) do  
    service\_area\_atom \= String.to\_atom(service\_area)  
    current\_stats \= Map.get(territory\_stats, service\_area\_atom, %{})  
    current\_value \= Map.get(current\_stats, stat\_key, 0\)  
      
    updated\_stats \= Map.put(current\_stats, stat\_key, current\_value \+ increment)  
    Map.put(territory\_stats, service\_area\_atom, updated\_stats)  
  end  
    
  defp log\_double\_booking\_warning(state, employee\_id, start\_datetime, conflicts) do  
    warning\_key \= "\#{employee\_id}\_\#{DateTime.to\_date(start\_datetime)}"  
      
    warning\_data \= %{  
      employee\_id: employee\_id,  
      attempted\_time: start\_datetime,  
      conflicts: conflicts,  
      timestamp: DateTime.utc\_now()  
    }  
      
    \# Store warning for dashboard display  
    updated\_warnings \= Map.put(state.double\_booking\_warnings, warning\_key, warning\_data)  
      
    \# Publish warning event  
    publish\_inventory\_event(:double\_booking\_warning, warning\_data)  
      
    updated\_warnings  
  end  
    
  defp get\_double\_booking\_warnings\_for\_employee(state, employee\_id, date) do  
    warning\_key \= "\#{employee\_id}\_\#{date}"  
    case Map.get(state.double\_booking\_warnings, warning\_key) do  
      nil \-\> \[\]  
      warning \-\> \[warning\]  
    end  
  end  
    
  defp publish\_inventory\_event(event\_type, event\_data) do  
    \# Publish to Phoenix PubSub for real-time updates  
    Phoenix.PubSub.broadcast(  
      MyApp.PubSub,  
      "inventory\_events",  
      {event\_type, event\_data}  
    )  
      
    \# Log to audit system  
    AuditLogging.log\_event(  
      to\_string(event\_type),  
      "time\_slot",  
      event\_data\[:employee\_id\] || event\_data\[:reservation\_id\] || "unknown",  
      event\_data,  
      event\_data\[:created\_by\] || "inventory\_service"  
    )  
  end  
    
  defp update\_slot\_cache(slot\_cache, employee\_id, date, slots) do  
    cache\_key \= {employee\_id, date}  
    Map.put(slot\_cache, cache\_key, slots)  
  end  
    
  defp invalidate\_slot\_cache\_for\_employee(slot\_cache, employee\_id, date) do  
    cache\_key \= {employee\_id, date}  
    Map.delete(slot\_cache, cache\_key)  
  end  
    
  defp get\_slots\_for\_date(state, employee\_id, date) do  
    cache\_key \= {employee\_id, date}  
      
    case Map.get(state.slot\_cache, cache\_key) do  
      nil \-\>  
        get\_existing\_slots(employee\_id, date)  
        
      cached\_slots \-\>  
        cached\_slots  
    end  
  end  
    
  \# Database utility functions (enhanced from original)  
  defp get\_existing\_slots(employee\_id, date) do  
    from(s in TimeSlot,  
      where: s.employee\_id \== ^employee\_id and s.date \== ^date,  
      order\_by: \[asc: s.start\_time\]  
    )  
    |\> Repo.all()  
  end  
    
  defp generate\_slots\_for\_date(employee, date) do  
    \# Get business hours for employee's service area  
    business\_hours \= get\_business\_hours(employee.service\_area, Date.day\_of\_week(date))  
      
    \# Get time-off events for this employee and date  
    time\_off\_events \= get\_time\_off\_events(employee.id, date)  
      
    \# Generate base time slots from business hours  
    base\_slots \= generate\_base\_slots(employee.id, date, business\_hours, employee.service\_area)  
      
    \# Subtract time-off periods  
    available\_slots \= subtract\_time\_off\_periods(base\_slots, time\_off\_events)  
      
    \# Insert slots into database  
    insert\_slots\_batch(available\_slots)  
      
    available\_slots  
  end  
    
  defp generate\_base\_slots(employee\_id, date, business\_hours, service\_area) do  
    Enum.flat\_map(business\_hours, fn hours \-\>  
      generate\_slots\_for\_time\_range(  
        employee\_id,   
        date,   
        hours.start\_time,   
        hours.end\_time,   
        30,  \# 30-minute slots  
        service\_area  
      )  
    end)  
  end  
    
  defp generate\_slots\_for\_time\_range(employee\_id, date, start\_time, end\_time, slot\_duration\_minutes, service\_area) do  
    slot\_duration\_seconds \= slot\_duration\_minutes \* 60  
      
    Stream.unfold(start\_time, fn current\_time \-\>  
      slot\_end\_time \= Time.add(current\_time, slot\_duration\_seconds, :second)  
        
      if Time.compare(slot\_end\_time, end\_time) \== :gt do  
        nil  \# Stop when we exceed end time  
      else  
        slot \= %{  
          id: Ecto.UUID.generate(),  
          employee\_id: employee\_id,  
          date: date,  
          start\_time: current\_time,  
          end\_time: slot\_end\_time,  
          duration\_minutes: slot\_duration\_minutes,  
          status: "available",  
          slot\_type: "work\_hours",  
          service\_area: service\_area,  
          route\_position: nil,  \# Will be set by route optimization  
          created\_by: "system",  
          metadata: %{},  
          inserted\_at: DateTime.utc\_now(),  
          updated\_at: DateTime.utc\_now()  
        }  
          
        next\_start \= Time.add(current\_time, slot\_duration\_seconds, :second)  
        {slot, next\_start}  
      end  
    end)  
    |\> Enum.to\_list()  
  end  
    
  defp get\_business\_hours(service\_area, day\_of\_week) do  
    \# Territory-specific business hours  
    case service\_area do  
      "texas" \-\>  
        \# The Woodlands standard hours  
        \[%{start\_time: \~T\[08:00:00\], end\_time: \~T\[17:00:00\]}\]  
          
      "california" \-\>  
        \# Orange County hours (longer to handle more jobs)  
        \[%{start\_time: \~T\[07:00:00\], end\_time: \~T\[18:00:00\]}\]  
          
      \_ \-\>  
        \# Default hours  
        \[%{start\_time: \~T\[08:00:00\], end\_time: \~T\[17:00:00\]}\]  
    end  
  end  
    
  defp get\_time\_off\_events(employee\_id, date) do  
    start\_datetime \= DateTime.new\!(date, \~T\[00:00:00\])  
    end\_datetime \= DateTime.new\!(date, \~T\[23:59:59\])  
      
    from(e in TimeOffEvent,  
      where: e.employee\_id \== ^employee\_id and  
             e.start\_datetime \<= ^end\_datetime and  
             e.end\_datetime \>= ^start\_datetime  
    )  
    |\> Repo.all()  
  end  
    
  defp subtract\_time\_off\_periods(base\_slots, time\_off\_events) do  
    \# Remove slots that conflict with time-off events  
    Enum.reject(base\_slots, fn slot \-\>  
      slot\_start\_dt \= DateTime.new\!(slot.date, slot.start\_time)  
      slot\_end\_dt \= DateTime.new\!(slot.date, slot.end\_time)  
        
      Enum.any?(time\_off\_events, fn event \-\>  
        DateTime.compare(slot\_start\_dt, event.end\_datetime) \== :lt and  
        DateTime.compare(slot\_end\_dt, event.start\_datetime) \== :gt  
      end)  
    end)  
  end  
    
  defp insert\_slots\_batch(slots) when is\_list(slots) do  
    {count, \_} \= Repo.insert\_all(TimeSlot, slots,   
      on\_conflict: :nothing,  
      conflict\_target: \[:employee\_id, :date, :start\_time\]  
    )  
    count  
  end  
    
  defp time\_ranges\_overlap?(start1, end1, start2, end2) do  
    Time.compare(start1, end2) \== :lt and Time.compare(end1, start2) \== :gt  
  end  
    
  defp calculate\_available\_duration(slots) do  
    slots  
    |\> Enum.filter(fn slot \-\> slot.status \== "available" end)  
    |\> Enum.map(fn slot \-\> slot.duration\_minutes end)  
    |\> Enum.sum()  
  end  
    
  defp log\_time\_slot\_action(time\_slot, action, changed\_by) do  
    AuditLogging.log\_event(  
      action,  
      "time\_slot",  
      time\_slot.id,  
      %{  
        employee\_id: time\_slot.employee\_id,  
        date: time\_slot.date,  
        start\_time: time\_slot.start\_time,  
        status: time\_slot.status,  
        job\_id: time\_slot.job\_id,  
        service\_area: time\_slot.service\_area  
      },  
      changed\_by  
    )  
  end  
    
  defp cancel\_reservation\_in\_db(reservation\_id, reason) do  
    now \= DateTime.utc\_now()  
      
    {count, \_} \=   
      from(s in TimeSlot,  
        where: s.reservation\_id \== ^reservation\_id and s.status \== "reserved"  
      )  
      |\> Repo.update\_all(set: \[  
        status: "available",  
        reservation\_id: nil,  
        reservation\_expires\_at: nil,  
        customer\_address: nil,  
        service\_type: nil,  
        estimated\_duration: nil,  
        route\_position: nil,  
        last\_updated\_at: now,  
        metadata: %{cancellation\_reason: reason}  
      \])  
      
    if count \> 0 do  
      Logger.info("Cancelled reservation \#{reservation\_id}: \#{reason}")  
    end  
  end  
    
  defp cleanup\_expired\_reservations\_in\_db do  
    now \= DateTime.utc\_now()  
      
    {count, \_} \=   
      from(s in TimeSlot,  
        where: s.status \== "reserved" and s.reservation\_expires\_at \< ^now  
      )  
      |\> Repo.update\_all(set: \[  
        status: "available",  
        reservation\_id: nil,  
        reservation\_expires\_at: nil,  
        customer\_address: nil,  
        service\_type: nil,  
        estimated\_duration: nil,  
        route\_position: nil,  
        last\_updated\_at: now,  
        metadata: %{cancellation\_reason: "expired"}  
      \])  
      
    if count \> 0 do  
      Logger.info("Cleaned up \#{count} expired reservations")  
    end  
  end  
end

\# \==============================================================================  
\# HCP SYNC OBAN JOB FOR WEBHOOK PROCESSING  
\# \==============================================================================

defmodule HCPSyncJob do  
  @moduledoc """  
  Oban job for processing HCP webhook events asynchronously  
  """  
    
  use Oban.Worker, queue: :hcp\_sync, max\_attempts: 3  
    
  @impl Oban.Worker  
  def perform(%Oban.Job{args: %{"action" \=\> "sync\_appointment", "payload" \=\> payload}}) do  
    Logger.info("Processing HCP appointment sync for appointment \#{payload\["id"\]}")  
      
    case TimeSlotInventory.InventoryService.sync\_hcp\_appointment(payload) do  
      {:ok, result} \-\>  
        Logger.info("HCP appointment sync completed: \#{inspect(result)}")  
        :ok  
          
      {:error, reason} \-\>  
        Logger.error("HCP appointment sync failed: \#{inspect(reason)}")  
        {:error, reason}  
    end  
  end  
    
  def perform(%Oban.Job{args: %{"action" \=\> "sync\_job\_completion", "payload" \=\> payload}}) do  
    \# Process job completion for ML training data  
    job\_data \= payload\["job"\]  
    work\_timestamps \= job\_data\["work\_timestamps"\]  
      
    if work\_timestamps do  
      \# Extract performance metrics  
      started\_at \= parse\_timestamp(work\_timestamps\["started\_at"\])  
      completed\_at \= parse\_timestamp(work\_timestamps\["completed\_at"\])  
      on\_my\_way\_at \= parse\_timestamp(work\_timestamps\["on\_my\_way\_at"\])  
        
      if started\_at && completed\_at do  
        actual\_duration \= DateTime.diff(completed\_at, started\_at, :minute)  
        travel\_time \= if on\_my\_way\_at && started\_at do  
          DateTime.diff(started\_at, on\_my\_way\_at, :minute)  
        end  
          
        \# Store for DSPy training  
        AuditLogging.import\_historical\_job\_performance(%{  
          hcp\_job\_id: job\_data\["id"\],  
          actual\_duration: actual\_duration,  
          travel\_time: travel\_time,  
          service\_type: extract\_service\_type(job\_data),  
          crew\_ids: extract\_crew\_ids(job\_data),  
          customer\_address: extract\_customer\_address(job\_data),  
          completion\_timestamp: completed\_at  
        })  
          
        Logger.info("Stored job completion data for ML training: \#{job\_data\["id"\]}")  
      end  
    end  
      
    :ok  
  end  
    
  defp parse\_timestamp(timestamp\_string) when is\_binary(timestamp\_string) do  
    case DateTime.from\_iso8601(timestamp\_string) do  
      {:ok, datetime, \_} \-\> datetime  
      \_ \-\> nil  
    end  
  end  
  defp parse\_timestamp(\_), do: nil  
    
  defp extract\_service\_type(job\_data) do  
    \# Extract service type from job description or other fields  
    job\_data\["description"\] || "unknown"  
  end  
    
  defp extract\_crew\_ids(job\_data) do  
    \# Extract crew IDs from assigned employees  
    (job\_data\["assigned\_employees"\] || \[\])  
    |\> Enum.map(fn emp \-\> emp\["id"\] end)  
  end  
    
  defp extract\_customer\_address(job\_data) do  
    \# Extract customer address  
    if address \= job\_data\["address"\] do  
      "\#{address\["street"\]}, \#{address\["city"\]}, \#{address\["state"\]} \#{address\["zip"\]}"  
    else  
      "unknown"  
    end  
  end  
end

\# \==============================================================================  
\# ENHANCED DATABASE SCHEMAS FOR TERRITORY ISOLATION  
\# \==============================================================================

defmodule TimeSlotInventory.Employee do  
  use Ecto.Schema  
  import Ecto.Changeset  
    
  @primary\_key {:id, :string, autogenerate: false}  
  @foreign\_key\_type :string  
    
  schema "employees" do  
    field :first\_name, :string  
    field :last\_name, :string  
    field :email, :string  
    field :mobile\_number, :string  
    field :active, :boolean, default: true  
    field :service\_area, :string  \# CRITICAL: "texas" or "california"  
    field :skills, {:array, :string}, default: \[\]  
    field :hcp\_data, :map  
    field :last\_synced\_at, :utc\_datetime  
      
    has\_many :time\_slots, TimeSlotInventory.TimeSlot  
    has\_many :time\_off\_events, TimeSlotInventory.TimeOffEvent  
      
    timestamps(type: :utc\_datetime)  
  end  
    
  def changeset(employee, attrs) do  
    employee  
    |\> cast(attrs, \[:id, :first\_name, :last\_name, :email, :mobile\_number,   
                   :active, :service\_area, :skills, :hcp\_data, :last\_synced\_at\])  
    |\> validate\_required(\[:id, :first\_name, :last\_name, :service\_area\])  
    |\> validate\_inclusion(:service\_area, \["texas", "california"\])  
    |\> unique\_constraint(:email)  
  end  
end

defmodule TimeSlotInventory.TimeSlot do  
  use Ecto.Schema  
  import Ecto.Changeset  
    
  @primary\_key {:id, :binary\_id, autogenerate: true}  
    
  schema "time\_slots" do  
    field :date, :date  
    field :start\_time, :time  
    field :end\_time, :time  
    field :duration\_minutes, :integer  
    field :status, :string  \# "available", "reserved", "booked", "blocked"  
    field :slot\_type, :string  \# "work\_hours", "break", "travel\_buffer"  
      
    \# Booking fields  
    field :job\_id, :string  \# HCP job ID  
    field :customer\_id, :string  \# HCP customer ID  
    field :appointment\_id, :string  \# HCP appointment ID  
    field :reservation\_id, :binary\_id  
    field :reservation\_expires\_at, :utc\_datetime  
    field :customer\_address, :string  
    field :service\_type, :string  
    field :estimated\_duration, :integer  
      
    \# Route optimization fields  
    field :route\_position, :integer  \# Position in daily route (1, 2, 3, 4\)  
    field :daily\_route\_id, :string   \# Daily route identifier  
    field :travel\_time\_from\_previous, :integer  \# Minutes  
      
    \# Territory and ML fields  
    field :service\_area, :string     \# CRITICAL: inherited from employee  
    field :dspy\_confidence, :decimal \# DSPy confidence score  
    field :quote\_id, :string         \# Link to quote/pricing  
      
    \# Metadata  
    field :created\_by, :string  
    field :metadata, :map, default: %{}  
    field :last\_updated\_at, :utc\_datetime  
      
    belongs\_to :employee, TimeSlotInventory.Employee, type: :string  
      
    timestamps(type: :utc\_datetime)  
  end  
    
  def changeset(time\_slot, attrs) do  
    time\_slot  
    |\> cast(attrs, \[:employee\_id, :date, :start\_time, :end\_time, :duration\_minutes,  
                   :status, :slot\_type, :job\_id, :customer\_id, :appointment\_id,  
                   :reservation\_id, :reservation\_expires\_at, :customer\_address,   
                   :service\_type, :estimated\_duration, :route\_position,   
                   :daily\_route\_id, :travel\_time\_from\_previous, :service\_area,  
                   :dspy\_confidence, :quote\_id, :created\_by, :metadata, :last\_updated\_at\])  
    |\> validate\_required(\[:employee\_id, :date, :start\_time, :end\_time,   
                         :duration\_minutes, :status, :slot\_type\])  
    |\> validate\_inclusion(:status, \["available", "reserved", "booked", "blocked"\])  
    |\> validate\_inclusion(:slot\_type, \["work\_hours", "break", "travel\_buffer"\])  
    |\> validate\_inclusion(:service\_area, \["texas", "california"\])  
    |\> unique\_constraint(\[:employee\_id, :date, :start\_time\])  
    |\> put\_change(:last\_updated\_at, DateTime.utc\_now())  
  end  
end

\# \==============================================================================  
\# GRAPHQL SCHEMA INTEGRATION  
\# \==============================================================================

defmodule TimeSlotInventory.GraphQL.Types do  
  use Absinthe.Schema.Notation  
    
  @desc "Time slot availability status"  
  enum :slot\_status do  
    value :available  
    value :reserved    
    value :booked  
    value :blocked  
  end  
    
  @desc "Service area for territory isolation"  
  enum :service\_area do  
    value :texas  
    value :california  
  end  
    
  @desc "Individual time slot"  
  object :time\_slot do  
    field :id, non\_null(:id)  
    field :employee\_id, non\_null(:string)  
    field :date, non\_null(:date)  
    field :start\_time, non\_null(:time)  
    field :end\_time, non\_null(:time)  
    field :duration\_minutes, non\_null(:integer)  
    field :status, non\_null(:slot\_status)  
    field :service\_area, non\_null(:service\_area)  
    field :route\_position, :integer  
    field :customer\_address, :string  
    field :job\_id, :string  
    field :dspy\_confidence, :decimal  
  end  
    
  @desc "Employee schedule for a specific date"  
  object :employee\_schedule do  
    field :employee\_id, non\_null(:string)  
    field :date, non\_null(:date)  
    field :service\_area, non\_null(:service\_area)  
    field :time\_slots, non\_null(list\_of(:time\_slot))  
    field :total\_available\_minutes, non\_null(:integer)  
    field :total\_booked\_minutes, non\_null(:integer)  
    field :double\_booking\_warnings, list\_of(:string)  
  end  
    
  @desc "Territory statistics"  
  object :territory\_stats do  
    field :service\_area, non\_null(:service\_area)  
    field :slots\_generated, non\_null(:integer)  
    field :reservations, non\_null(:integer)   
    field :conflicts, non\_null(:integer)  
    field :utilization\_rate, :decimal  
  end  
end

defmodule TimeSlotInventory.GraphQL.Queries do  
  use Absinthe.Schema.Notation  
  import Absinthe.Resolution.Helpers  
    
  object :inventory\_queries do  
    @desc "Get employee schedule for a specific date"  
    field :employee\_schedule, :employee\_schedule do  
      arg :employee\_id, non\_null(:string)  
      arg :date, non\_null(:date)  
      resolve fn args, \_info \-\>  
        case TimeSlotInventory.InventoryService.get\_employee\_schedule(args.employee\_id, args.date) do  
          {:ok, schedule} \-\> {:ok, schedule}  
          error \-\> error  
        end  
      end  
    end  
      
    @desc "Get territory-specific availability statistics"  
    field :territory\_stats, :territory\_stats do  
      arg :service\_area, non\_null(:service\_area)  
      resolve fn args, \_info \-\>  
        service\_area\_string \= to\_string(args.service\_area)  
        TimeSlotInventory.InventoryService.get\_territory\_stats(service\_area\_string)  
      end  
    end  
      
    @desc "Check availability for multiple employees"  
    field :multi\_employee\_availability, list\_of(:time\_slot) do  
      arg :employee\_ids, non\_null(list\_of(:string))  
      arg :start\_datetime, non\_null(:datetime)  
      arg :duration\_minutes, non\_null(:integer)  
      arg :service\_area, :service\_area  
        
      resolve fn args, \_info \-\>  
        \# Implementation would check availability across multiple employees  
        {:ok, \[\]}  
      end  
    end  
      
    @desc "Get double-booking warnings for employee"  
    field :double\_booking\_warnings, list\_of(:string) do  
      arg :employee\_id, non\_null(:string)  
      arg :date, non\_null(:date)  
        
      resolve fn args, \_info \-\>  
        TimeSlotInventory.InventoryService.check\_double\_booking\_warnings(  
          args.employee\_id,   
          args.date  
        )  
      end  
    end  
  end  
end

defmodule TimeSlotInventory.GraphQL.Mutations do  
  use Absinthe.Schema.Notation  
    
  object :inventory\_mutations do  
    @desc "Generate daily inventory for employee"  
    field :generate\_daily\_inventory, list\_of(:time\_slot) do  
      arg :employee\_id, non\_null(:string)  
      arg :date, non\_null(:date)  
      arg :service\_area, :service\_area  
        
      resolve fn args, \_info \-\>  
        service\_area \= if args.service\_area, do: to\_string(args.service\_area), else: nil  
          
        case TimeSlotInventory.InventoryService.generate\_daily\_inventory(  
          args.employee\_id,   
          args.date,   
          service\_area  
        ) do  
          {:ok, slots} \-\> {:ok, slots}  
          error \-\> error  
        end  
      end  
    end  
      
    @desc "Block time slot for maintenance/time-off"  
    field :block\_time\_slot, :time\_slot do  
      arg :employee\_id, non\_null(:string)  
      arg :start\_datetime, non\_null(:datetime)  
      arg :end\_datetime, non\_null(:datetime)   
      arg :reason, non\_null(:string)  
      arg :service\_area, :service\_area  
        
      resolve fn args, \_info \-\>  
        service\_area \= if args.service\_area, do: to\_string(args.service\_area), else: nil  
          
        TimeSlotInventory.InventoryService.block\_time\_slot(  
          args.employee\_id,  
          args.start\_datetime,  
          args.end\_datetime,   
          args.reason,  
          service\_area  
        )  
      end  
    end  
  end  
end  
