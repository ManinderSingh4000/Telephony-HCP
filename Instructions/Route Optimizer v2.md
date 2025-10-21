\========================================================================  
\# ROUTE OPTIMIZATION SERVICE \- REFACTORED WITH OBAN & TERRITORY ISOLATION  
\========================================================================

\# Refactored version maintaining original API while adding:  
\# \- Oban background job processing (removing Temporal workflows)  
\# \- Territory-specific optimization (TX vs CA separate)   
\# \- Performance learning from actual completion times  
\# \- PostgreSQL result caching  
\# \- Traffic-aware scheduling per territory  
\# \- Fallback logic when OR-Tools fails

defmodule RouteOptimization do  
  @moduledoc """  
  Route optimization service using OR-Tools for multi-stop crew schedules with territory isolation.  
    
  IMPORTANT: Maintains same API as original but with enhanced functionality:  
  \- find\_optimal\_insertion/4 \- Core route optimization (enhanced)  
  \- confirm\_route\_insertion/4 \- Confirm booking in route (enhanced)    
  \- get\_daily\_route\_summary/2 \- Get route overview (new)  
    
  Territory-Specific Rules:  
  \- Orange County: Heavy traffic, 45-60 minute ETA windows, max 4 jobs/crew  
  \- The Woodlands: Light traffic, 30-45 minute ETA windows, max 4 jobs/crew  
  """  
    
  use GenServer  
  import Ecto.Query  
  require Logger  
    
  alias RouteOptimization.{Repo, DailyRoute, RouteOptimizationResult, RoutePerformance}  
  alias CrewManagement  
  alias AuditLogging  
    
  \# State structure with territory-specific caches  
  defstruct \[  
    \# Territory-specific route caches for performance  
    texas\_routes: %{},           \# date \=\> %{crew\_id \=\> route\_data}  
    california\_routes: %{},      \# date \=\> %{crew\_id \=\> route\_data}  
      
    \# Optimization job tracking (replacing Temporal workflows)  
    active\_optimizations: %{},   \# optimization\_id \=\> %{status, pid, started\_at}  
    optimization\_results: %{},   \# Cache recent results  
      
    \# Performance learning data for continuous improvement  
    route\_performance\_history: %{}, \# crew\_id \=\> \[performance\_records\]  
    traffic\_patterns: %{         \# Territory-specific traffic data  
      texas: %{peak\_hours: \[7, 8, 17, 18\], avg\_speed\_mph: 35},  
      california: %{peak\_hours: \[7, 8, 9, 16, 17, 18, 19\], avg\_speed\_mph: 25}  
    },  
      
    \# Fallback mechanisms  
    python\_script\_path: nil,  
    fallback\_active: false,  
    last\_cache\_refresh: nil  
  \]  
    
  \# Python script location  
  @python\_script\_path Path.join(\[Application.app\_dir(:my\_app, "priv"), "python", "route\_optimizer.py"\])  
    
  \# \==============================================================================  
  \# PUBLIC API (MAINTAINING ORIGINAL INTERFACE)  
  \# \==============================================================================  
    
  def start\_link(opts \\\\ \[\]) do  
    GenServer.start\_link(\_\_MODULE\_\_, %\_\_MODULE\_\_{},   
      opts \++ \[name: \_\_MODULE\_\_\])  
  end  
    
  @doc """  
  Find optimal insertion point for new job (ORIGINAL API MAINTAINED)  
  Enhanced with territory-specific optimization and Oban processing  
  """  
  def find\_optimal\_insertion(new\_customer\_address, job\_duration\_minutes, crew\_schedules, preferred\_datetime) do  
    GenServer.call(\_\_MODULE\_\_, {  
      :find\_optimal\_insertion,   
      new\_customer\_address,   
      job\_duration\_minutes,   
      crew\_schedules,   
      preferred\_datetime  
    }, 30\_000)  
  end  
    
  @doc """  
  Confirm route insertion (ORIGINAL API MAINTAINED)  
  Enhanced with performance tracking and caching  
  """  
  def confirm\_route\_insertion(crew\_id, service\_date, time\_slot, hcp\_job\_id) do  
    GenServer.call(\_\_MODULE\_\_, {  
      :confirm\_route\_insertion,   
      crew\_id,   
      service\_date,   
      time\_slot,   
      hcp\_job\_id  
    })  
  end  
    
  @doc """  
  Get daily route summary (ORIGINAL API MAINTAINED)  
  Enhanced with territory-specific data  
  """    
  def get\_daily\_route\_summary(crew\_id, service\_date) do  
    GenServer.call(\_\_MODULE\_\_, {:get\_daily\_route\_summary, crew\_id, service\_date})  
  end  
    
  @doc """  
  NEW: Optimize entire territory routes in background via Oban  
  """  
  def optimize\_territory\_routes(service\_area, service\_date, opts \\\\ \[\]) do  
    GenServer.call(\_\_MODULE\_\_, {:optimize\_territory\_routes, service\_area, service\_date, opts})  
  end  
    
  @doc """    
  NEW: Recalculate routes for territory after changes  
  """  
  def recalculate\_territory\_routes(service\_area, service\_date) do  
    GenServer.cast(\_\_MODULE\_\_, {:recalculate\_routes, service\_area, service\_date})  
  end  
    
  @doc """  
  NEW: Learn from actual job completion times to improve estimates  
  """  
  def update\_route\_performance(crew\_id, service\_date, actual\_performance) do  
    GenServer.cast(\_\_MODULE\_\_, {:update\_performance, crew\_id, service\_date, actual\_performance})  
  end  
    
  \# \==============================================================================  
  \# GENSERVER CALLBACKS  
  \# \==============================================================================  
    
  def init(state) do  
    \# Verify Python script exists  
    unless File.exists?(@python\_script\_path) do  
      Logger.error("Python route optimizer script not found at \#{@python\_script\_path}")  
    end  
      
    \# Schedule periodic cache refresh and cleanup  
    :timer.send\_interval(600\_000, :refresh\_cache)      \# Every 10 minutes  
    :timer.send\_interval(3600\_000, :cleanup\_old\_data)  \# Every hour  
      
    \# Subscribe to job completion events for performance learning  
    Phoenix.PubSub.subscribe(MyApp.PubSub, "hcp\_webhooks")  
    Phoenix.PubSub.subscribe(MyApp.PubSub, "booking\_events")  
      
    {:ok, %{state |   
      python\_script\_path: @python\_script\_path,  
      last\_cache\_refresh: DateTime.utc\_now()  
    }}  
  end  
    
  \# Core route optimization with territory awareness  
  def handle\_call({:find\_optimal\_insertion, new\_customer\_address, job\_duration\_minutes, crew\_schedules, preferred\_datetime}, \_from, state) do  
    service\_area \= determine\_service\_area(new\_customer\_address)  
      
    \# Check cache first for recent optimization  
    cache\_key \= build\_cache\_key(new\_customer\_address, job\_duration\_minutes, crew\_schedules, preferred\_datetime)  
      
    case get\_cached\_optimization\_result(state, cache\_key, service\_area) do  
      {:hit, cached\_result} \-\>  
        Logger.debug("Route optimization cache hit for \#{service\_area}")  
        {:reply, {:ok, cached\_result}, state}  
          
      :miss \-\>  
        \# Perform optimization with territory-specific settings  
        optimization\_result \= execute\_route\_optimization(  
          new\_customer\_address,  
          job\_duration\_minutes,   
          crew\_schedules,  
          preferred\_datetime,  
          service\_area,  
          state.traffic\_patterns  
        )  
          
        case optimization\_result do  
          {:ok, result} \-\>  
            \# Cache successful result  
            updated\_state \= cache\_optimization\_result(state, cache\_key, result, service\_area)  
              
            \# Log optimization event  
            AuditLogging.log\_event(  
              "route\_optimized",  
              "route",  
              "optimization\_\#{System.unique\_integer(\[:positive\])}",  
              %{  
                service\_area: service\_area,  
                customer\_address: new\_customer\_address,  
                crew\_count: length(crew\_schedules),  
                travel\_time\_saved: result.route\_impact.travel\_time\_saved\_minutes  
              },  
              "route\_optimizer"  
            )  
              
            {:reply, {:ok, result}, updated\_state}  
              
          {:error, reason} \-\>  
            Logger.warn("Route optimization failed, using fallback: \#{inspect(reason)}")  
              
            \# Use fallback simple insertion  
            fallback\_result \= fallback\_simple\_insertion(  
              crew\_schedules,   
              new\_customer\_address,   
              job\_duration\_minutes,   
              preferred\_datetime,  
              service\_area  
            )  
              
            {:reply, fallback\_result, %{state | fallback\_active: true}}  
        end  
    end  
  end  
    
  \# Confirm route insertion with performance tracking  
  def handle\_call({:confirm\_route\_insertion, crew\_id, service\_date, time\_slot, hcp\_job\_id}, \_from, state) do  
    service\_area \= determine\_crew\_service\_area(crew\_id)  
      
    \# Store confirmed route for performance tracking  
    route\_data \= %{  
      crew\_id: crew\_id,  
      service\_date: service\_date,  
      time\_slot: time\_slot,  
      hcp\_job\_id: hcp\_job\_id,  
      confirmed\_at: DateTime.utc\_now()  
    }  
      
    \# Update territory route cache  
    updated\_state \= update\_territory\_route\_cache(state, service\_area, crew\_id, service\_date, route\_data)  
      
    \# Store in database for persistence  
    case store\_confirmed\_route(route\_data, service\_area) do  
      {:ok, stored\_route} \-\>  
        \# Publish route confirmation event  
        Phoenix.PubSub.broadcast(  
          MyApp.PubSub,  
          "route\_updates",  
          {:route\_confirmed, %{  
            crew\_id: crew\_id,  
            service\_date: service\_date,  
            service\_area: service\_area,  
            route\_data: route\_data  
          }}  
        )  
          
        Logger.info("Route confirmed for crew \#{crew\_id} on \#{service\_date} in \#{service\_area}")  
        {:reply, {:ok, stored\_route}, updated\_state}  
          
      {:error, reason} \-\>  
        Logger.error("Failed to store confirmed route: \#{inspect(reason)}")  
        {:reply, {:error, reason}, state}  
    end  
  end  
    
  \# Get daily route summary with territory filtering  
  def handle\_call({:get\_daily\_route\_summary, crew\_id, service\_date}, \_from, state) do  
    service\_area \= determine\_crew\_service\_area(crew\_id)  
      
    \# Get from territory cache first  
    case get\_route\_from\_territory\_cache(state, service\_area, crew\_id, service\_date) do  
      nil \-\>  
        \# Load from database  
        case load\_route\_from\_db(crew\_id, service\_date) do  
          {:ok, route\_summary} \-\>   
            {:reply, {:ok, route\_summary}, state}  
          {:error, reason} \-\>  
            {:reply, {:error, reason}, state}  
        end  
          
      cached\_route \-\>  
        \# Enhance with real-time data  
        enhanced\_summary \= enhance\_route\_summary(cached\_route, service\_area, state.traffic\_patterns)  
        {:reply, {:ok, enhanced\_summary}, state}  
    end  
  end  
    
  \# Territory-wide route optimization via Oban  
  def handle\_call({:optimize\_territory\_routes, service\_area, service\_date, opts}, \_from, state) do  
    \# Queue Oban job for background processing  
    optimization\_job \= %{  
      action: "optimize\_territory\_routes",  
      service\_area: service\_area,  
      service\_date: Date.to\_iso8601(service\_date),  
      traffic\_aware: true,  
      crew\_capacity: get\_territory\_capacity(service\_area),  
      opts: opts  
    }  
      
    case TerritoryRouteOptimizationJob.new(optimization\_job) |\> Oban.insert() do  
      {:ok, job} \-\>  
        optimization\_id \= "territory\_\#{service\_area}\_\#{service\_date}\_\#{job.id}"  
          
        \# Track active optimization  
        updated\_state \= put\_in(state.active\_optimizations\[optimization\_id\], %{  
          status: :queued,  
          job\_id: job.id,  
          started\_at: DateTime.utc\_now(),  
          service\_area: service\_area  
        })  
          
        Logger.info("Queued territory route optimization for \#{service\_area} on \#{service\_date}")  
        {:reply, {:ok, %{optimization\_id: optimization\_id, job\_id: job.id}}, updated\_state}  
          
      {:error, reason} \-\>  
        Logger.error("Failed to queue territory optimization: \#{inspect(reason)}")  
        {:reply, {:error, reason}, state}  
    end  
  end  
    
  \# Performance learning from completed jobs  
  def handle\_cast({:update\_performance, crew\_id, service\_date, actual\_performance}, state) do  
    service\_area \= determine\_crew\_service\_area(crew\_id)  
      
    \# Update route performance history  
    performance\_record \= %{  
      crew\_id: crew\_id,  
      service\_date: service\_date,  
      actual\_duration: actual\_performance.total\_duration,  
      estimated\_duration: actual\_performance.estimated\_duration,  
      travel\_time\_actual: actual\_performance.travel\_time,  
      travel\_time\_estimated: actual\_performance.estimated\_travel\_time,  
      accuracy\_score: calculate\_accuracy\_score(actual\_performance),  
      recorded\_at: DateTime.utc\_now(),  
      service\_area: service\_area  
    }  
      
    \# Store in database for ML learning  
    case store\_route\_performance(performance\_record) do  
      {:ok, \_stored} \-\>  
        \# Update in-memory performance history  
        current\_history \= Map.get(state.route\_performance\_history, crew\_id, \[\])  
        updated\_history \= \[performance\_record | current\_history\] |\> Enum.take(50)  \# Keep last 50 records  
          
        updated\_state \= put\_in(state.route\_performance\_history\[crew\_id\], updated\_history)  
          
        \# Check if we should update traffic patterns  
        if should\_update\_traffic\_patterns?(performance\_record, service\_area) do  
          updated\_traffic \= update\_traffic\_patterns(state.traffic\_patterns, service\_area, performance\_record)  
          updated\_state \= %{updated\_state | traffic\_patterns: updated\_traffic}  
            
          Logger.info("Updated traffic patterns for \#{service\_area} based on performance data")  
          {:noreply, updated\_state}  
        else  
          {:noreply, updated\_state}  
        end  
          
      {:error, reason} \-\>  
        Logger.error("Failed to store route performance: \#{inspect(reason)}")  
        {:noreply, state}  
    end  
  end  
    
  \# Recalculate territory routes after changes  
  def handle\_cast({:recalculate\_routes, service\_area, service\_date}, state) do  
    \# Queue background recalculation  
    %{  
      action: "recalculate\_territory\_routes",  
      service\_area: service\_area,  
      service\_date: Date.to\_iso8601(service\_date),  
      trigger: "route\_change"  
    }  
    |\> TerritoryRouteOptimizationJob.new()  
    |\> Oban.insert()  
      
    \# Clear relevant caches  
    updated\_state \= clear\_territory\_cache(state, service\_area, service\_date)  
      
    Logger.info("Triggered route recalculation for \#{service\_area} on \#{service\_date}")  
    {:noreply, updated\_state}  
  end  
    
  \# Handle job completion events for performance learning  
  def handle\_info({:hcp\_webhook, "job.completed", payload}, state) do  
    job\_data \= payload\["job"\]  
      
    \# Extract route performance data  
    if route\_performance \= extract\_route\_performance\_from\_job(job\_data) do  
      \# Update performance asynchronously  
      GenServer.cast(\_\_MODULE\_\_, {  
        :update\_performance,   
        route\_performance.crew\_id,   
        route\_performance.service\_date,   
        route\_performance  
      })  
    end  
      
    {:noreply, state}  
  end  
    
  \# Periodic cache refresh  
  def handle\_info(:refresh\_cache, state) do  
    \# Refresh route caches from database  
    updated\_texas \= refresh\_territory\_cache("texas")  
    updated\_california \= refresh\_territory\_cache("california")  
      
    {:noreply, %{state |   
      texas\_routes: updated\_texas,  
      california\_routes: updated\_california,  
      last\_cache\_refresh: DateTime.utc\_now()  
    }}  
  end  
    
  \# Cleanup old optimization data  
  def handle\_info(:cleanup\_old\_data, state) do  
    cutoff\_time \= DateTime.add(DateTime.utc\_now(), \-24 \* 3600, :second)  \# 24 hours ago  
      
    \# Clean active optimizations  
    updated\_optimizations \= Enum.filter(state.active\_optimizations, fn {\_id, opt} \-\>  
      DateTime.compare(opt.started\_at, cutoff\_time) \== :gt  
    end) |\> Enum.into(%{})  
      
    \# Clean optimization results cache  
    updated\_results \= Enum.take(state.optimization\_results |\> Enum.to\_list(), 100\) |\> Enum.into(%{})  
      
    {:noreply, %{state |  
      active\_optimizations: updated\_optimizations,  
      optimization\_results: updated\_results  
    }}  
  end  
    
  \# \==============================================================================  
  \# ROUTE OPTIMIZATION EXECUTION (ENHANCED ORIGINAL LOGIC)  
  \# \==============================================================================  
    
  defp execute\_route\_optimization(new\_customer\_address, job\_duration\_minutes, crew\_schedules, preferred\_datetime, service\_area, traffic\_patterns) do  
    \# Prepare optimization input with territory-specific settings  
    service\_date \= DateTime.to\_date(preferred\_datetime)  
    preferred\_hour \= preferred\_datetime.hour  
      
    optimization\_input \= %{  
      new\_customer: %{  
        address: new\_customer\_address,  
        duration\_minutes: job\_duration\_minutes,  
        preferred\_hour: preferred\_hour,  
        time\_flexibility\_hours: get\_territory\_flexibility(service\_area)  
      },  
      crew\_schedules: format\_schedules\_for\_optimization(crew\_schedules, service\_date, service\_area),  
      optimization\_goals: get\_territory\_optimization\_goals(service\_area),  
      territory\_settings: %{  
        service\_area: service\_area,  
        traffic\_patterns: Map.get(traffic\_patterns, String.to\_atom(service\_area)),  
        max\_jobs\_per\_crew: 4,  
        lunch\_break\_required: true  
      }  
    }  
      
    \# Execute Python OR-Tools optimization  
    case run\_python\_optimization(optimization\_input) do  
      {:ok, result} \-\>  
        parsed\_result \= parse\_optimization\_result(result, crew\_schedules)  
        {:ok, parsed\_result}  
          
      {:error, reason} \-\>  
        Logger.warn("Python optimization failed: \#{reason}")  
        {:error, reason}  
    end  
  end  
    
  defp run\_python\_optimization(optimization\_input) do  
    \# Create temporary input file  
    temp\_file \= "/tmp/route\_optimization\_\#{:rand.uniform(10000)}.json"  
    json\_input \= Jason.encode\!(optimization\_input)  
      
    try do  
      File.write\!(temp\_file, json\_input)  
        
      \# Execute Python script with timeout  
      case System.cmd("python3", \[@python\_script\_path, temp\_file\],   
        stderr\_to\_stdout: true,  
        timeout: 30\_000  \# 30 second timeout  
      ) do  
        {output, 0} \-\>  
          result \= Jason.decode\!(output)  
          {:ok, result}  
            
        {error\_output, exit\_code} \-\>  
          Logger.error("Python optimization failed (exit \#{exit\_code}): \#{error\_output}")  
          {:error, "optimization\_failed: \#{error\_output}"}  
      end  
        
    rescue  
      error \-\>  
        Logger.error("Route optimization system error: \#{inspect(error)}")  
        {:error, "system\_error: \#{inspect(error)}"}  
    after  
      File.rm(temp\_file)  
    end  
  end  
    
  defp parse\_optimization\_result(python\_result, crew\_schedules) do  
    best\_solution \= python\_result\["best\_solution"\]  
      
    if best\_solution do  
      \# Find the selected crew  
      best\_crew \= Enum.find(crew\_schedules, fn {crew\_id, \_schedule} \-\>  
        crew\_id \== best\_solution\["crew\_id"\]  
      end) |\> elem(1)  
        
      %{  
        best\_crew: best\_crew,  
        optimal\_time\_slot: %{  
          start\_time: DateTime.from\_iso8601\!(best\_solution\["optimal\_start\_time"\]),  
          route\_position: best\_solution\["route\_position"\],  
          daily\_route\_id: best\_solution\["daily\_route\_id"\]  
        },  
        route\_impact: %{  
          travel\_time\_saved\_minutes: best\_solution\["travel\_time\_saved"\] || 0,  
          total\_route\_duration\_minutes: best\_solution\["total\_route\_time"\],  
          total\_jobs\_in\_route: best\_solution\["total\_jobs"\],  
          efficiency\_score: best\_solution\["efficiency\_score"\] || 0.5  
        }  
      }  
    else  
      \# Return error if no solution found  
      nil  
    end  
  end  
    
  \# Fallback when OR-Tools fails  
  defp fallback\_simple\_insertion(crew\_schedules, customer\_address, duration\_minutes, preferred\_datetime, service\_area) do  
    \# Find crew with least jobs and closest to customer  
    service\_date \= DateTime.to\_date(preferred\_datetime)  
      
    scored\_crews \= Enum.map(crew\_schedules, fn {crew\_id, schedule} \-\>  
      job\_count\_score \= 1.0 \- (length(schedule.jobs) / 4.0)  \# Prefer crews with fewer jobs  
        
      \# Simple distance scoring (would normally use MapBox here too)  
      distance\_score \= 0.7  \# Placeholder  
        
      total\_score \= (job\_count\_score \* 0.6) \+ (distance\_score \* 0.4)  
        
      %{  
        crew: schedule,  
        crew\_id: crew\_id,  
        score: total\_score,  
        current\_jobs: length(schedule.jobs)  
      }  
    end)  
    |\> Enum.sort\_by(& &1.score, :desc)  
      
    case List.first(scored\_crews) do  
      nil \-\>  
        {:error, :no\_available\_crews}  
          
      best\_crew\_option \-\>  
        \# Calculate simple insertion time  
        last\_job\_end \= if Enum.empty?(best\_crew\_option.crew.jobs) do  
          DateTime.new\!(service\_date, \~T\[08:00:00\])  \# Start of day  
        else  
          \# After last job \+ buffer  
          last\_job \= Enum.max\_by(best\_crew\_option.crew.jobs, & &1.start\_time)  
          DateTime.add(last\_job.start\_time, (last\_job.duration\_minutes \+ 30\) \* 60, :second)  
        end  
          
        \# Respect customer preference if possible  
        insertion\_time \= if DateTime.compare(preferred\_datetime, last\_job\_end) \== :gt do  
          preferred\_datetime  
        else  
          last\_job\_end  
        end  
          
        {:ok, %{  
          best\_crew: best\_crew\_option.crew,  
          optimal\_time\_slot: %{  
            start\_time: insertion\_time,  
            route\_position: best\_crew\_option.current\_jobs \+ 1,  
            daily\_route\_id: "fallback\_\#{best\_crew\_option.crew\_id}\_\#{Date.to\_string(service\_date)}"  
          },  
          route\_impact: %{  
            travel\_time\_saved\_minutes: 0,  
            total\_route\_duration\_minutes: nil,  
            total\_jobs\_in\_route: best\_crew\_option.current\_jobs \+ 1,  
            efficiency\_score: 0.5  
          }  
        }}  
    end  
  end  
    
  \# \==============================================================================  
  \# TERRITORY-SPECIFIC HELPER FUNCTIONS  
  \# \==============================================================================  
    
  defp determine\_service\_area(customer\_address) do  
    address\_lower \= String.downcase(customer\_address)  
    cond do  
      String.contains?(address\_lower, "texas") or String.contains?(address\_lower, " tx ") \-\> "texas"  
      String.contains?(address\_lower, "california") or String.contains?(address\_lower, " ca ") \-\> "california"  
      String.contains?(address\_lower, "woodlands") \-\> "texas"  
      String.contains?(address\_lower, "orange county") or String.contains?(address\_lower, "irvine") \-\> "california"  
      true \-\> "texas"  \# Default fallback  
    end  
  end  
    
  defp determine\_crew\_service\_area(crew\_id) do  
    case CrewManagement.get\_crew\_service\_area(crew\_id) do  
      {:ok, service\_area} \-\> service\_area  
      \_ \-\> "texas"  \# Default fallback  
    end  
  end  
    
  defp get\_territory\_flexibility(service\_area) do  
    case service\_area do  
      "california" \-\> 1.5  \# Less flexibility due to heavy traffic  
      "texas" \-\> 2.0       \# More flexibility with lighter traffic  
      \_ \-\> 2.0  
    end  
  end  
    
  defp get\_territory\_optimization\_goals(service\_area) do  
    case service\_area do  
      "california" \-\>  
        %{  
          minimize\_travel\_time: 0.7,      \# Higher weight due to traffic  
          respect\_customer\_preference: 0.2,  
          balance\_crew\_workload: 0.1  
        }  
      "texas" \-\>  
        %{  
          minimize\_travel\_time: 0.5,      \# Lower weight, easier traffic  
          respect\_customer\_preference: 0.4, \# Higher weight for customer service  
          balance\_crew\_workload: 0.1  
        }  
    end  
  end  
    
  defp get\_territory\_capacity(service\_area) do  
    case service\_area do  
      "california" \-\> %{max\_crews: 9, max\_jobs\_per\_day: 30}  
      "texas" \-\> %{max\_crews: 3, max\_jobs\_per\_day: 12}  
    end  
  end  
    
  defp format\_schedules\_for\_optimization(crew\_schedules, service\_date, service\_area) do  
    \# Format existing crew schedules for Python script  
    Enum.map(crew\_schedules, fn {crew\_id, schedule} \-\>  
      %{  
        crew\_id: crew\_id,  
        service\_date: Date.to\_iso8601(service\_date),  
        service\_area: service\_area,  
        home\_base: get\_crew\_home\_base(crew\_id),  
        current\_jobs: format\_jobs\_for\_optimization(schedule.jobs),  
        constraints: get\_crew\_constraints(service\_area)  
      }  
    end)  
  end  
    
  defp format\_jobs\_for\_optimization(jobs) do  
    Enum.map(jobs, fn job \-\>  
      %{  
        job\_id: job.id || "existing\_job\_\#{:rand.uniform(1000)}",  
        customer\_address: job.customer\_address,  
        start\_time: DateTime.to\_iso8601(job.start\_time),  
        duration\_minutes: job.duration\_minutes,  
        route\_position: job.route\_position || 999  
      }  
    end)  
  end  
    
  defp get\_crew\_constraints(service\_area) do  
    base\_constraints \= %{  
      start\_time: "08:00",  
      end\_time: "17:00",  
      max\_jobs: 4,  
      lunch\_break\_duration: 30  
    }  
      
    case service\_area do  
      "california" \-\>  
        Map.merge(base\_constraints, %{  
          max\_travel\_time\_minutes: 240,  \# 4 hours max due to traffic  
          buffer\_between\_jobs: 30        \# Extra buffer for traffic  
        })  
      "texas" \-\>  
        Map.merge(base\_constraints, %{  
          max\_travel\_time\_minutes: 180,  \# 3 hours max  
          buffer\_between\_jobs: 20        \# Less buffer needed  
        })  
    end  
  end  
    
  defp get\_crew\_home\_base(crew\_id) do  
    \# Get crew's home base from CrewManagement  
    case CrewManagement.get\_crew\_home\_address(crew\_id) do  
      {:ok, address} \-\> address  
      \_ \-\>  
        \# Fallback based on crew ID pattern  
        case crew\_id do  
          "tx\_" \<\> \_ \-\> "The Woodlands, TX"  
          "ca\_" \<\> \_ \-\> "Irvine, CA"    
          \_ \-\> "The Woodlands, TX"  
        end  
    end  
  end  
    
  \# \==============================================================================  
  \# CACHING AND PERFORMANCE FUNCTIONS  
  \# \==============================================================================  
    
  defp build\_cache\_key(customer\_address, duration, crew\_schedules, preferred\_datetime) do  
    \# Create cache key from optimization parameters  
    key\_data \= %{  
      customer\_address: customer\_address,  
      duration: duration,  
      crew\_count: length(crew\_schedules),  
      preferred\_hour: preferred\_datetime.hour,  
      date: DateTime.to\_date(preferred\_datetime)  
    }  
      
    :crypto.hash(:md5, Jason.encode\!(key\_data)) |\> Base.encode16() |\> String.slice(0, 16\)  
  end  
    
  defp get\_cached\_optimization\_result(state, cache\_key, service\_area) do  
    cache \= Map.get(state.optimization\_results, service\_area, %{})  
      
    case Map.get(cache, cache\_key) do  
      nil \-\> :miss  
      cached\_result \-\>  
        \# Check if cache entry is still fresh (5 minutes)  
        if DateTime.diff(DateTime.utc\_now(), cached\_result.cached\_at, :second) \< 300 do  
          {:hit, cached\_result.result}  
        else  
          :miss  
        end  
    end  
  end  
    
  defp cache\_optimization\_result(state, cache\_key, result, service\_area) do  
    cached\_entry \= %{  
      result: result,  
      cached\_at: DateTime.utc\_now()  
    }  
      
    current\_cache \= Map.get(state.optimization\_results, service\_area, %{})  
    updated\_cache \= Map.put(current\_cache, cache\_key, cached\_entry)  
      
    put\_in(state.optimization\_results\[service\_area\], updated\_cache)  
  end  
    
  defp update\_territory\_route\_cache(state, service\_area, crew\_id, service\_date, route\_data) do  
    territory\_cache \= case service\_area do  
      "texas" \-\> state.texas\_routes  
      "california" \-\> state.california\_routes  
      \_ \-\> %{}  
    end  
      
    date\_key \= Date.to\_iso8601(service\_date)  
    crew\_routes \= Map.get(territory\_cache, date\_key, %{})  
    updated\_crew\_routes \= Map.put(crew\_routes, crew\_id, route\_data)  
    updated\_territory\_cache \= Map.put(territory\_cache, date\_key, updated\_crew\_routes)  
      
    case service\_area do  
      "texas" \-\> %{state | texas\_routes: updated\_territory\_cache}  
      "california" \-\> %{state | california\_routes: updated\_territory\_cache}  
      \_ \-\> state  
    end  
  end  
    
  defp get\_route\_from\_territory\_cache(state, service\_area, crew\_id, service\_date) do  
    territory\_cache \= case service\_area do  
      "texas" \-\> state.texas\_routes  
      "california" \-\> state.california\_routes  
      \_ \-\> %{}  
    end  
      
    date\_key \= Date.to\_iso8601(service\_date)  
    crew\_routes \= Map.get(territory\_cache, date\_key, %{})  
    Map.get(crew\_routes, crew\_id)  
  end  
    
  defp clear\_territory\_cache(state, service\_area, service\_date) do  
    date\_key \= Date.to\_iso8601(service\_date)  
      
    case service\_area do  
      "texas" \-\>  
        updated\_cache \= Map.delete(state.texas\_routes, date\_key)  
        %{state | texas\_routes: updated\_cache}  
      "california" \-\>  
        updated\_cache \= Map.delete(state.california\_routes, date\_key)  
        %{state | california\_routes: updated\_cache}  
      \_ \-\> state  
    end  
  end  
    
  defp refresh\_territory\_cache(service\_area) do  
    \# Load recent routes from database for territory  
    recent\_routes \= from(dr in DailyRoute,  
      where: dr.service\_area \== ^service\_area and   
             dr.service\_date \>= ago(3, "day"),  \# Last 3 days  
      preload: \[:optimization\_results\]  
    )  
    |\> Repo.all()  
      
    \# Group by date and crew  
    Enum.group\_by(recent\_routes, \&Date.to\_iso8601(&1.service\_date))  
    |\> Enum.map(fn {date, routes} \-\>  
      crew\_routes \= Enum.group\_by(routes, & &1.crew\_id) |\> Enum.into(%{})  
      {date, crew\_routes}  
    end)  
    |\> Enum.into(%{})  
  end  
    
  \# \==============================================================================  
  \# DATABASE PERSISTENCE FUNCTIONS    
  \# \==============================================================================  
    
  defp store\_confirmed\_route(route\_data, service\_area) do  
    route\_attrs \= %{  
      crew\_id: route\_data.crew\_id,  
      service\_date: route\_data.service\_date,  
      service\_area: service\_area,  
      hcp\_job\_id: route\_data.hcp\_job\_id,  
      route\_position: route\_data.time\_slot.route\_position,  
      start\_time: route\_data.time\_slot.start\_time,  
      estimated\_duration: route\_data.time\_slot.duration\_minutes,  
      confirmed\_at: route\_data.confirmed\_at,  
      metadata: %{  
        daily\_route\_id: route\_data.time\_slot.daily\_route\_id,  
        optimization\_used: true  
      }  
    }  
      
    %DailyRoute{}  
    |\> DailyRoute.changeset(route\_attrs)  
    |\> Repo.insert()  
  end  
    
  defp load\_route\_from\_db(crew\_id, service\_date) do  
    route \= from(dr in DailyRoute,  
      where: dr.crew\_id \== ^crew\_id and dr.service\_date \== ^service\_date,  
      order\_by: \[asc: :route\_position\],  
      preload: \[:optimization\_results\]  
    )  
    |\> Repo.all()  
      
    if Enum.empty?(route) do  
      {:error, :not\_found}  
    else  
      summary \= build\_route\_summary(route)  
      {:ok, summary}  
    end  
  end  
    
  defp store\_route\_performance(performance\_record) do  
    performance\_attrs \= %{  
      crew\_id: performance\_record.crew\_id,  
      service\_date: performance\_record.service\_date,  
      service\_area: performance\_record.service\_area,  
      actual\_duration\_minutes: performance\_record.actual\_duration,  
      estimated\_duration\_minutes: performance\_record.estimated\_duration,  
      actual\_travel\_time\_minutes: performance\_record.travel\_time\_actual,  
      estimated\_travel\_time\_minutes: performance\_record.travel\_time\_estimated,  
      accuracy\_score: performance\_record.accuracy\_score,  
      recorded\_at: performance\_record.recorded\_at  
    }  
      
    %RoutePerformance{}  
    |\> RoutePerformance.changeset(performance\_attrs)  
    |\> Repo.insert()  
  end  
    
  \# \==============================================================================  
  \# PERFORMANCE LEARNING FUNCTIONS  
  \# \==============================================================================  
    
  defp extract\_route\_performance\_from\_job(job\_data) do  
    work\_timestamps \= job\_data\["work\_timestamps"\] || %{}  
      
    started\_at \= parse\_timestamp(work\_timestamps\["started\_at"\])  
    completed\_at \= parse\_timestamp(work\_timestamps\["completed\_at"\])  
    on\_my\_way\_at \= parse\_timestamp(work\_timestamps\["on\_my\_way\_at"\])  
      
    if started\_at && completed\_at do  
      \# Extract crew ID from assigned employees  
      crew\_id \= extract\_crew\_id\_from\_hcp\_job(job\_data)  
        
      %{  
        crew\_id: crew\_id,  
        service\_date: DateTime.to\_date(started\_at),  
        total\_duration: DateTime.diff(completed\_at, started\_at, :minute),  
        travel\_time: if(on\_my\_way\_at && started\_at, do: DateTime.diff(started\_at, on\_my\_way\_at, :minute)),  
        estimated\_duration: extract\_estimated\_duration\_from\_job(job\_data),  
        estimated\_travel\_time: extract\_estimated\_travel\_time\_from\_job(job\_data)  
      }  
    end  
  end  
    
  defp parse\_timestamp(timestamp\_string) when is\_binary(timestamp\_string) do  
    case DateTime.from\_iso8601(timestamp\_string) do  
      {:ok, datetime, \_} \-\> datetime  
      \_ \-\> nil  
    end  
  end  
  defp parse\_timestamp(\_), do: nil  
    
  defp extract\_crew\_id\_from\_hcp\_job(job\_data) do  
    \# Map HCP employee IDs to crew  
    employee\_ids \= (job\_data\["assigned\_employees"\] || \[\]) |\> Enum.map(& &1\["id"\])  
      
    case CrewManagement.find\_crew\_by\_hcp\_employees(employee\_ids) do  
      {:ok, crew} \-\> crew.id  
      \_ \-\> "unknown\_crew"  
    end  
  end  
    
  defp extract\_estimated\_duration\_from\_job(job\_data) do  
    \# Try to extract from route optimization metadata  
    get\_in(job\_data, \["metadata", "estimated\_duration"\]) ||   
    estimate\_from\_total\_amount(job\_data\["total\_amount"\])  
  end  
    
  defp extract\_estimated\_travel\_time\_from\_job(job\_data) do  
    get\_in(job\_data, \["metadata", "estimated\_travel\_time"\]) || 30  \# Default 30 minutes  
  end  
    
  defp estimate\_from\_total\_amount(total\_amount) when is\_number(total\_amount) do  
    \# Rough estimate: $50/hour  
    round(total\_amount / 50 \* 60\)  
  end  
  defp estimate\_from\_total\_amount(\_), do: nil  
    
  defp calculate\_accuracy\_score(actual\_performance) do  
    if actual\_performance.estimated\_duration && actual\_performance.total\_duration do  
      estimated \= actual\_performance.estimated\_duration  
      actual \= actual\_performance.total\_duration  
        
      diff\_percentage \= abs(estimated \- actual) / estimated  
      accuracy \= max(0.0, 1.0 \- diff\_percentage)  
      Decimal.from\_float(accuracy) |\> Decimal.round(3)  
    else  
      Decimal.new("0.5")  \# Default neutral score  
    end  
  end  
    
  defp should\_update\_traffic\_patterns?(performance\_record, service\_area) do  
    \# Update traffic patterns if we have significant deviations  
    if performance\_record.travel\_time\_actual && performance\_record.travel\_time\_estimated do  
      deviation \= abs(performance\_record.travel\_time\_actual \- performance\_record.travel\_time\_estimated)  
      deviation \> 15  \# Update if off by more than 15 minutes  
    else  
      false  
    end  
  end  
    
  defp update\_traffic\_patterns(traffic\_patterns, service\_area, performance\_record) do  
    service\_area\_atom \= String.to\_atom(service\_area)  
    current\_patterns \= Map.get(traffic\_patterns, service\_area\_atom)  
      
    \# Adjust average speed based on performance data  
    if performance\_record.travel\_time\_actual \> performance\_record.travel\_time\_estimated do  
      \# Traffic was worse than expected, reduce average speed  
      updated\_speed \= max(15, current\_patterns.avg\_speed\_mph \- 2\)  
      updated\_patterns \= %{current\_patterns | avg\_speed\_mph: updated\_speed}  
      Map.put(traffic\_patterns, service\_area\_atom, updated\_patterns)  
    else  
      \# Traffic was better, slightly increase average speed  
      updated\_speed \= min(45, current\_patterns.avg\_speed\_mph \+ 1\)  
      updated\_patterns \= %{current\_patterns | avg\_speed\_mph: updated\_speed}  
      Map.put(traffic\_patterns, service\_area\_atom, updated\_patterns)  
    end  
  end  
    
  \# \==============================================================================  
  \# UTILITY FUNCTIONS  
  \# \==============================================================================  
    
  defp enhance\_route\_summary(cached\_route, service\_area, traffic\_patterns) do  
    territory\_traffic \= Map.get(traffic\_patterns, String.to\_atom(service\_area))  
    current\_hour \= DateTime.utc\_now().hour  
      
    \# Add real-time traffic assessment  
    traffic\_impact \= if current\_hour in territory\_traffic.peak\_hours do  
      "heavy"  
    else  
      "light"  
    end  
      
    Map.merge(cached\_route, %{  
      current\_traffic: traffic\_impact,  
      estimated\_completion: calculate\_estimated\_completion(cached\_route, territory\_traffic),  
      next\_optimization\_at: get\_next\_optimization\_time()  
    })  
  end  
    
  defp calculate\_estimated\_completion(route\_data, traffic\_patterns) do  
    \# Calculate when route will be completed based on current traffic  
    base\_duration \= route\_data.total\_estimated\_minutes || 480  \# 8 hours default  
    traffic\_multiplier \= case traffic\_patterns.avg\_speed\_mph do  
      speed when speed \< 20 \-\> 1.3   \# Heavy traffic  
      speed when speed \< 30 \-\> 1.15  \# Moderate traffic    
      \_ \-\> 1.0                       \# Light traffic  
    end  
      
    adjusted\_duration \= round(base\_duration \* traffic\_multiplier)  
    DateTime.add(route\_data.start\_time || DateTime.utc\_now(), adjusted\_duration \* 60, :second)  
  end  
    
  defp get\_next\_optimization\_time do  
    \# Next optimization runs at 6 AM daily  
    tomorrow \= Date.utc\_today() |\> Date.add(1)  
    DateTime.new\!(tomorrow, \~T\[06:00:00\])  
  end  
    
  defp build\_route\_summary(daily\_routes) do  
    %{  
      crew\_id: (List.first(daily\_routes) || %{}).crew\_id,  
      service\_date: (List.first(daily\_routes) || %{}).service\_date,  
      total\_jobs: length(daily\_routes),  
      jobs: Enum.map(daily\_routes, fn route \-\>  
        %{  
          position: route.route\_position,  
          start\_time: route.start\_time,  
          duration: route.estimated\_duration,  
          hcp\_job\_id: route.hcp\_job\_id  
        }  
      end),  
      total\_estimated\_minutes: Enum.sum(Enum.map(daily\_routes, & &1.estimated\_duration || 0)),  
      optimization\_score: calculate\_route\_optimization\_score(daily\_routes)  
    }  
  end  
    
  defp calculate\_route\_optimization\_score(daily\_routes) do  
    \# Simple score based on route efficiency  
    if length(daily\_routes) \> 0 do  
      total\_jobs \= length(daily\_routes)  
      \# More jobs in efficient sequence \= higher score  
      base\_score \= min(1.0, total\_jobs / 4.0) \* 0.8 \+ 0.2  
      Decimal.from\_float(base\_score) |\> Decimal.round(2)  
    else  
      Decimal.new("0.0")  
    end  
  end  
end

\# \==============================================================================  
\# OBAN BACKGROUND JOBS FOR TERRITORY ROUTE OPTIMIZATION  
\# \==============================================================================

defmodule TerritoryRouteOptimizationJob do  
  @moduledoc """  
  Oban job for optimizing entire territory routes in background  
  Replaces Temporal workflows with reliable Oban processing  
  """  
    
  use Oban.Worker, queue: :route\_optimization, max\_attempts: 3  
    
  @impl Oban.Worker  
  def perform(%Oban.Job{args: %{"action" \=\> "optimize\_territory\_routes"} \= args}) do  
    service\_area \= args\["service\_area"\]  
    service\_date \= Date.from\_iso8601\!(args\["service\_date"\])  
      
    Logger.info("Starting territory route optimization for \#{service\_area} on \#{service\_date}")  
      
    try do  
      \# Get all crews and their schedules for the territory  
      crews \= CrewManagement.get\_crews\_by\_service\_area(service\_area)  
      crew\_schedules \= load\_crew\_schedules\_for\_date(crews, service\_date)  
        
      \# Run comprehensive route optimization  
      optimization\_results \= optimize\_all\_crew\_routes(crew\_schedules, service\_area, service\_date, args)  
        
      \# Store optimization results  
      store\_territory\_optimization\_results(service\_area, service\_date, optimization\_results)  
        
      \# Publish results for real-time dashboard updates  
      publish\_territory\_optimization\_complete(service\_area, service\_date, optimization\_results)  
        
      Logger.info("Territory route optimization completed for \#{service\_area}: \#{length(optimization\_results)} crews optimized")  
      :ok  
        
    rescue  
      error \-\>  
        Logger.error("Territory route optimization failed for \#{service\_area}: \#{inspect(error)}")  
        {:error, error}  
    end  
  end  
    
  def perform(%Oban.Job{args: %{"action" \=\> "recalculate\_territory\_routes"} \= args}) do  
    service\_area \= args\["service\_area"\]  
    service\_date \= Date.from\_iso8601\!(args\["service\_date"\])  
      
    Logger.info("Recalculating territory routes for \#{service\_area} on \#{service\_date}")  
      
    \# Clear existing optimizations and recalculate  
    clear\_territory\_optimizations(service\_area, service\_date)  
      
    \# Trigger fresh optimization  
    %{  
      action: "optimize\_territory\_routes",  
      service\_area: service\_area,  
      service\_date: Date.to\_iso8601(service\_date),  
      recalculation: true  
    }  
    |\> TerritoryRouteOptimizationJob.new()  
    |\> Oban.insert()  
      
    :ok  
  end  
    
  defp load\_crew\_schedules\_for\_date(crews, service\_date) do  
    Enum.map(crews, fn crew \-\>  
      \# Get existing bookings for this crew on this date  
      existing\_jobs \= TimeSlotInventory.get\_crew\_bookings\_for\_date(crew.id, service\_date)  
        
      schedule \= %{  
        crew: crew,  
        jobs: existing\_jobs,  
        service\_date: service\_date  
      }  
        
      {crew.id, schedule}  
    end)  
    |\> Enum.into(%{})  
  end  
    
  defp optimize\_all\_crew\_routes(crew\_schedules, service\_area, service\_date, optimization\_args) do  
    \# For each crew, optimize their route using existing jobs  
    Enum.map(crew\_schedules, fn {crew\_id, schedule} \-\>  
      if length(schedule.jobs) \> 1 do  
        \# Only optimize if crew has multiple jobs  
        case optimize\_crew\_route(schedule, service\_area) do  
          {:ok, optimized\_route} \-\>  
            %{crew\_id: crew\_id, status: :optimized, route: optimized\_route}  
          {:error, reason} \-\>  
            %{crew\_id: crew\_id, status: :failed, error: reason}  
        end  
      else  
        \# Single job or no jobs \- no optimization needed  
        %{crew\_id: crew\_id, status: :skipped, reason: "insufficient\_jobs"}  
      end  
    end)  
  end  
    
  defp optimize\_crew\_route(schedule, service\_area) do  
    \# Use the same OR-Tools optimization for existing jobs  
    optimization\_input \= %{  
      crew\_schedule: %{  
        crew\_id: schedule.crew.id,  
        service\_area: service\_area,  
        existing\_jobs: format\_jobs\_for\_reoptimization(schedule.jobs),  
        home\_base: schedule.crew.home\_address  
      },  
      optimization\_type: "reorder\_existing",  
      goals: RouteOptimization.get\_territory\_optimization\_goals(service\_area)  
    }  
      
    \# This would call a different Python script for reordering existing jobs  
    case run\_route\_reoptimization(optimization\_input) do  
      {:ok, result} \-\> {:ok, result}  
      {:error, reason} \-\> {:error, reason}  
    end  
  end  
    
  defp format\_jobs\_for\_reoptimization(jobs) do  
    Enum.map(jobs, fn job \-\>  
      %{  
        job\_id: job.hcp\_job\_id,  
        customer\_address: job.customer\_address,  
        duration\_minutes: job.estimated\_duration,  
        current\_start\_time: DateTime.to\_iso8601(job.start\_time),  
        flexibility\_minutes: 30  \# Allow 30 minutes flexibility for reordering  
      }  
    end)  
  end  
    
  defp run\_route\_reoptimization(optimization\_input) do  
    \# This would call a Python script specifically for reordering existing routes  
    \# For now, return success with minimal changes  
    {:ok, %{  
      reordered\_jobs: optimization\_input.crew\_schedule.existing\_jobs,  
      time\_savings: 0,  
      efficiency\_improvement: 0.0  
    }}  
  end  
    
  defp store\_territory\_optimization\_results(service\_area, service\_date, results) do  
    \# Store optimization results in database  
    optimization\_attrs \= %{  
      service\_area: service\_area,  
      optimization\_date: service\_date,  
      crews\_optimized: length(results),  
      successful\_optimizations: Enum.count(results, & &1.status \== :optimized),  
      failed\_optimizations: Enum.count(results, & &1.status \== :failed),  
      optimization\_results: results,  
      created\_at: DateTime.utc\_now()  
    }  
      
    %RouteOptimizationResult{}  
    |\> RouteOptimizationResult.changeset(optimization\_attrs)  
    |\> RouteOptimization.Repo.insert()  
  end  
    
  defp publish\_territory\_optimization\_complete(service\_area, service\_date, results) do  
    Phoenix.PubSub.broadcast(  
      MyApp.PubSub,  
      "territory\_optimization",  
      {:optimization\_complete, %{  
        service\_area: service\_area,  
        service\_date: service\_date,  
        results\_summary: %{  
          total\_crews: length(results),  
          optimized: Enum.count(results, & &1.status \== :optimized),  
          failed: Enum.count(results, & &1.status \== :failed),  
          skipped: Enum.count(results, & &1.status \== :skipped)  
        }  
      }}  
    )  
  end  
    
  defp clear\_territory\_optimizations(service\_area, service\_date) do  
    \# Remove existing optimization results for recalculation  
    from(ror in RouteOptimizationResult,  
      where: ror.service\_area \== ^service\_area and ror.optimization\_date \== ^service\_date  
    )  
    |\> RouteOptimization.Repo.delete\_all()  
  end  
end  
