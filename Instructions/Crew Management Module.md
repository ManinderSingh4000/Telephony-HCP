\========================================================================  
\# CREW MANAGEMENT MODULE \- HCP Employee Mapping & Territory Isolation  
\========================================================================

defmodule CrewManagement do  
  @moduledoc """  
  Manages crew pairs (2 cleaners per crew), HouseCall Pro employee mapping,  
  and territory isolation (Texas vs California operations).  
    
  Business Rules:  
  \- Each crew has exactly 2 cleaners (lead \+ assistant)  
  \- Crews are territory-specific (never cross state lines)  
  \- Orange County CA: 9 crews (18 cleaners), up to 30 jobs/day  
  \- The Woodlands TX: 3 crews (6 cleaners), up to 12 jobs/day  
  """  
    
  use GenServer  
  import Ecto.Query  
  require Logger  
    
  alias CrewManagement.{Repo, Crew, CrewMember, CrewTimeOff}  
  alias AuditLogging  
    
  \# State structure with territory caches  
  defstruct \[  
    crews\_by\_territory: %{texas: %{}, california: %{}},  
    hcp\_employee\_mapping: %{},    \# hcp\_employee\_id \=\> crew\_member  
    active\_time\_off: %{},         \# crew\_id \=\> \[time\_off\_periods\]  
    territory\_stats: %{  
      texas: %{active\_crews: 0, total\_members: 0, jobs\_capacity: 12},  
      california: %{active\_crews: 0, total\_members: 0, jobs\_capacity: 30}  
    },  
    last\_sync\_at: nil  
  \]  
    
  \========================================================================  
  \# PUBLIC API  
 \========================================================================  
    
  def start\_link(opts \\\\ \[\]) do  
    GenServer.start\_link(\_\_MODULE\_\_, %\_\_MODULE\_\_{},   
      opts \++ \[name: \_\_MODULE\_\_\])  
  end  
    
  @doc """  
  Create a new crew pair with territory validation  
    
  \#\# Examples  
      iex\> CrewManagement.create\_crew\_pair(  
      ...\>   "hcp\_emp\_001", "hcp\_emp\_002",   
      ...\>   "Rodriguez Team", "123 Main St, Austin TX", "texas"  
      ...\> )  
      {:ok, %Crew{...}}  
  """  
  def create\_crew\_pair(lead\_hcp\_id, assistant\_hcp\_id, crew\_name, home\_address, service\_area) do  
    GenServer.call(\_\_MODULE\_\_, {:create\_crew\_pair, lead\_hcp\_id, assistant\_hcp\_id, crew\_name, home\_address, service\_area})  
  end  
    
  @doc """  
  Update crew's home address for route optimization  
  """  
  def update\_crew\_home\_address(crew\_id, new\_address) do  
    GenServer.call(\_\_MODULE\_\_, {:update\_home\_address, crew\_id, new\_address})  
  end  
    
  @doc """  
  Get HCP employee IDs for a crew (for webhook processing)  
  """  
  def get\_crew\_hcp\_employee\_ids(crew\_id) do  
    GenServer.call(\_\_MODULE\_\_, {:get\_hcp\_employee\_ids, crew\_id})  
  end  
    
  @doc """  
  Set crew time off with conflict detection  
  """  
  def set\_crew\_time\_off(crew\_id, start\_date, end\_date, reason) do  
    GenServer.call(\_\_MODULE\_\_, {:set\_time\_off, crew\_id, start\_date, end\_date, reason})  
  end  
    
  @doc """  
  Get all active crews in a service area (critical for territory isolation)  
  """  
  def get\_crews\_by\_service\_area(service\_area) do  
    GenServer.call(\_\_MODULE\_\_, {:get\_crews\_by\_area, service\_area})  
  end  
    
  @doc """  
  Sync HCP employees from webhook events  
  """  
  def sync\_hcp\_employees do  
    GenServer.call(\_\_MODULE\_\_, :sync\_hcp\_employees)  
  end  
    
  @doc """  
  Find crew by HCP employee ID (for webhook routing)  
  """  
  def find\_crew\_by\_hcp\_employee(hcp\_employee\_id) do  
    GenServer.call(\_\_MODULE\_\_, {:find\_crew\_by\_hcp\_employee, hcp\_employee\_id})  
  end  
    
  @doc """  
  Get territory statistics and capacity  
  """  
  def get\_territory\_stats(service\_area) do  
    GenServer.call(\_\_MODULE\_\_, {:get\_territory\_stats, service\_area})  
  end  
    
  @doc """  
  Check crew availability on specific date  
  """  
  def is\_crew\_available?(crew\_id, date) do  
    GenServer.call(\_\_MODULE\_\_, {:check\_availability, crew\_id, date})  
  end  
    
  @doc """  
  Get crew's current performance metrics  
  """  
  def get\_crew\_performance(crew\_id, date\_range \\\\ nil) do  
    GenServer.call(\_\_MODULE\_\_, {:get\_crew\_performance, crew\_id, date\_range})  
  end  
    
  \========================================================================  
  \# GENSERVER CALLBACKS  
\========================================================================  
    
  def init(state) do  
    \# Schedule periodic sync with HCP  
    :timer.send\_interval(300\_000, :sync\_hcp\_data)  \# Every 5 minutes  
      
    \# Subscribe to HCP employee webhook events  
    Phoenix.PubSub.subscribe(MyApp.PubSub, "hcp\_employee\_webhooks")  
    Phoenix.PubSub.subscribe(MyApp.PubSub, "crew\_updates")  
      
    \# Load initial data  
    {:ok, state, {:continue, :load\_initial\_data}}  
  end  
    
  def handle\_continue(:load\_initial\_data, state) do  
    \# Load crews by territory  
    texas\_crews \= load\_crews\_by\_territory("texas")  
    california\_crews \= load\_crews\_by\_territory("california")  
      
    crews\_by\_territory \= %{  
      texas: Map.new(texas\_crews, fn crew \-\> {crew.id, crew} end),  
      california: Map.new(california\_crews, fn crew \-\> {crew.id, crew} end)  
    }  
      
    \# Load HCP employee mapping  
    hcp\_mapping \= load\_hcp\_employee\_mapping()  
      
    \# Load active time off  
    active\_time\_off \= load\_active\_time\_off()  
      
    \# Calculate territory stats  
    territory\_stats \= calculate\_territory\_stats(texas\_crews, california\_crews)  
      
    Logger.info("CrewManagement loaded: TX=\#{length(texas\_crews)} crews, CA=\#{length(california\_crews)} crews")  
      
    {:noreply, %{state |  
      crews\_by\_territory: crews\_by\_territory,  
      hcp\_employee\_mapping: hcp\_mapping,  
      active\_time\_off: active\_time\_off,  
      territory\_stats: territory\_stats,  
      last\_sync\_at: DateTime.utc\_now()  
    }}  
  end  
    
  def handle\_call({:create\_crew\_pair, lead\_hcp\_id, assistant\_hcp\_id, crew\_name, home\_address, service\_area}, \_from, state) do  
    \# Validate service area  
    unless service\_area in \["texas", "california"\] do  
      {:reply, {:error, :invalid\_service\_area}, state}  
    else  
      \# Validate HCP employees aren't already assigned  
      if hcp\_employee\_already\_assigned?(state.hcp\_employee\_mapping, \[lead\_hcp\_id, assistant\_hcp\_id\]) do  
        {:reply, {:error, :employee\_already\_assigned}, state}  
      else  
        result \= Repo.transaction(fn \-\>  
          \# Geocode home address for routing  
          coordinates \= geocode\_address(home\_address)  
            
          \# Create crew  
          crew\_attrs \= %{  
            name: crew\_name,  
            service\_area: service\_area,  
            home\_address: home\_address,  
            home\_coordinates: coordinates,  
            active: true  
          }  
            
          crew \= %Crew{}  
          |\> Crew.changeset(crew\_attrs)  
          |\> Repo.insert\!()  
            
          \# Create crew members  
          lead\_member \= %CrewMember{}  
          |\> CrewMember.changeset(%{  
            crew\_id: crew.id,  
            hcp\_employee\_id: lead\_hcp\_id,  
            role: "lead",  
            hourly\_rate: get\_default\_lead\_rate(service\_area),  
            benefits\_multiplier: 1.3  
          })  
          |\> Repo.insert\!()  
            
          assistant\_member \= %CrewMember{}  
          |\> CrewMember.changeset(%{  
            crew\_id: crew.id,  
            hcp\_employee\_id: assistant\_hcp\_id,  
            role: "assistant",  
            hourly\_rate: get\_default\_assistant\_rate(service\_area),  
            benefits\_multiplier: 1.3  
          })  
          |\> Repo.insert\!()  
            
          \# Load full crew with members  
          crew\_with\_members \= Repo.preload(crew, :crew\_members)  
            
          \# Log audit event  
          AuditLogging.log\_event(  
            "created",  
            "crew",  
            crew.id,  
            %{  
              crew\_name: crew\_name,  
              service\_area: service\_area,  
              home\_address: home\_address,  
              lead\_hcp\_id: lead\_hcp\_id,  
              assistant\_hcp\_id: assistant\_hcp\_id  
            },  
            "crew\_management"  
          )  
            
          crew\_with\_members  
        end)  
          
        case result do  
          {:ok, crew} \-\>  
            \# Update state  
            updated\_state \= add\_crew\_to\_state(state, crew, service\_area)  
              
            \# Publish crew created event  
            publish\_crew\_event(:crew\_created, %{  
              crew: crew,  
              service\_area: service\_area  
            })  
              
            {:reply, {:ok, crew}, updated\_state}  
              
          {:error, changeset} \-\>  
            {:reply, {:error, changeset}, state}  
        end  
      end  
    end  
  end  
    
  def handle\_call({:get\_crews\_by\_area, service\_area}, \_from, state) do  
    service\_area\_atom \= String.to\_atom(service\_area)  
    crews \= Map.get(state.crews\_by\_territory, service\_area\_atom, %{})  
           |\> Map.values()  
           |\> Enum.filter(& &1.active)  
      
    {:reply, crews, state}  
  end  
    
  def handle\_call({:get\_hcp\_employee\_ids, crew\_id}, \_from, state) do  
    crew \= find\_crew\_in\_territories(state.crews\_by\_territory, crew\_id)  
      
    case crew do  
      nil \-\>   
        {:reply, {:error, :crew\_not\_found}, state}  
          
      crew \-\>  
        hcp\_ids \= crew.crew\_members  
                  |\> Enum.map(& &1.hcp\_employee\_id)  
        {:reply, {:ok, hcp\_ids}, state}  
    end  
  end  
    
  def handle\_call({:set\_time\_off, crew\_id, start\_date, end\_date, reason}, \_from, state) do  
    crew \= find\_crew\_in\_territories(state.crews\_by\_territory, crew\_id)  
      
    case crew do  
      nil \-\>  
        {:reply, {:error, :crew\_not\_found}, state}  
          
      crew \-\>  
        \# Check for conflicts with existing bookings  
        conflicts \= check\_time\_off\_conflicts(crew\_id, start\_date, end\_date)  
          
        if not Enum.empty?(conflicts) do  
          {:reply, {:error, {:conflicts, conflicts}}, state}  
        else  
          \# Create time off record  
          time\_off\_attrs \= %{  
            crew\_id: crew\_id,  
            start\_date: start\_date,  
            end\_date: end\_date,  
            reason: reason,  
            created\_by: "crew\_management"  
          }  
            
          case %CrewTimeOff{}  
               |\> CrewTimeOff.changeset(time\_off\_attrs)  
               |\> Repo.insert() do  
            {:ok, time\_off} \-\>  
              \# Update state  
              updated\_time\_off \= add\_time\_off\_to\_state(state.active\_time\_off, crew\_id, time\_off)  
                
              \# Block time slots in TimeSlotInventory  
              block\_crew\_time\_slots(crew, start\_date, end\_date, reason)  
                
              \# Log audit event  
              AuditLogging.log\_event(  
                "time\_off\_set",  
                "crew",  
                crew\_id,  
                time\_off\_attrs,  
                "crew\_management"  
              )  
                
              \# Publish event  
              publish\_crew\_event(:crew\_time\_off\_set, %{  
                crew\_id: crew\_id,  
                start\_date: start\_date,  
                end\_date: end\_date,  
                reason: reason  
              })  
                
              {:reply, {:ok, time\_off}, %{state | active\_time\_off: updated\_time\_off}}  
                
            {:error, changeset} \-\>  
              {:reply, {:error, changeset}, state}  
          end  
        end  
    end  
  end  
    
  def handle\_call({:find\_crew\_by\_hcp\_employee, hcp\_employee\_id}, \_from, state) do  
    case Map.get(state.hcp\_employee\_mapping, hcp\_employee\_id) do  
      nil \-\>   
        {:reply, {:error, :not\_found}, state}  
          
      crew\_member \-\>  
        crew \= find\_crew\_in\_territories(state.crews\_by\_territory, crew\_member.crew\_id)  
        {:reply, {:ok, crew}, state}  
    end  
  end  
    
  def handle\_call({:get\_territory\_stats, service\_area}, \_from, state) do  
    service\_area\_atom \= String.to\_atom(service\_area)  
    stats \= Map.get(state.territory\_stats, service\_area\_atom)  
    {:reply, {:ok, stats}, state}  
  end  
    
  def handle\_call({:check\_availability, crew\_id, date}, \_from, state) do  
    \# Check if crew has time off on this date  
    time\_off\_periods \= Map.get(state.active\_time\_off, crew\_id, \[\])  
      
    is\_available \= not Enum.any?(time\_off\_periods, fn time\_off \-\>  
      Date.compare(date, time\_off.start\_date) \!= :lt and  
      Date.compare(date, time\_off.end\_date) \!= :gt  
    end)  
      
    {:reply, is\_available, state}  
  end  
    
  def handle\_call({:get\_crew\_performance, crew\_id, date\_range}, \_from, state) do  
    performance\_data \= get\_crew\_performance\_data(crew\_id, date\_range)  
    {:reply, {:ok, performance\_data}, state}  
  end  
    
  def handle\_call(:sync\_hcp\_employees, \_from, state) do  
    case sync\_with\_hcp\_api() do  
      {:ok, sync\_results} \-\>  
        \# Update state with synced data  
        updated\_state \= apply\_hcp\_sync\_results(state, sync\_results)  
          
        Logger.info("HCP employee sync completed: \#{sync\_results.updated\_count} updated")  
          
        {:reply, {:ok, sync\_results}, updated\_state}  
          
      {:error, reason} \-\>  
        Logger.error("HCP employee sync failed: \#{inspect(reason)}")  
        {:reply, {:error, reason}, state}  
    end  
  end  
    
  \# Handle HCP webhook events  
  def handle\_info({:hcp\_webhook, "employee.updated", payload}, state) do  
    employee\_data \= payload\["employee"\]  
    hcp\_employee\_id \= employee\_data\["id"\]  
      
    \# Check if this employee is part of a crew  
    case Map.get(state.hcp\_employee\_mapping, hcp\_employee\_id) do  
      nil \-\>  
        \# Not our employee, ignore  
        {:noreply, state}  
          
      crew\_member \-\>  
        \# Update crew member data  
        updated\_member \= update\_crew\_member\_from\_hcp(crew\_member, employee\_data)  
        updated\_mapping \= Map.put(state.hcp\_employee\_mapping, hcp\_employee\_id, updated\_member)  
          
        Logger.info("Updated crew member \#{crew\_member.id} from HCP webhook")  
          
        {:noreply, %{state | hcp\_employee\_mapping: updated\_mapping}}  
    end  
  end  
    
  \# Periodic sync with HCP  
  def handle\_info(:sync\_hcp\_data, state) do  
    \# Queue background sync job  
    %{action: "sync\_hcp\_employees"}  
    |\> HCPCrewSyncJob.new()  
    |\> Oban.insert()  
      
    {:noreply, state}  
  end  
    
  \========================================================================  
  \# PRIVATE HELPER FUNCTIONS  
\========================================================================  
    
  defp load\_crews\_by\_territory(service\_area) do  
    from(c in Crew,  
      where: c.service\_area \== ^service\_area and c.active \== true,  
      preload: \[:crew\_members\]  
    )  
    |\> Repo.all()  
  end  
    
  defp load\_hcp\_employee\_mapping do  
    crew\_members \= from(cm in CrewMember,  
      join: c in assoc(cm, :crew),  
      where: c.active \== true,  
      preload: \[:crew\]  
    )  
    |\> Repo.all()  
      
    Map.new(crew\_members, fn cm \-\> {cm.hcp\_employee\_id, cm} end)  
  end  
    
  defp load\_active\_time\_off do  
    today \= Date.utc\_today()  
      
    active\_time\_off \= from(cto in CrewTimeOff,  
      where: cto.end\_date \>= ^today,  
      order\_by: \[asc: cto.start\_date\]  
    )  
    |\> Repo.all()  
      
    Enum.group\_by(active\_time\_off, & &1.crew\_id)  
  end  
    
  defp calculate\_territory\_stats(texas\_crews, california\_crews) do  
    %{  
      texas: %{  
        active\_crews: length(texas\_crews),  
        total\_members: texas\_crews |\> Enum.map(\&length(&1.crew\_members)) |\> Enum.sum(),  
        jobs\_capacity: 12,  \# The Woodlands capacity  
        avg\_jobs\_per\_crew: if(length(texas\_crews) \> 0, do: 12 / length(texas\_crews), else: 0\)  
      },  
      california: %{  
        active\_crews: length(california\_crews),  
        total\_members: california\_crews |\> Enum.map(\&length(&1.crew\_members)) |\> Enum.sum(),  
        jobs\_capacity: 30,  \# Orange County capacity  
        avg\_jobs\_per\_crew: if(length(california\_crews) \> 0, do: 30 / length(california\_crews), else: 0\)  
      }  
    }  
  end  
    
  defp find\_crew\_in\_territories(crews\_by\_territory, crew\_id) do  
    case Map.get(crews\_by\_territory.texas, crew\_id) do  
      nil \-\> Map.get(crews\_by\_territory.california, crew\_id)  
      crew \-\> crew  
    end  
  end  
    
  defp hcp\_employee\_already\_assigned?(hcp\_mapping, hcp\_employee\_ids) do  
    Enum.any?(hcp\_employee\_ids, fn id \-\> Map.has\_key?(hcp\_mapping, id) end)  
  end  
    
  defp get\_default\_lead\_rate(service\_area) do  
    case service\_area do  
      "california" \-\> Decimal.new("25.00")  \# Higher CA rates  
      "texas" \-\> Decimal.new("22.00")       \# Lower TX rates  
    end  
  end  
    
  defp get\_default\_assistant\_rate(service\_area) do  
    case service\_area do  
      "california" \-\> Decimal.new("20.00")  \# Higher CA rates  
      "texas" \-\> Decimal.new("18.00")       \# Lower TX rates    
    end  
  end  
    
  defp geocode\_address(address) do  
    \# Use MapBox geocoding API to get coordinates  
    case MapBoxService.geocode\_address(address) do  
      {:ok, {lat, lng}} \-\>   
        \# Store as PostGIS point  
        %Geo.Point{coordinates: {lng, lat}, srid: 4326}  
      {:error, \_reason} \-\>   
        nil  
    end  
  end  
    
  defp add\_crew\_to\_state(state, crew, service\_area) do  
    service\_area\_atom \= String.to\_atom(service\_area)  
      
    \# Add to territory cache  
    updated\_crews \= put\_in(state.crews\_by\_territory\[service\_area\_atom\]\[crew.id\], crew)  
      
    \# Update HCP mapping for crew members  
    updated\_mapping \= Enum.reduce(crew.crew\_members, state.hcp\_employee\_mapping, fn member, acc \-\>  
      Map.put(acc, member.hcp\_employee\_id, member)  
    end)  
      
    \# Update territory stats  
    updated\_stats \= update\_territory\_stat(state.territory\_stats, service\_area\_atom, :active\_crews, 1\)  
    updated\_stats \= update\_territory\_stat(updated\_stats, service\_area\_atom, :total\_members, 2\)  
      
    %{state |  
      crews\_by\_territory: updated\_crews,  
      hcp\_employee\_mapping: updated\_mapping,  
      territory\_stats: updated\_stats  
    }  
  end  
    
  defp update\_territory\_stat(territory\_stats, service\_area\_atom, stat\_key, increment) do  
    current\_stats \= Map.get(territory\_stats, service\_area\_atom)  
    current\_value \= Map.get(current\_stats, stat\_key, 0\)  
    updated\_stats \= Map.put(current\_stats, stat\_key, current\_value \+ increment)  
    Map.put(territory\_stats, service\_area\_atom, updated\_stats)  
  end  
    
  defp check\_time\_off\_conflicts(crew\_id, start\_date, end\_date) do  
    \# Check for existing bookings in TimeSlotInventory  
    \# This would integrate with the TimeSlotInventory service  
    \[\]  \# Placeholder \- would return conflicting bookings  
  end  
    
  defp add\_time\_off\_to\_state(active\_time\_off, crew\_id, time\_off) do  
    current\_time\_off \= Map.get(active\_time\_off, crew\_id, \[\])  
    updated\_time\_off \= \[time\_off | current\_time\_off\] |\> Enum.sort\_by(& &1.start\_date)  
    Map.put(active\_time\_off, crew\_id, updated\_time\_off)  
  end  
    
  defp block\_crew\_time\_slots(crew, start\_date, end\_date, reason) do  
    \# Block time slots for all crew members  
    Enum.each(crew.crew\_members, fn member \-\>  
      \# Convert dates to datetime range  
      start\_datetime \= DateTime.new\!(start\_date, \~T\[00:00:00\])  
      end\_datetime \= DateTime.new\!(end\_date, \~T\[23:59:59\])  
        
      \# Block slots in TimeSlotInventory  
      TimeSlotInventory.InventoryService.block\_time\_slot(  
        member.hcp\_employee\_id,  
        start\_datetime,  
        end\_datetime,  
        "crew\_time\_off: \#{reason}",  
        crew.service\_area  
      )  
    end)  
  end  
    
  defp sync\_with\_hcp\_api do  
    \# Sync employee data from HCP API  
    \# This would call HCP API to get updated employee information  
    {:ok, %{updated\_count: 0, errors: \[\]}}  
  end  
    
  defp apply\_hcp\_sync\_results(state, \_sync\_results) do  
    \# Apply sync results to state  
    \# Placeholder implementation  
    state  
  end  
    
  defp update\_crew\_member\_from\_hcp(crew\_member, employee\_data) do  
    \# Update crew member fields from HCP employee data  
    updated\_fields \= %{  
      first\_name: employee\_data\["first\_name"\],  
      last\_name: employee\_data\["last\_name"\],  
      email: employee\_data\["email"\],  
      mobile\_number: employee\_data\["mobile\_number"\]  
    }  
      
    crew\_member  
    |\> CrewMember.changeset(updated\_fields)  
    |\> Repo.update\!()  
  end  
    
  defp get\_crew\_performance\_data(crew\_id, date\_range) do  
    \# Get performance metrics from AuditLogging  
    AuditLogging.get\_crew\_performance\_metrics(crew\_id, date\_range)  
  end  
    
  defp publish\_crew\_event(event\_type, event\_data) do  
    Phoenix.PubSub.broadcast(  
      MyApp.PubSub,  
      "crew\_events",  
      {event\_type, event\_data}  
    )  
      
    \# Also publish to specific territory channel  
    if service\_area \= event\_data\[:service\_area\] do  
      Phoenix.PubSub.broadcast(  
        MyApp.PubSub,  
        "territory:\#{service\_area}",  
        {event\_type, event\_data}  
      )  
    end  
  end  
end

\========================================================================  
\# DATABASE SCHEMAS  
\========================================================================

defmodule CrewManagement.Crew do  
  use Ecto.Schema  
  import Ecto.Changeset  
    
  @primary\_key {:id, :binary\_id, autogenerate: true}  
    
  schema "crews" do  
    field :name, :string  
    field :service\_area, :string  \# CRITICAL: "texas" or "california"  
    field :home\_address, :string  
    field :home\_coordinates, Geo.PostGIS.Geometry  \# PostGIS point for routing  
    field :active, :boolean, default: true  
      
    has\_many :crew\_members, CrewManagement.CrewMember, foreign\_key: :crew\_id  
    has\_many :crew\_time\_off, CrewManagement.CrewTimeOff, foreign\_key: :crew\_id  
      
    timestamps(type: :utc\_datetime)  
  end  
    
  def changeset(crew, attrs) do  
    crew  
    |\> cast(attrs, \[:name, :service\_area, :home\_address, :home\_coordinates, :active\])  
    |\> validate\_required(\[:name, :service\_area, :home\_address\])  
    |\> validate\_inclusion(:service\_area, \["texas", "california"\])  
    |\> unique\_constraint(\[:name, :service\_area\])  
  end  
end

defmodule CrewManagement.CrewMember do  
  use Ecto.Schema  
  import Ecto.Changeset  
    
  @primary\_key {:id, :binary\_id, autogenerate: true}  
    
  schema "crew\_members" do  
    field :hcp\_employee\_id, :string  \# HouseCall Pro employee ID  
    field :first\_name, :string  
    field :last\_name, :string  
    field :email, :string  
    field :mobile\_number, :string  
    field :role, :string  \# "lead" or "assistant"  
    field :hourly\_rate, :decimal  
    field :benefits\_multiplier, :decimal, default: Decimal.new("1.30")  
    field :active, :boolean, default: true  
      
    belongs\_to :crew, CrewManagement.Crew, type: :binary\_id  
      
    timestamps(type: :utc\_datetime)  
  end  
    
  def changeset(crew\_member, attrs) do  
    crew\_member  
    |\> cast(attrs, \[:crew\_id, :hcp\_employee\_id, :first\_name, :last\_name, :email,   
                   :mobile\_number, :role, :hourly\_rate, :benefits\_multiplier, :active\])  
    |\> validate\_required(\[:crew\_id, :hcp\_employee\_id, :role\])  
    |\> validate\_inclusion(:role, \["lead", "assistant"\])  
    |\> unique\_constraint(:hcp\_employee\_id)  
    |\> foreign\_key\_constraint(:crew\_id)  
  end  
end

defmodule CrewManagement.CrewTimeOff do  
  use Ecto.Schema  
  import Ecto.Changeset  
    
  @primary\_key {:id, :binary\_id, autogenerate: true}  
    
  schema "crew\_time\_off" do  
    field :start\_date, :date  
    field :end\_date, :date  
    field :reason, :string  
    field :created\_by, :string  
    field :approved, :boolean, default: true  
      
    belongs\_to :crew, CrewManagement.Crew, type: :binary\_id  
      
    timestamps(type: :utc\_datetime)  
  end  
    
  def changeset(crew\_time\_off, attrs) do  
    crew\_time\_off  
    |\> cast(attrs, \[:crew\_id, :start\_date, :end\_date, :reason, :created\_by, :approved\])  
    |\> validate\_required(\[:crew\_id, :start\_date, :end\_date, :reason\])  
    |\> validate\_date\_order()  
    |\> foreign\_key\_constraint(:crew\_id)  
  end  
    
  defp validate\_date\_order(changeset) do  
    start\_date \= get\_field(changeset, :start\_date)  
    end\_date \= get\_field(changeset, :end\_date)  
      
    if start\_date && end\_date && Date.compare(start\_date, end\_date) \== :gt do  
      add\_error(changeset, :end\_date, "must be after start date")  
    else  
      changeset  
    end  
  end  
end

\========================================================================  
\# OBAN BACKGROUND JOBS  
\========================================================================

defmodule HCPCrewSyncJob do  
  @moduledoc """  
  Background job for syncing crew/employee data with HCP API  
  """  
    
  use Oban.Worker, queue: :crew\_sync, max\_attempts: 3  
    
  @impl Oban.Worker  
  def perform(%Oban.Job{args: %{"action" \=\> "sync\_hcp\_employees"}}) do  
    Logger.info("Starting HCP employee sync job")  
      
    case CrewManagement.sync\_hcp\_employees() do  
      {:ok, results} \-\>  
        Logger.info("HCP sync completed: \#{results.updated\_count} employees updated")  
        :ok  
          
      {:error, reason} \-\>  
        Logger.error("HCP sync failed: \#{inspect(reason)}")  
        {:error, reason}  
    end  
  end  
end

\========================================================================  
\# MAPBOX SERVICE FOR GEOCODING  
\========================================================================

defmodule MapBoxService do  
  @api\_key System.get\_env("MAPBOX\_API\_KEY")  
  @base\_url "https://api.mapbox.com"  
    
  def geocode\_address(address) do  
    if @api\_key do  
      geocode\_with\_mapbox(address)  
    else  
      \# Fallback for development  
      {:ok, {30.2672, \-97.7431}}  \# Austin, TX default  
    end  
  end  
    
  defp geocode\_with\_mapbox(address) do  
    url \= "\#{@base\_url}/geocoding/v5/mapbox.places/\#{URI.encode(address)}.json"  
    params \= \[  
      access\_token: @api\_key,  
      limit: 1  
    \]  
      
    case HTTPoison.get(url, \[\], params: params) do  
      {:ok, %{status\_code: 200, body: body}} \-\>  
        response \= Jason.decode\!(body)  
          
        if response\["features"\] && length(response\["features"\]) \> 0 do  
          coordinates \= get\_in(response, \["features", 0, "geometry", "coordinates"\])  
          \# MapBox returns \[lng, lat\], we want {lat, lng}  
          {:ok, {Enum.at(coordinates, 1), Enum.at(coordinates, 0)}}  
        else  
          {:error, :not\_found}  
        end  
          
      {:ok, %{status\_code: status}} \-\>  
        {:error, "MapBox API returned status \#{status}"}  
          
      {:error, reason} \-\>  
        {:error, "MapBox API request failed: \#{inspect(reason)}"}  
    end  
  end  
end

\========================================================================  
\# GRAPHQL INTEGRATION  
\========================================================================

defmodule CrewManagement.GraphQL.Types do  
  use Absinthe.Schema.Notation  
    
  @desc "Service area for territory isolation"  
  enum :service\_area do  
    value :texas  
    value :california  
  end  
    
  @desc "Crew member role"  
  enum :crew\_member\_role do  
    value :lead  
    value :assistant  
  end  
    
  @desc "Individual crew member"  
  object :crew\_member do  
    field :id, non\_null(:id)  
    field :hcp\_employee\_id, non\_null(:string)  
    field :first\_name, :string  
    field :last\_name, :string  
    field :role, non\_null(:crew\_member\_role)  
    field :hourly\_rate, :decimal  
    field :active, non\_null(:boolean)  
  end  
    
  @desc "Crew pair (2 cleaners)"  
  object :crew do  
    field :id, non\_null(:id)  
    field :name, non\_null(:string)  
    field :service\_area, non\_null(:service\_area)  
    field :home\_address, non\_null(:string)  
    field :active, non\_null(:boolean)  
    field :crew\_members, list\_of(:crew\_member)  
    field :current\_capacity, :integer  
    field :jobs\_this\_week, :integer  
  end  
    
  @desc "Territory statistics"  
  object :territory\_stats do  
    field :service\_area, non\_null(:service\_area)  
    field :active\_crews, non\_null(:integer)  
    field :total\_members, non\_null(:integer)  
    field :jobs\_capacity, non\_null(:integer)  
    field :avg\_jobs\_per\_crew, :decimal  
    field :utilization\_rate, :decimal  
  end  
    
  @desc "Crew time off period"  
  object :crew\_time\_off do  
    field :id, non\_null(:id)  
    field :crew\_id, non\_null(:id)  
    field :start\_date, non\_null(:date)  
    field :end\_date, non\_null(:date)  
    field :reason, non\_null(:string)  
    field :approved, non\_null(:boolean)  
  end  
end

defmodule CrewManagement.GraphQL.Queries do  
  use Absinthe.Schema.Notation  
    
  object :crew\_queries do  
    @desc "Get all crews in a service area"  
    field :crews, list\_of(:crew) do  
      arg :service\_area, :service\_area  
      arg :active\_only, :boolean, default\_value: true  
        
      resolve fn args, \_info \-\>  
        service\_area \= if args.service\_area, do: to\_string(args.service\_area), else: nil  
          
        if service\_area do  
          crews \= CrewManagement.get\_crews\_by\_service\_area(service\_area)  
          {:ok, crews}  
        else  
          \# Get all crews  
          texas\_crews \= CrewManagement.get\_crews\_by\_service\_area("texas")  
          california\_crews \= CrewManagement.get\_crews\_by\_service\_area("california")  
          {:ok, texas\_crews \++ california\_crews}  
        end  
      end  
    end  
      
    @desc "Get specific crew by ID"  
    field :crew, :crew do  
      arg :id, non\_null(:id)  
        
      resolve fn args, \_info \-\>  
        \# Implementation would fetch crew by ID  
        {:error, "Not implemented"}  
      end  
    end  
      
    @desc "Get territory statistics"  
    field :territory\_stats, :territory\_stats do  
      arg :service\_area, non\_null(:service\_area)  
        
      resolve fn args, \_info \-\>  
        service\_area\_string \= to\_string(args.service\_area)  
        CrewManagement.get\_territory\_stats(service\_area\_string)  
      end  
    end  
      
    @desc "Check crew availability"  
    field :crew\_availability, :boolean do  
      arg :crew\_id, non\_null(:id)  
      arg :date, non\_null(:date)  
        
      resolve fn args, \_info \-\>  
        is\_available \= CrewManagement.is\_crew\_available?(args.crew\_id, args.date)  
        {:ok, is\_available}  
      end  
    end  
  end  
end

defmodule CrewManagement.GraphQL.Mutations do  
  use Absinthe.Schema.Notation  
    
  object :crew\_mutations do  
    @desc "Create new crew pair"  
    field :create\_crew\_pair, :crew do  
      arg :lead\_hcp\_id, non\_null(:string)  
      arg :assistant\_hcp\_id, non\_null(:string)  
      arg :crew\_name, non\_null(:string)  
      arg :home\_address, non\_null(:string)  
      arg :service\_area, non\_null(:service\_area)  
        
      resolve fn args, \_info \-\>  
        CrewManagement.create\_crew\_pair(  
          args.lead\_hcp\_id,  
          args.assistant\_hcp\_id,  
          args.crew\_name,  
          args.home\_address,  
          to\_string(args.service\_area)  
        )  
      end  
    end  
      
    @desc "Set crew time off"  
    field :set\_crew\_time\_off, :crew\_time\_off do  
      arg :crew\_id, non\_null(:id)  
      arg :start\_date, non\_null(:date)  
      arg :end\_date, non\_null(:date)  
      arg :reason, non\_null(:string)  
        
      resolve fn args, \_info \-\>  
        CrewManagement.set\_crew\_time\_off(  
          args.crew\_id,  
          args.start\_date,  
          args.end\_date,  
          args.reason  
        )  
      end  
    end  
      
    @desc "Update crew home address"  
    field :update\_crew\_home\_address, :crew do  
      arg :crew\_id, non\_null(:id)  
      arg :new\_address, non\_null(:string)  
        
      resolve fn args, \_info \-\>  
        CrewManagement.update\_crew\_home\_address(args.crew\_id, args.new\_address)  
      end  
    end  
  end  
end  
