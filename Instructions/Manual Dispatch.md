\========================================================================  
\# MANUAL DISPATCH MODULE \- HITL JOB CREATION WITH INTELLIGENT SUGGESTIONS  
\========================================================================

defmodule ManualDispatch do  
  @moduledoc """  
  Human-In-The-Loop manual job creation with intelligent AI suggestions.  
    
  Features:  
  \- Customer lookup with historical context from Qdrant  
  \- Intelligent crew suggestions based on location, skills, and history  
  \- Territory-specific ETA calculations (CA heavy traffic vs TX light traffic)  
  \- Real-time availability checking with conflict warnings  
  \- GraphQL mutations for frontend integration  
  \- Complete audit trail for manual bookings  
  """  
    
  use GenServer  
  import Ecto.Query  
  require Logger  
    
  alias ManualDispatch.{CustomerLookup, CrewSuggestion, ETACalculation}  
  alias TimeSlotInventory.InventoryService  
  alias CrewManagement  
  alias QdrantEmbeddingService  
  alias BookingOrchestrator  
  alias AuditLogging  
    
  \# State structure for caching and performance  
  defstruct \[  
    \# Caches for fast lookups  
    customer\_cache: %{},           \# customer\_id \=\> customer\_data\_with\_history  
    crew\_suggestions\_cache: %{},   \# territory+datetime \=\> \[suggested\_crews\]  
    eta\_calculations\_cache: %{},   \# crew\_id+address \=\> eta\_data  
      
    \# Territory-specific settings  
    territory\_settings: %{  
      texas: %{  
        default\_eta\_window: 35,    \# 30-45 minute windows  
        traffic\_buffer: 1.2,       \# 20% traffic buffer  
        service\_radius\_miles: 25  
      },  
      california: %{  
        default\_eta\_window: 52,    \# 45-60 minute windows    
        traffic\_buffer: 1.5,       \# 50% traffic buffer for heavy traffic  
        service\_radius\_miles: 20   \# Smaller radius due to density  
      }  
    },  
      
    \# Active manual bookings tracking  
    active\_manual\_bookings: %{},   \# booking\_id \=\> booking\_state  
    last\_cache\_refresh: nil  
  \]  
    
  \========================================================================  
  \# PUBLIC API  
\========================================================================  
    
  def start\_link(opts \\\\ \[\]) do  
    GenServer.start\_link(\_\_MODULE\_\_, %\_\_MODULE\_\_{},   
      opts \++ \[name: \_\_MODULE\_\_\])  
  end  
    
  @doc """  
  Get customer with complete historical context for manual dispatch  
    
  \#\# Examples  
      iex\> ManualDispatch.get\_customer\_with\_history("cust\_123")  
      {:ok, %{customer: %{...}, history: \[...\], preferences: \[...\], suggested\_service: "deep\_clean"}}  
  """  
  def get\_customer\_with\_history(customer\_id) do  
    GenServer.call(\_\_MODULE\_\_, {:get\_customer\_with\_history, customer\_id})  
  end  
    
  @doc """  
  Create new customer and get intelligent crew suggestions  
  """  
  def create\_customer\_and\_suggest\_crew(customer\_data) do  
    GenServer.call(\_\_MODULE\_\_, {:create\_customer\_and\_suggest\_crew, customer\_data})  
  end  
    
  @doc """  
  Get intelligent crew suggestions for specific territory, time, and service  
    
  \#\# Examples  
      iex\> ManualDispatch.suggest\_crew\_for\_timeslot("california", \~U\[2025-09-25 14:00:00Z\], 180\)  
      {:ok, \[%{crew: %{...}, availability\_score: 0.9, eta\_window: "2:00 PM \- 3:00 PM", distance\_miles: 5.2}\]}  
  """  
  def suggest\_crew\_for\_timeslot(territory, datetime, service\_duration\_minutes) do  
    GenServer.call(\_\_MODULE\_\_, {:suggest\_crew\_for\_timeslot, territory, datetime, service\_duration\_minutes})  
  end  
    
  @doc """  
  Get available time slots for specific crew with intelligent suggestions  
  """  
  def suggest\_timeslots\_for\_crew(crew\_id, date, service\_duration\_minutes) do  
    GenServer.call(\_\_MODULE\_\_, {:suggest\_timeslots\_for\_crew, crew\_id, date, service\_duration\_minutes})  
  end  
    
  @doc """  
  Calculate accurate ETA window for crew at customer address  
  Territory-specific: CA 45-60min windows, TX 30-45min windows  
  """  
  def calculate\_eta\_window(crew\_id, customer\_address, appointment\_time) do  
    GenServer.call(\_\_MODULE\_\_, {:calculate\_eta\_window, crew\_id, customer\_address, appointment\_time})  
  end  
    
  @doc """  
  Create manual job with full validation and intelligent defaults  
  """  
  def create\_manual\_job(manual\_job\_params, opts \\\\ \[\]) do  
    GenServer.call(\_\_MODULE\_\_, {:create\_manual\_job, manual\_job\_params, opts}, 30\_000)  
  end  
    
  @doc """  
  Quick crew availability check for manual scheduling  
  """  
  def check\_crew\_quick\_availability(crew\_id, date\_range) do  
    GenServer.call(\_\_MODULE\_\_, {:check\_crew\_quick\_availability, crew\_id, date\_range})  
  end  
    
  @doc """  
  Get territory capacity and utilization for manual dispatch planning  
  """  
  def get\_territory\_capacity\_overview(territory, date\_range) do  
    GenServer.call(\_\_MODULE\_\_, {:get\_territory\_capacity\_overview, territory, date\_range})  
  end  
    
  @doc """  
  Search customers by name, phone, or address with fuzzy matching  
  """  
  def search\_customers(search\_query, territory \\\\ nil) do  
    GenServer.call(\_\_MODULE\_\_, {:search\_customers, search\_query, territory})  
  end  
    
  \# \==============================================================================  
  \# GENSERVER CALLBACKS  
  \# \==============================================================================  
    
  def init(state) do  
    \# Schedule periodic cache refresh  
    :timer.send\_interval(300\_000, :refresh\_caches)  \# Every 5 minutes  
      
    \# Subscribe to booking events for cache invalidation  
    Phoenix.PubSub.subscribe(MyApp.PubSub, "booking\_events")  
    Phoenix.PubSub.subscribe(MyApp.PubSub, "crew\_events")  
    Phoenix.PubSub.subscribe(MyApp.PubSub, "inventory\_events")  
      
    Logger.info("ManualDispatch service started with territory-specific ETA calculations")  
      
    {:ok, state}  
  end  
    
  def handle\_call({:get\_customer\_with\_history, customer\_id}, \_from, state) do  
    \# Check cache first  
    case Map.get(state.customer\_cache, customer\_id) do  
      nil \-\>  
        \# Load customer with full context  
        customer\_result \= load\_customer\_with\_complete\_context(customer\_id)  
          
        case customer\_result do  
          {:ok, customer\_data} \-\>  
            \# Cache the result  
            updated\_cache \= Map.put(state.customer\_cache, customer\_id, customer\_data)  
            {:reply, {:ok, customer\_data}, %{state | customer\_cache: updated\_cache}}  
              
          error \-\>  
            {:reply, error, state}  
        end  
          
      cached\_customer \-\>  
        {:reply, {:ok, cached\_customer}, state}  
    end  
  end  
    
  def handle\_call({:create\_customer\_and\_suggest\_crew, customer\_data}, \_from, state) do  
    \# Determine territory from address  
    territory \= determine\_territory\_from\_address(customer\_data.address)  
      
    result \= MyApp.Repo.transaction(fn \-\>  
      \# Create customer in HCP  
      case HCPService.create\_customer(customer\_data) do  
        {:ok, hcp\_customer} \-\>  
          \# Get intelligent crew suggestions for this customer  
          crew\_suggestions \= get\_intelligent\_crew\_suggestions\_for\_new\_customer(  
            customer\_data,   
            territory,   
            state.territory\_settings  
          )  
            
          \# Store customer context in Qdrant for future reference  
          store\_new\_customer\_context(hcp\_customer, territory)  
            
          %{  
            customer: hcp\_customer,  
            territory: territory,  
            suggested\_crews: crew\_suggestions,  
            service\_area\_info: get\_territory\_info(territory),  
            next\_available\_slots: get\_next\_available\_slots\_for\_territory(territory, 5\)  
          }  
            
        {:error, reason} \-\>  
          MyApp.Repo.rollback(reason)  
      end  
    end)  
      
    case result do  
      {:ok, creation\_result} \-\>  
        \# Log manual customer creation  
        AuditLogging.log\_event(  
          "created",  
          "customer",  
          creation\_result.customer.id,  
          %{  
            customer\_data: customer\_data,  
            territory: territory,  
            created\_via: "manual\_dispatch"  
          },  
          "manual\_dispatcher"  
        )  
          
        {:reply, {:ok, creation\_result}, state}  
          
      {:error, error} \-\>  
        {:reply, {:error, error}, state}  
    end  
  end  
    
  def handle\_call({:suggest\_crew\_for\_timeslot, territory, datetime, service\_duration\_minutes}, \_from, state) do  
    \# Check suggestions cache  
    cache\_key \= build\_suggestion\_cache\_key(territory, datetime, service\_duration\_minutes)  
      
    case Map.get(state.crew\_suggestions\_cache, cache\_key) do  
      nil \-\>  
        \# Generate fresh suggestions  
        suggestions \= generate\_crew\_suggestions\_for\_timeslot(  
          territory,   
          datetime,   
          service\_duration\_minutes,  
          state.territory\_settings  
        )  
          
        \# Cache suggestions (valid for 10 minutes)  
        cached\_suggestion \= %{  
          suggestions: suggestions,  
          cached\_at: DateTime.utc\_now()  
        }  
          
        updated\_cache \= Map.put(state.crew\_suggestions\_cache, cache\_key, cached\_suggestion)  
        {:reply, {:ok, suggestions}, %{state | crew\_suggestions\_cache: updated\_cache}}  
          
      cached\_data \-\>  
        \# Check if cache is still fresh (10 minutes)  
        if DateTime.diff(DateTime.utc\_now(), cached\_data.cached\_at, :second) \< 600 do  
          {:reply, {:ok, cached\_data.suggestions}, state}  
        else  
          \# Cache expired, generate fresh suggestions  
          suggestions \= generate\_crew\_suggestions\_for\_timeslot(  
            territory,   
            datetime,   
            service\_duration\_minutes,  
            state.territory\_settings  
          )  
            
          cached\_suggestion \= %{  
            suggestions: suggestions,  
            cached\_at: DateTime.utc\_now()  
          }  
            
          updated\_cache \= Map.put(state.crew\_suggestions\_cache, cache\_key, cached\_suggestion)  
          {:reply, {:ok, suggestions}, %{state | crew\_suggestions\_cache: updated\_cache}}  
        end  
    end  
  end  
    
  def handle\_call({:suggest\_timeslots\_for\_crew, crew\_id, date, service\_duration\_minutes}, \_from, state) do  
    territory \= determine\_crew\_territory(crew\_id)  
      
    \# Get crew's availability for the entire day  
    case InventoryService.get\_employee\_schedule(crew\_id, date) do  
      {:ok, schedule} \-\>  
        \# Find available time slots  
        available\_slots \= find\_available\_timeslots\_in\_schedule(  
          schedule.time\_slots,   
          service\_duration\_minutes  
        )  
          
        \# Enhance with intelligent suggestions  
        enhanced\_suggestions \= enhance\_timeslot\_suggestions(  
          available\_slots,  
          crew\_id,  
          territory,  
          state.territory\_settings  
        )  
          
        {:reply, {:ok, enhanced\_suggestions}, state}  
          
      {:error, reason} \-\>  
        {:reply, {:error, reason}, state}  
    end  
  end  
    
  def handle\_call({:calculate\_eta\_window, crew\_id, customer\_address, appointment\_time}, \_from, state) do  
    territory \= determine\_crew\_territory(crew\_id)  
    territory\_settings \= Map.get(state.territory\_settings, String.to\_atom(territory))  
      
    \# Check ETA cache  
    eta\_cache\_key \= "\#{crew\_id}\_\#{customer\_address}\_\#{DateTime.to\_date(appointment\_time)}"  
      
    case Map.get(state.eta\_calculations\_cache, eta\_cache\_key) do  
      nil \-\>  
        \# Calculate fresh ETA  
        eta\_result \= calculate\_territory\_specific\_eta(  
          crew\_id,  
          customer\_address,  
          appointment\_time,  
          territory,  
          territory\_settings  
        )  
          
        case eta\_result do  
          {:ok, eta\_data} \-\>  
            \# Cache ETA calculation (valid for 2 hours)  
            cached\_eta \= %{  
              eta\_data: eta\_data,  
              cached\_at: DateTime.utc\_now()  
            }  
              
            updated\_cache \= Map.put(state.eta\_calculations\_cache, eta\_cache\_key, cached\_eta)  
            {:reply, {:ok, eta\_data}, %{state | eta\_calculations\_cache: updated\_cache}}  
              
          error \-\>  
            {:reply, error, state}  
        end  
          
      cached\_eta \-\>  
        \# Check if cache is still fresh (2 hours)  
        if DateTime.diff(DateTime.utc\_now(), cached\_eta.cached\_at, :second) \< 7200 do  
          {:reply, {:ok, cached\_eta.eta\_data}, state}  
        else  
          \# Recalculate ETA  
          eta\_result \= calculate\_territory\_specific\_eta(  
            crew\_id,  
            customer\_address,  
            appointment\_time,  
            territory,  
            territory\_settings  
          )  
            
          case eta\_result do  
            {:ok, eta\_data} \-\>  
              cached\_eta \= %{  
                eta\_data: eta\_data,  
                cached\_at: DateTime.utc\_now()  
              }  
                
              updated\_cache \= Map.put(state.eta\_calculations\_cache, eta\_cache\_key, cached\_eta)  
              {:reply, {:ok, eta\_data}, %{state | eta\_calculations\_cache: updated\_cache}}  
                
            error \-\>  
              {:reply, error, state}  
          end  
        end  
    end  
  end  
    
  def handle\_call({:create\_manual\_job, manual\_job\_params, opts}, \_from, state) do  
    booking\_id \= generate\_manual\_booking\_id()  
      
    \# Track manual booking  
    booking\_state \= %{  
      id: booking\_id,  
      params: manual\_job\_params,  
      status: :validating,  
      created\_by: Keyword.get(opts, :created\_by, "manual\_dispatcher"),  
      started\_at: DateTime.utc\_now(),  
      steps\_completed: \[\]  
    }  
      
    updated\_state \= put\_in(state.active\_manual\_bookings\[booking\_id\], booking\_state)  
      
    \# Execute manual booking workflow  
    spawn\_link(fn \-\>  
      execute\_manual\_booking\_workflow(booking\_id, manual\_job\_params, opts)  
    end)  
      
    {:reply, {:ok, %{booking\_id: booking\_id, status: :processing}}, updated\_state}  
  end  
    
  def handle\_call({:check\_crew\_quick\_availability, crew\_id, date\_range}, \_from, state) do  
    {start\_date, end\_date} \= normalize\_date\_range(date\_range)  
    territory \= determine\_crew\_territory(crew\_id)  
      
    \# Quick availability check across date range  
    availability\_summary \= check\_crew\_availability\_summary(crew\_id, start\_date, end\_date)  
      
    \# Enhance with territory-specific insights  
    enhanced\_summary \= %{  
      crew\_id: crew\_id,  
      territory: territory,  
      date\_range: {start\_date, end\_date},  
      availability\_summary: availability\_summary,  
      utilization\_percentage: calculate\_crew\_utilization(availability\_summary),  
      recommended\_slots: get\_recommended\_booking\_slots(availability\_summary, territory),  
      conflicts: identify\_potential\_conflicts(availability\_summary),  
      time\_off\_periods: get\_crew\_time\_off\_in\_range(crew\_id, start\_date, end\_date)  
    }  
      
    {:reply, {:ok, enhanced\_summary}, state}  
  end  
    
  def handle\_call({:get\_territory\_capacity\_overview, territory, date\_range}, \_from, state) do  
    {start\_date, end\_date} \= normalize\_date\_range(date\_range)  
    territory\_settings \= Map.get(state.territory\_settings, String.to\_atom(territory))  
      
    \# Get territory capacity data  
    capacity\_overview \= calculate\_territory\_capacity\_overview(territory, start\_date, end\_date, territory\_settings)  
      
    {:reply, {:ok, capacity\_overview}, state}  
  end  
    
  def handle\_call({:search\_customers, search\_query, territory}, \_from, state) do  
    \# Search customers with fuzzy matching  
    search\_results \= search\_customers\_with\_context(search\_query, territory)  
      
    {:reply, {:ok, search\_results}, state}  
  end  
    
  \# Handle cache invalidation events  
  def handle\_info({:booking\_completed, event\_data}, state) do  
    \# Invalidate relevant caches  
    updated\_state \= invalidate\_caches\_for\_territory(state, event\_data.service\_area)  
    {:noreply, updated\_state}  
  end  
    
  def handle\_info({:crew\_updated, event\_data}, state) do  
    \# Clear crew-specific caches  
    updated\_state \= clear\_crew\_caches(state, event\_data.crew\_id)  
    {:noreply, updated\_state}  
  end  
    
  \# Periodic cache refresh  
  def handle\_info(:refresh\_caches, state) do  
    \# Clean expired cache entries  
    now \= DateTime.utc\_now()  
      
    \# Clean customer cache (keep entries for 1 hour)  
    updated\_customer\_cache \= Enum.filter(state.customer\_cache, fn {\_key, customer\_data} \-\>  
      DateTime.diff(now, customer\_data.cached\_at, :second) \< 3600  
    end) |\> Enum.into(%{})  
      
    \# Clean suggestions cache (keep entries for 10 minutes)  
    updated\_suggestions\_cache \= Enum.filter(state.crew\_suggestions\_cache, fn {\_key, cached\_data} \-\>  
      DateTime.diff(now, cached\_data.cached\_at, :second) \< 600  
    end) |\> Enum.into(%{})  
      
    \# Clean ETA cache (keep entries for 2 hours)  
    updated\_eta\_cache \= Enum.filter(state.eta\_calculations\_cache, fn {\_key, cached\_eta} \-\>  
      DateTime.diff(now, cached\_eta.cached\_at, :second) \< 7200  
    end) |\> Enum.into(%{})  
      
    {:noreply, %{state |  
      customer\_cache: updated\_customer\_cache,  
      crew\_suggestions\_cache: updated\_suggestions\_cache,  
      eta\_calculations\_cache: updated\_eta\_cache,  
      last\_cache\_refresh: now  
    }}  
  end  
    
  \=======================================================================  
  \# CUSTOMER CONTEXT AND HISTORY FUNCTIONS  
   \=======================================================================  
    
  defp load\_customer\_with\_complete\_context(customer\_id) do  
    \# Load customer from HCP  
    case HCPService.get\_customer(customer\_id) do  
      {:ok, hcp\_customer} \-\>  
        \# Get historical context from Qdrant  
        customer\_context \= QdrantEmbeddingService.find\_customer\_context(  
          hcp\_customer.mobile\_number,  
          hcp\_customer.email  
        )  
          
        case customer\_context do  
          {:ok, context} \-\>  
            \# Combine HCP data with AI context  
            complete\_customer \= %{  
              customer: hcp\_customer,  
              history: context.history,  
              preferences: context.preferences,  
              notes: context.notes,  
              suggested\_service: suggest\_service\_from\_history(context.history),  
              last\_service\_date: extract\_last\_service\_date(context.history),  
              preferred\_crew: extract\_preferred\_crew(context.history),  
              special\_instructions: extract\_special\_instructions(context.notes),  
              territory: determine\_territory\_from\_address(hcp\_customer.address),  
              cached\_at: DateTime.utc\_now()  
            }  
              
            {:ok, complete\_customer}  
              
          {:error, \_} \-\>  
            \# No AI context available, return basic customer data  
            basic\_customer \= %{  
              customer: hcp\_customer,  
              history: \[\],  
              preferences: \[\],  
              notes: \[\],  
              suggested\_service: "standard\_house\_clean",  
              territory: determine\_territory\_from\_address(hcp\_customer.address),  
              cached\_at: DateTime.utc\_now()  
            }  
              
            {:ok, basic\_customer}  
        end  
          
      {:error, reason} \-\>  
        {:error, reason}  
    end  
  end  
    
  defp suggest\_service\_from\_history(\[\]), do: "standard\_house\_clean"  
  defp suggest\_service\_from\_history(history) do  
    \# Analyze history to suggest most appropriate service  
    recent\_services \= history  
                     |\> Enum.take(3)  \# Last 3 services  
                     |\> Enum.map(& &1.service\_type)  
      
    \# Find most common service type  
    recent\_services  
    |\> Enum.frequencies()  
    |\> Enum.max\_by(fn {\_service, count} \-\> count end, fn \-\> {"standard\_house\_clean", 1} end)  
    |\> elem(0)  
  end  
    
  defp extract\_last\_service\_date(\[\]), do: nil  
  defp extract\_last\_service\_date(history) do  
    history  
    |\> List.first()  
    |\> Map.get(:booking\_date)  
  end  
    
  defp extract\_preferred\_crew(\[\]), do: nil  
  defp extract\_preferred\_crew(history) do  
    \# Find most frequently used crew  
    history  
    |\> Enum.map(& &1.crew\_id)  
    |\> Enum.frequencies()  
    |\> Enum.max\_by(fn {\_crew, count} \-\> count end, fn \-\> {nil, 0} end)  
    |\> case do  
      {nil, 0} \-\> nil  
      {crew\_id, \_count} \-\> crew\_id  
    end  
  end  
    
  defp extract\_special\_instructions(notes) do  
    \# Extract important notes/instructions  
    notes  
    |\> Enum.filter(fn note \-\> String.length(note) \> 10 end)  \# Filter out short notes  
    |\> Enum.take(3)  \# Keep top 3 most important  
  end  
    
  defp store\_new\_customer\_context(hcp\_customer, territory) do  
    \# Store new customer in Qdrant for future context  
    context\_text \= "New customer in \#{territory}: \#{hcp\_customer.first\_name} \#{hcp\_customer.last\_name} at \#{hcp\_customer.address}"  
      
    QdrantEmbeddingService.store\_context(%{  
      type: "new\_customer",  
      customer\_id: hcp\_customer.id,  
      customer\_phone: hcp\_customer.mobile\_number,  
      customer\_email: hcp\_customer.email,  
      territory: territory,  
      text: context\_text,  
      metadata: %{  
        customer\_data: hcp\_customer,  
        created\_via: "manual\_dispatch"  
      },  
      timestamp: DateTime.utc\_now()  
    })  
  end  
    
  \# \==============================================================================  
  \# INTELLIGENT CREW SUGGESTION FUNCTIONS  
  \# \==============================================================================  
    
  defp get\_intelligent\_crew\_suggestions\_for\_new\_customer(customer\_data, territory, territory\_settings) do  
    \# Get all active crews in territory  
    available\_crews \= CrewManagement.get\_crews\_by\_service\_area(territory)  
      
    \# Score crews based on multiple factors  
    Enum.map(available\_crews, fn crew \-\>  
      distance\_score \= calculate\_distance\_score\_for\_crew(crew, customer\_data.address, territory)  
      availability\_score \= calculate\_crew\_current\_availability(crew.id)  
      specialization\_score \= calculate\_crew\_specialization\_score(crew, "standard\_house\_clean")  
        
      total\_score \= (distance\_score \* 0.4) \+ (availability\_score \* 0.4) \+ (specialization\_score \* 0.2)  
        
      %{  
        crew: crew,  
        total\_score: total\_score,  
        distance\_miles: get\_estimated\_distance(crew, customer\_data.address),  
        current\_availability: availability\_score,  
        specialization\_match: specialization\_score,  
        recommended\_slots: get\_crew\_recommended\_slots(crew.id, territory\_settings)  
      }  
    end)  
    |\> Enum.sort\_by(& &1.total\_score, :desc)  
    |\> Enum.take(5)  \# Top 5 suggestions  
  end  
    
  defp generate\_crew\_suggestions\_for\_timeslot(territory, datetime, service\_duration\_minutes, territory\_settings) do  
    available\_crews \= CrewManagement.get\_crews\_by\_service\_area(territory)  
      
    \# Filter crews by availability at the requested time  
    available\_at\_time \= Enum.filter(available\_crews, fn crew \-\>  
      case InventoryService.check\_availability(crew.id, datetime, service\_duration\_minutes) do  
        {:available, \_} \-\> true  
        \_ \-\> false  
      end  
    end)  
      
    \# Score and enhance with territory-specific data  
    Enum.map(available\_at\_time, fn crew \-\>  
      availability\_score \= calculate\_detailed\_availability\_score(crew.id, datetime)  
      efficiency\_score \= calculate\_crew\_efficiency\_score(crew.id, territory)  
        
      %{  
        crew: crew,  
        availability\_score: availability\_score,  
        efficiency\_score: efficiency\_score,  
        estimated\_travel\_time: get\_estimated\_travel\_time\_to\_territory\_center(crew, territory),  
        current\_jobs\_today: get\_crew\_jobs\_count\_for\_date(crew.id, DateTime.to\_date(datetime)),  
        recommended\_eta\_window: calculate\_recommended\_eta\_window(crew.id, datetime, territory\_settings)  
      }  
    end)  
    |\> Enum.sort\_by(fn suggestion \-\>   
      suggestion.availability\_score \+ suggestion.efficiency\_score   
    end, :desc)  
    |\> Enum.take(8)  \# Top 8 suggestions for manual selection  
  end  
    
  defp enhance\_timeslot\_suggestions(available\_slots, crew\_id, territory, territory\_settings) do  
    Enum.map(available\_slots, fn slot \-\>  
      \# Calculate ETA window for this slot  
      eta\_window \= calculate\_slot\_eta\_window(slot, territory\_settings)  
        
      \# Determine slot quality score  
      quality\_score \= calculate\_timeslot\_quality\_score(slot, crew\_id, territory)  
        
      \# Get crew context for this time  
      crew\_context \= get\_crew\_context\_for\_timeslot(crew\_id, slot.start\_time)  
        
      %{  
        time\_slot: slot,  
        eta\_window: eta\_window,  
        quality\_score: quality\_score,  
        recommended: quality\_score \> 0.7,  
        crew\_context: crew\_context,  
        territory\_notes: get\_territory\_notes\_for\_timeslot(slot, territory)  
      }  
    end)  
    |\> Enum.sort\_by(& &1.quality\_score, :desc)  
  end  
    
  \# \==============================================================================  
  \# TERRITORY-SPECIFIC ETA CALCULATION FUNCTIONS  
  \# \==============================================================================  
    
  defp calculate\_territory\_specific\_eta(crew\_id, customer\_address, appointment\_time, territory, territory\_settings) do  
    \# Get crew's current or previous location  
    crew\_location \= get\_crew\_location\_for\_time(crew\_id, appointment\_time)  
      
    \# Calculate base travel time using MapBox  
    case MapBoxService.calculate\_distance\_and\_time(crew\_location, customer\_address) do  
      {:ok, travel\_data} \-\>  
        base\_travel\_minutes \= travel\_data.duration\_minutes  
          
        \# Apply territory-specific adjustments  
        adjusted\_travel\_time \= apply\_territory\_traffic\_adjustments(  
          base\_travel\_minutes,  
          appointment\_time,  
          territory,  
          territory\_settings  
        )  
          
        \# Calculate ETA window  
        eta\_window\_minutes \= territory\_settings.default\_eta\_window  
        earliest\_eta \= DateTime.add(appointment\_time, adjusted\_travel\_time \* 60, :second)  
        latest\_eta \= DateTime.add(earliest\_eta, eta\_window\_minutes \* 60, :second)  
          
        eta\_data \= %{  
          base\_travel\_minutes: base\_travel\_minutes,  
          adjusted\_travel\_minutes: adjusted\_travel\_time,  
          eta\_window\_minutes: eta\_window\_minutes,  
          earliest\_arrival: earliest\_eta,  
          latest\_arrival: latest\_eta,  
          confidence\_level: calculate\_eta\_confidence(territory, appointment\_time),  
          territory\_factors: %{  
            traffic\_buffer: territory\_settings.traffic\_buffer,  
            peak\_hours: is\_peak\_hours?(appointment\_time, territory),  
            weather\_impact: get\_weather\_impact(appointment\_time, territory)  
          }  
        }  
          
        {:ok, eta\_data}  
          
      {:error, reason} \-\>  
        \# Fallback ETA calculation  
        fallback\_eta\_data \= calculate\_fallback\_eta(crew\_id, customer\_address, appointment\_time, territory\_settings)  
        {:ok, fallback\_eta\_data}  
    end  
  end  
    
  defp apply\_territory\_traffic\_adjustments(base\_minutes, appointment\_time, territory, territory\_settings) do  
    hour \= appointment\_time.hour  
      
    \# Territory-specific peak hours and multipliers  
    {peak\_hours, peak\_multiplier} \= case territory do  
      "california" \-\> {\[7, 8, 9, 16, 17, 18, 19\], 1.8}  \# Heavy CA traffic  
      "texas" \-\> {\[7, 8, 17, 18\], 1.3}                   \# Moderate TX traffic  
    end  
      
    traffic\_multiplier \= if hour in peak\_hours do  
      peak\_multiplier  
    else  
      territory\_settings.traffic\_buffer  
    end  
      
    round(base\_minutes \* traffic\_multiplier)  
  end  
    
  defp calculate\_fallback\_eta(crew\_id, customer\_address, appointment\_time, territory\_settings) do  
    \# Simple fallback when MapBox fails  
    estimated\_travel\_minutes \= round(territory\_settings.default\_eta\_window \* 0.6)  
      
    %{  
      base\_travel\_minutes: estimated\_travel\_minutes,  
      adjusted\_travel\_minutes: estimated\_travel\_minutes,  
      eta\_window\_minutes: territory\_settings.default\_eta\_window,  
      earliest\_arrival: DateTime.add(appointment\_time, estimated\_travel\_minutes \* 60, :second),  
      latest\_arrival: DateTime.add(appointment\_time, territory\_settings.default\_eta\_window \* 60, :second),  
      confidence\_level: 0.6,  \# Lower confidence for fallback  
      fallback\_used: true  
    }  
  end  
    
  \# \==============================================================================  
  \# MANUAL BOOKING WORKFLOW EXECUTION  
  \# \==============================================================================  
    
  defp execute\_manual\_booking\_workflow(booking\_id, manual\_job\_params, opts) do  
    Logger.info("Starting manual booking workflow for \#{booking\_id}")  
      
    try do  
      \# Step 1: Validate parameters  
      update\_manual\_booking\_step(booking\_id, :validating\_params)  
      validated\_params \= validate\_manual\_job\_params(manual\_job\_params)  
        
      \# Step 2: Check availability  
      update\_manual\_booking\_step(booking\_id, :checking\_availability)  
      case InventoryService.check\_availability(  
        validated\_params.crew\_id,  
        validated\_params.appointment\_time,  
        validated\_params.service\_duration  
      ) do  
        {:available, \_slots} \-\> :ok  
        {:unavailable, reason} \-\> throw({:error, {:availability\_conflict, reason}})  
      end  
        
      \# Step 3: Generate quote if needed  
      update\_manual\_booking\_step(booking\_id, :generating\_quote)  
      quote \= if validated\_params.custom\_pricing do  
        validated\_params.quote  
      else  
        generate\_manual\_booking\_quote(validated\_params)  
      end  
        
      \# Step 4: Reserve time slot  
      update\_manual\_booking\_step(booking\_id, :reserving\_slot)  
      {:ok, reservation} \= InventoryService.reserve\_time\_slot(  
        validated\_params.crew\_id,  
        validated\_params.appointment\_time,  
        validated\_params.service\_duration,  
        customer\_address: validated\_params.customer\_address,  
        service\_type: validated\_params.service\_type,  
        expires\_in\_seconds: 1200,  \# 20 minutes for manual booking  
        created\_by: "manual\_dispatch"  
      )  
        
      \# Step 5: Create HCP job  
      update\_manual\_booking\_step(booking\_id, :creating\_hcp\_job)  
      case create\_hcp\_job\_from\_manual\_params(validated\_params, quote) do  
        {:ok, hcp\_job} \-\>  
          \# Step 6: Confirm reservation  
          update\_manual\_booking\_step(booking\_id, :confirming\_booking)  
          {:ok, \_confirmed\_slot} \= InventoryService.confirm\_reservation(  
            reservation.id,  
            %{  
              job\_id: hcp\_job.id,  
              customer\_id: validated\_params.customer\_id,  
              appointment\_id: hcp\_job.appointment\_id  
            }  
          )  
            
          \# Step 7: Store manual booking context  
          update\_manual\_booking\_step(booking\_id, :storing\_context)  
          store\_manual\_booking\_context(booking\_id, validated\_params, hcp\_job)  
            
          \# Success result  
          result \= {:ok, %{  
            booking\_id: booking\_id,  
            hcp\_job\_id: hcp\_job.id,  
            appointment\_id: hcp\_job.appointment\_id,  
            customer\_id: validated\_params.customer\_id,  
            crew\_id: validated\_params.crew\_id,  
            total\_price: quote.final\_price,  
            created\_via: "manual\_dispatch"  
          }}  
            
          complete\_manual\_booking\_workflow(booking\_id, result)  
            
        {:error, reason} \-\>  
          \# Cancel reservation on HCP failure  
          InventoryService.cancel\_reservation(reservation.id, "hcp\_creation\_failed")  
          throw({:error, {:hcp\_creation\_failed, reason}})  
      end  
        
    rescue  
      error \-\>  
        Logger.error("Manual booking workflow failed for \#{booking\_id}: \#{inspect(error)}")  
        result \= {:error, %{reason: error, booking\_id: booking\_id}}  
        complete\_manual\_booking\_workflow(booking\_id, result)  
          
    catch  
      {level, reason} \-\>  
        Logger.error("Manual booking workflow \#{level} for \#{booking\_id}: \#{inspect(reason)}")  
        result \= {level, %{reason: reason, booking\_id: booking\_id}}  
        complete\_manual\_booking\_workflow(booking\_id, result)  
    end  
  end  
    
  defp validate\_manual\_job\_params(params) do  
    \# Comprehensive validation of manual job parameters  
    required\_fields \= \[:customer\_id, :crew\_id, :appointment\_time, :service\_duration, :service\_type\]  
      
    Enum.each(required\_fields, fn field \-\>  
      unless Map.has\_key?(params, field) do  
        throw({:error, {:missing\_field, field}})  
      end  
    end)  
      
    \# Additional validations  
    if params.service\_duration \< 30 or params.service\_duration \> 480 do  
      throw({:error, {:invalid\_duration, "Duration must be between 30 and 480 minutes"}})  
    end  
      
    if DateTime.compare(params.appointment\_time, DateTime.utc\_now()) \!= :gt do  
      throw({:error, {:invalid\_time, "Appointment must be in the future"}})  
    end  
      
    params  
  end  
    
  defp generate\_manual\_booking\_quote(params) do  
    \# Generate quote for manual booking  
    territory \= determine\_crew\_territory(params.crew\_id)  
      
    Quoting.calculate\_quote(%{  
      service\_type: params.service\_type,  
      service\_duration: params.service\_duration,  
      customer\_address: params.customer\_address,  
      crew\_id: params.crew\_id,  
      manual\_booking: true  
    }, territory)  
  end  
    
  defp create\_hcp\_job\_from\_manual\_params(params, quote) do  
    \# Create HCP job with all required fields for manual booking  
    job\_data \= %{  
      customer\_id: params.customer\_id,  
      description: build\_manual\_job\_description(params),  
      service\_type: params.service\_type,  
      estimated\_duration: params.service\_duration,  
      total\_amount: quote.final\_price,  
      notes: params.notes || "Created via manual dispatch"  
    }  
      
    appointment\_data \= %{  
      start\_time: params.appointment\_time,  
      end\_time: DateTime.add(params.appointment\_time, params.service\_duration \* 60, :second),  
      assigned\_employee\_ids: get\_crew\_hcp\_employee\_ids(params.crew\_id),  
      notes: "Manual dispatch booking"  
    }  
      
    HCPService.create\_job\_with\_appointment(job\_data, appointment\_data)  
  end  
    
  defp build\_manual\_job\_description(params) do  
    base\_description \= "\#{params.service\_type} \- Duration: \#{params.service\_duration} minutes"  
      
    if params.special\_instructions do  
      "\#{base\_description} \- Special Instructions: \#{params.special\_instructions}"  
    else  
      base\_description  
    end  
  end  
    
  defp store\_manual\_booking\_context(booking\_id, params, hcp\_job) do  
    \# Store context in Qdrant for future learning  
    context\_text \= "Manual booking created: \#{params.service\_type} for customer \#{params.customer\_id} with crew \#{params.crew\_id}"  
      
    QdrantEmbeddingService.store\_context(%{  
      type: "manual\_booking",  
      booking\_id: booking\_id,  
      hcp\_job\_id: hcp\_job.id,  
      customer\_id: params.customer\_id,  
      crew\_id: params.crew\_id,  
      text: context\_text,  
      metadata: params,  
      timestamp: DateTime.utc\_now()  
    })  
  end  
    
  \# \==============================================================================  
  \# HELPER FUNCTIONS  
  \# \==============================================================================  
    
  defp determine\_territory\_from\_address(address) when is\_binary(address) do  
    address\_lower \= String.downcase(address)  
    cond do  
      String.contains?(address\_lower, "texas") or String.contains?(address\_lower, " tx ") \-\> "texas"  
      String.contains?(address\_lower, "california") or String.contains?(address\_lower, " ca ") \-\> "california"  
      String.contains?(address\_lower, "woodlands") \-\> "texas"  
      String.contains?(address\_lower, "orange county") \-\> "california"  
      true \-\> "texas"  \# Default fallback  
    end  
  end  
  defp determine\_territory\_from\_address(\_), do: "texas"  
    
  defp determine\_crew\_territory(crew\_id) do  
    case CrewManagement.get\_crew\_service\_area(crew\_id) do  
      {:ok, service\_area} \-\> service\_area  
      \_ \-\> "texas"  \# Default fallback  
    end  
  end  
    
  defp build\_suggestion\_cache\_key(territory, datetime, service\_duration) do  
    key\_data \= "\#{territory}\_\#{DateTime.to\_date(datetime)}\_\#{datetime.hour}\_\#{service\_duration}"  
    :crypto.hash(:md5, key\_data) |\> Base.encode16() |\> String.slice(0, 16\)  
  end  
    
  defp normalize\_date\_range({start\_date, end\_date}), do: {start\_date, end\_date}  
  defp normalize\_date\_range(date) when is\_struct(date, Date), do: {date, date}  
  defp normalize\_date\_range(\_), do: {Date.utc\_today(), Date.utc\_today()}  
    
  defp generate\_manual\_booking\_id do  
    "manual\_" \<\> (:crypto.strong\_rand\_bytes(8) |\> Base.encode16(case: :lower))  
  end  
    
  defp update\_manual\_booking\_step(booking\_id, step) do  
    GenServer.cast(\_\_MODULE\_\_, {:update\_manual\_booking\_step, booking\_id, step})  
  end  
    
  defp complete\_manual\_booking\_workflow(booking\_id, result) do  
    GenServer.cast(\_\_MODULE\_\_, {:complete\_manual\_booking, booking\_id, result})  
  end  
    
  \# Placeholder implementations for complex helper functions  
  defp find\_available\_timeslots\_in\_schedule(time\_slots, duration), do: \[\]  
  defp calculate\_distance\_score\_for\_crew(crew, address, territory), do: 0.8  
  defp calculate\_crew\_current\_availability(crew\_id), do: 0.7  
  defp calculate\_crew\_specialization\_score(crew, service\_type), do: 0.6  
  defp get\_estimated\_distance(crew, address), do: 8.5  
  defp get\_crew\_recommended\_slots(crew\_id, territory\_settings), do: \[\]  
  defp calculate\_detailed\_availability\_score(crew\_id, datetime), do: 0.8  
  defp calculate\_crew\_efficiency\_score(crew\_id, territory), do: 0.7  
  defp get\_estimated\_travel\_time\_to\_territory\_center(crew, territory), do: 25  
  defp get\_crew\_jobs\_count\_for\_date(crew\_id, date), do: 2  
  defp calculate\_recommended\_eta\_window(crew\_id, datetime, territory\_settings), do: "2:00 PM \- 3:00 PM"  
  defp calculate\_slot\_eta\_window(slot, territory\_settings), do: "TBD"  
  defp calculate\_timeslot\_quality\_score(slot, crew\_id, territory), do: 0.8  
  defp get\_crew\_context\_for\_timeslot(crew\_id, time), do: %{}  
  defp get\_territory\_notes\_for\_timeslot(slot, territory), do: ""  
  defp get\_crew\_location\_for\_time(crew\_id, time), do: %{latitude: 30.0, longitude: \-97.0}  
  defp calculate\_eta\_confidence(territory, time), do: 0.85  
  defp is\_peak\_hours?(datetime, territory), do: datetime.hour in \[8, 17\]  
  defp get\_weather\_impact(datetime, territory), do: 1.0  
  defp check\_crew\_availability\_summary(crew\_id, start\_date, end\_date), do: %{}  
  defp calculate\_crew\_utilization(summary), do: 0.75  
  defp get\_recommended\_booking\_slots(summary, territory), do: \[\]  
  defp identify\_potential\_conflicts(summary), do: \[\]  
  defp get\_crew\_time\_off\_in\_range(crew\_id, start\_date, end\_date), do: \[\]  
  defp calculate\_territory\_capacity\_overview(territory, start\_date, end\_date, settings), do: %{}  
  defp search\_customers\_with\_context(query, territory), do: \[\]  
  defp get\_territory\_info(territory), do: %{}  
  defp get\_next\_available\_slots\_for\_territory(territory, count), do: \[\]  
  defp get\_crew\_hcp\_employee\_ids(crew\_id), do: \[\]  
  defp invalidate\_caches\_for\_territory(state, territory), do: state  
  defp clear\_crew\_caches(state, crew\_id), do: state  
end

\# \==============================================================================  
\# GRAPHQL INTEGRATION FOR MANUAL DISPATCH  
\# \==============================================================================

defmodule ManualDispatch.GraphQL.Types do  
  use Absinthe.Schema.Notation  
    
  @desc "Customer with historical context"  
  object :customer\_with\_history do  
    field :customer, non\_null(:customer)  
    field :history, list\_of(:booking\_history)  
    field :preferences, list\_of(:string)  
    field :notes, list\_of(:string)  
    field :suggested\_service, :string  
    field :last\_service\_date, :datetime  
    field :preferred\_crew, :string  
    field :territory, non\_null(:service\_area)  
  end  
    
  @desc "Intelligent crew suggestion"  
  object :crew\_suggestion do  
    field :crew, non\_null(:crew)  
    field :total\_score, non\_null(:decimal)  
    field :distance\_miles, :decimal  
    field :current\_availability, non\_null(:decimal)  
    field :specialization\_match, non\_null(:decimal)  
    field :recommended\_slots, list\_of(:string)  
    field :eta\_window, :string  
  end  
    
  @desc "ETA calculation with territory specifics"  
  object :eta\_calculation do  
    field :base\_travel\_minutes, non\_null(:integer)  
    field :adjusted\_travel\_minutes, non\_null(:integer)  
    field :eta\_window\_minutes, non\_null(:integer)  
    field :earliest\_arrival, non\_null(:datetime)  
    field :latest\_arrival, non\_null(:datetime)  
    field :confidence\_level, non\_null(:decimal)  
    field :territory\_factors, :territory\_factors  
  end  
    
  object :territory\_factors do  
    field :traffic\_buffer, non\_null(:decimal)  
    field :peak\_hours, non\_null(:boolean)  
    field :weather\_impact, non\_null(:decimal)  
  end  
    
  @desc "Manual job creation parameters"  
  input\_object :manual\_job\_input do  
    field :customer\_id, non\_null(:string)  
    field :crew\_id, non\_null(:string)  
    field :appointment\_time, non\_null(:datetime)  
    field :service\_duration, non\_null(:integer)  
    field :service\_type, non\_null(:string)  
    field :customer\_address, non\_null(:string)  
    field :special\_instructions, :string  
    field :notes, :string  
    field :custom\_pricing, :boolean  
    field :quote, :quote\_input  
  end  
    
  input\_object :quote\_input do  
    field :base\_price, non\_null(:decimal)  
    field :final\_price, non\_null(:decimal)  
    field :tax\_amount, :decimal  
  end  
end

defmodule ManualDispatch.GraphQL.Queries do  
  use Absinthe.Schema.Notation  
    
  object :manual\_dispatch\_queries do  
    @desc "Get customer with complete historical context"  
    field :customer\_with\_history, :customer\_with\_history do  
      arg :customer\_id, non\_null(:string)  
        
      resolve fn args, \_info \-\>  
        ManualDispatch.get\_customer\_with\_history(args.customer\_id)  
      end  
    end  
      
    @desc "Get intelligent crew suggestions for specific timeslot"  
    field :crew\_suggestions, list\_of(:crew\_suggestion) do  
      arg :territory, non\_null(:service\_area)  
      arg :datetime, non\_null(:datetime)  
      arg :service\_duration, non\_null(:integer)  
        
      resolve fn args, \_info \-\>  
        ManualDispatch.suggest\_crew\_for\_timeslot(  
          to\_string(args.territory),  
          args.datetime,  
          args.service\_duration  
        )  
      end  
    end  
      
    @desc "Calculate ETA window for crew and customer"  
    field :eta\_calculation, :eta\_calculation do  
      arg :crew\_id, non\_null(:string)  
      arg :customer\_address, non\_null(:string)  
      arg :appointment\_time, non\_null(:datetime)  
        
      resolve fn args, \_info \-\>  
        ManualDispatch.calculate\_eta\_window(  
          args.crew\_id,  
          args.customer\_address,  
          args.appointment\_time  
        )  
      end  
    end  
      
    @desc "Search customers with fuzzy matching"  
    field :customer\_search, list\_of(:customer) do  
      arg :search\_query, non\_null(:string)  
      arg :territory, :service\_area  
        
      resolve fn args, \_info \-\>  
        territory \= if args.territory, do: to\_string(args.territory), else: nil  
        ManualDispatch.search\_customers(args.search\_query, territory)  
      end  
    end  
  end  
end

defmodule ManualDispatch.GraphQL.Mutations do  
  use Absinthe.Schema.Notation  
    
  object :manual\_dispatch\_mutations do  
    @desc "Create new customer and get crew suggestions"  
    field :create\_customer\_and\_suggest\_crew, :customer\_with\_history do  
      arg :customer\_data, non\_null(:customer\_input)  
        
      resolve fn args, %{context: context} \-\>  
        case ManualDispatch.create\_customer\_and\_suggest\_crew(args.customer\_data) do  
          {:ok, result} \-\> {:ok, result}  
          error \-\> error  
        end  
      end  
    end  
      
    @desc "Create manual job with full validation"  
    field :create\_manual\_job, :booking\_result do  
      arg :job\_params, non\_null(:manual\_job\_input)  
        
      resolve fn args, %{context: context} \-\>  
        opts \= \[  
          created\_by: context\[:current\_user\] || "manual\_dispatcher",  
          ip\_address: context\[:ip\_address\],  
          user\_agent: context\[:user\_agent\]  
        \]  
          
        ManualDispatch.create\_manual\_job(args.job\_params, opts)  
      end  
    end  
  end  
end  
