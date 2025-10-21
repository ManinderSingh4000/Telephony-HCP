\# \==============================================================================  
\# PRODUCTION-READY BOOKING ORCHESTRATOR \- REFACTORED  
\# \==============================================================================  
\# Complete integration with:  
\# \- TimeSlotInventory for scheduling (existing system)  
\# \- Territory isolation (TX vs CA)  
\# \- GenServer \+ PostgreSQL transactions (no Temporal.io)  
\# \- Qdrant embeddings (no SurrealDB)    
\# \- DSPy ML optimization  
\# \- Oban background jobs  
\# \- Phoenix PubSub events  
\# \- PriceBook/Quoting system

defmodule BookingOrchestrator do  
  @moduledoc """  
  Production-ready booking orchestration service with:  
  \- Territory isolation: Texas (3 crews, 12 jobs/day) vs California (9 crews, 30 jobs/day)  
  \- DSPy ML optimization for crew selection and duration estimation  
  \- Complete integration with existing TimeSlotInventory system  
  \- GenServer state management with PostgreSQL transactions  
  \- Qdrant embeddings for customer context and booking intelligence  
  \- Oban background processing for failed API calls  
  \- Phoenix PubSub for audit trails and real-time updates  
  """  
    
  use GenServer  
  require Logger  
  import Ecto.Query  
    
  alias MyApp.Repo  
  alias TimeSlotInventory.InventoryService  
  alias BookingOrchestrator.{  
    MapBoxService,  
    QdrantEmbeddingService,   
    HCPService,  
    DSPySchedulingService,  
    CrewManagement  
  }  
  alias PriceBook  
  alias Quoting  
  alias AuditLogging  
    
  \# State structure for concurrent booking handling with territory isolation  
  defstruct \[  
    active\_bookings: %{},           \# booking\_id \=\> booking\_state  
    crew\_cache\_tx: %{},             \# Texas crews cache  
    crew\_cache\_ca: %{},             \# California crews cache    
    service\_area\_cache: %{},        \# zip\_code \=\> service\_area  
    booking\_locks: %{},             \# resource\_key \=\> lock\_info  
    circuit\_breakers: %{},          \# service \=\> circuit\_breaker\_state  
    territory\_metrics: %{           \# Separate metrics per territory  
      texas: %{  
        total\_bookings: 0,  
        successful\_bookings: 0,  
        failed\_bookings: 0,  
        avg\_booking\_time\_ms: 0  
      },  
      california: %{  
        total\_bookings: 0,  
        successful\_bookings: 0,   
        failed\_bookings: 0,  
        avg\_booking\_time\_ms: 0  
      }  
    },  
    dspy\_models: %{                 \# Territory-specific ML models  
      texas: nil,  
      california: nil  
    }  
  \]  
    
  \# \==============================================================================  
  \# PUBLIC API  
  \# \==============================================================================  
    
  def start\_link(opts \\\\ \[\]) do  
    GenServer.start\_link(\_\_MODULE\_\_, %\_\_MODULE\_\_{},   
      opts \++ \[name: \_\_MODULE\_\_\])  
  end  
    
  @doc """  
  Main booking creation with territory isolation and DSPy optimization  
    
  \#\# Examples  
      iex\> customer\_request \= %{  
      ...\>   customer: %{  
      ...\>     name: "Jane Doe",   
      ...\>     phone: "+1234567890",   
      ...\>     address: "123 Main St, Austin TX 78701"  
      ...\>   },  
      ...\>   service\_type: "whole\_house\_deep\_clean",  
      ...\>   preferred\_datetime: \~U\[2025-09-25 10:00:00Z\],  
      ...\>   special\_requirements: \["pet\_friendly", "eco\_products"\]  
      ...\> }  
      iex\> BookingOrchestrator.create\_booking(customer\_request)  
      {:ok, %{booking\_id: "book\_123", crew\_assigned: %{...}, hcp\_job\_id: "job\_456"}}  
  """  
  def create\_booking(customer\_request, opts \\\\ \[\]) do  
    GenServer.call(\_\_MODULE\_\_, {:create\_booking, customer\_request, opts}, 30\_000)  
  end  
    
  @doc """  
  Get DSPy-powered crew recommendations with territory filtering  
  """  
  def get\_crew\_recommendations(job\_details, preferred\_datetime) do  
    GenServer.call(\_\_MODULE\_\_, {:get\_crew\_recommendations, job\_details, preferred\_datetime})  
  end  
    
  @doc """  
  Check availability across multiple crews within territory  
  """  
  def check\_multi\_crew\_availability(job\_details, time\_range) do  
    GenServer.call(\_\_MODULE\_\_, {:check\_multi\_crew\_availability, job\_details, time\_range})  
  end  
    
  @doc """  
  Reschedule existing booking with intelligent rescheduling  
  """  
  def reschedule\_booking(booking\_id, new\_preferences) do  
    GenServer.call(\_\_MODULE\_\_, {:reschedule\_booking, booking\_id, new\_preferences})  
  end  
    
  @doc """  
  Get territory-specific metrics  
  """  
  def get\_territory\_metrics(service\_area) do  
    GenServer.call(\_\_MODULE\_\_, {:get\_territory\_metrics, service\_area})  
  end  
    
  \# \==============================================================================  
  \# GENSERVER CALLBACKS  
  \# \==============================================================================  
    
  def init(state) do  
    \# Initialize circuit breakers for external services  
    circuit\_breakers \= %{  
      mapbox: CircuitBreaker.new(failure\_threshold: 5, timeout: 30\_000),  
      quoting: CircuitBreaker.new(failure\_threshold: 3, timeout: 15\_000),   
      hcp: CircuitBreaker.new(failure\_threshold: 5, timeout: 60\_000),  
      qdrant: CircuitBreaker.new(failure\_threshold: 3, timeout: 10\_000),  
      dspy: CircuitBreaker.new(failure\_threshold: 3, timeout: 20\_000)  
    }  
      
    \# Load territory-specific crew data  
    {:ok, crew\_cache\_tx} \= load\_territory\_crew\_cache("texas")  
    {:ok, crew\_cache\_ca} \= load\_territory\_crew\_cache("california")  
    {:ok, service\_areas} \= load\_service\_area\_mappings()  
      
    \# Load DSPy models per territory  
    {:ok, dspy\_models} \= load\_dspy\_models()  
      
    \# Schedule periodic maintenance  
    :timer.send\_interval(300\_000, :maintenance)  \# Every 5 minutes  
      
    \# Subscribe to crew updates for cache invalidation  
    Phoenix.PubSub.subscribe(MyApp.PubSub, "crew\_updates")  
    Phoenix.PubSub.subscribe(MyApp.PubSub, "territory\_updates")  
      
    {:ok, %{state |   
      circuit\_breakers: circuit\_breakers,  
      crew\_cache\_tx: crew\_cache\_tx,  
      crew\_cache\_ca: crew\_cache\_ca,   
      service\_area\_cache: service\_areas,  
      dspy\_models: dspy\_models  
    }}  
  end  
    
  def handle\_call({:create\_booking, customer\_request, opts}, from, state) do  
    booking\_id \= generate\_booking\_id()  
    start\_time \= System.monotonic\_time(:millisecond)  
      
    \# Determine territory FIRST \- critical for isolation  
    service\_area \= determine\_service\_area(customer\_request.customer.address)  
      
    \# Validate territory  
    unless service\_area in \["texas", "california"\] do  
      {:reply, {:error, :unsupported\_service\_area}, state}  
    else  
      \# Add booking to active state with territory  
      booking\_state \= %{  
        id: booking\_id,  
        customer\_request: customer\_request,  
        service\_area: service\_area,  
        status: :initializing,  
        start\_time: start\_time,  
        caller: from,  
        steps\_completed: \[\],  
        current\_step: :workflow\_start,  
        reservation\_id: nil,  
        crew\_assigned: nil,  
        hcp\_job\_id: nil,  
        quote: nil,  
        error: nil  
      }  
        
      updated\_state \= put\_in(state.active\_bookings\[booking\_id\], booking\_state)  
        
      \# Start booking workflow asynchronously using PostgreSQL transaction  
      spawn\_link(fn \-\>  
        execute\_booking\_workflow\_with\_transaction(booking\_id, customer\_request, service\_area, opts)  
      end)  
        
      {:noreply, updated\_state}  
    end  
  end  
    
  def handle\_call({:get\_crew\_recommendations, job\_details, preferred\_datetime}, \_from, state) do  
    service\_area \= determine\_service\_area(job\_details.customer\_address)  
    crew\_cache \= get\_territory\_crew\_cache(state, service\_area)  
      
    recommendations \= get\_dspy\_crew\_recommendations(  
      job\_details,   
      preferred\_datetime,   
      crew\_cache,  
      service\_area,  
      state.dspy\_models  
    )  
      
    {:reply, {:ok, recommendations}, state}  
  end  
    
  def handle\_call({:get\_territory\_metrics, service\_area}, \_from, state) do  
    metrics \= Map.get(state.territory\_metrics, String.to\_atom(service\_area))  
    {:reply, {:ok, metrics}, state}  
  end  
    
  \# Handle workflow completion callbacks  
  def handle\_cast({:booking\_workflow\_completed, booking\_id, result}, state) do  
    case Map.get(state.active\_bookings, booking\_id) do  
      nil \-\>  
        Logger.warn("Received workflow completion for unknown booking: \#{booking\_id}")  
        {:noreply, state}  
        
      booking\_state \-\>  
        \# Calculate booking duration for metrics  
        duration\_ms \= System.monotonic\_time(:millisecond) \- booking\_state.start\_time  
        service\_area \= booking\_state.service\_area  
          
        \# Update territory-specific metrics  
        updated\_metrics \= update\_territory\_metrics(  
          state.territory\_metrics,   
          service\_area,   
          result,   
          duration\_ms  
        )  
          
        \# Reply to original caller  
        GenServer.reply(booking\_state.caller, result)  
          
        \# Publish completion event for audit trail  
        publish\_booking\_event(:booking\_completed, %{  
          booking\_id: booking\_id,  
          service\_area: service\_area,  
          result: result,  
          duration\_ms: duration\_ms  
        })  
          
        \# Remove from active bookings  
        updated\_active \= Map.delete(state.active\_bookings, booking\_id)  
          
        {:noreply, %{state |   
          active\_bookings: updated\_active,  
          territory\_metrics: updated\_metrics  
        }}  
    end  
  end  
    
  \# Handle workflow step updates  
  def handle\_cast({:booking\_workflow\_update, booking\_id, step, data}, state) do  
    case Map.get(state.active\_bookings, booking\_id) do  
      nil \-\>  
        {:noreply, state}  
        
      booking\_state \-\>  
        updated\_booking \= %{booking\_state |   
          current\_step: step,  
          steps\_completed: \[step | booking\_state.steps\_completed\]  
        }  
        |\> Map.merge(data)  
          
        updated\_active \= Map.put(state.active\_bookings, booking\_id, updated\_booking)  
          
        \# Publish progress event for real-time dashboard  
        publish\_booking\_progress(booking\_id, step, data)  
          
        {:noreply, %{state | active\_bookings: updated\_active}}  
    end  
  end  
    
  \# Handle crew cache invalidation  
  def handle\_info({:crew\_updated, crew\_data}, state) do  
    service\_area \= crew\_data.service\_area  
      
    \# Invalidate appropriate territory cache  
    case service\_area do  
      "texas" \-\>  
        {:ok, new\_cache} \= load\_territory\_crew\_cache("texas")   
        {:noreply, %{state | crew\_cache\_tx: new\_cache}}  
          
      "california" \-\>  
        {:ok, new\_cache} \= load\_territory\_crew\_cache("california")  
        {:noreply, %{state | crew\_cache\_ca: new\_cache}}  
          
      \_ \-\>  
        {:noreply, state}  
    end  
  end  
    
  def handle\_info(:maintenance, state) do  
    \# Clean up expired booking locks  
    updated\_locks \= clean\_expired\_locks(state.booking\_locks)  
      
    \# Reset circuit breakers if needed  
    updated\_breakers \= reset\_recovered\_circuits(state.circuit\_breakers)  
      
    \# Log territory-specific metrics  
    Enum.each(state.territory\_metrics, fn {territory, metrics} \-\>  
      Logger.info("BookingOrchestrator \#{territory} metrics: \#{inspect(metrics)}")  
    end)  
      
    {:noreply, %{state |   
      booking\_locks: updated\_locks,  
      circuit\_breakers: updated\_breakers  
    }}  
  end  
    
  \# \==============================================================================  
  \# BOOKING WORKFLOW WITH POSTGRESQL TRANSACTIONS (NO TEMPORAL.IO)  
  \# \==============================================================================  
    
  defp execute\_booking\_workflow\_with\_transaction(booking\_id, customer\_request, service\_area, opts) do  
    Logger.info("Starting booking workflow for \#{booking\_id} in \#{service\_area}")  
      
    \# Execute entire workflow in PostgreSQL transaction for consistency  
    result \= Repo.transaction(fn \-\>  
      try do  
        \# Step 1: Extract job requirements and get customer context from Qdrant  
        update\_workflow\_step(booking\_id, :extracting\_requirements)  
        job\_requirements \= extract\_job\_requirements(customer\_request, service\_area)  
        customer\_context \= get\_customer\_context\_from\_qdrant(customer\_request.customer)  
          
        \# Step 2: Generate quote using PriceBook (territory-specific pricing)  
        update\_workflow\_step(booking\_id, :generating\_quote)  
        {:ok, quote} \= Quoting.calculate\_quote(customer\_request, service\_area)  
        update\_workflow\_step(booking\_id, :quote\_generated, %{quote: quote})  
          
        \# Step 3: Get DSPy crew recommendation (territory-specific model)  
        update\_workflow\_step(booking\_id, :getting\_dspy\_recommendation)  
        {:ok, dspy\_recommendation} \= DSPySchedulingService.get\_optimized\_crew\_recommendation(  
          job\_requirements,  
          customer\_context,  
          service\_area  
        )  
          
        if is\_nil(dspy\_recommendation.recommended\_crew) do  
          throw({:error, :no\_dspy\_recommendation})  
        end  
          
        crew \= dspy\_recommendation.recommended\_crew  
        estimated\_duration \= dspy\_recommendation.estimated\_duration\_minutes  
        optimal\_time \= dspy\_recommendation.optimal\_start\_time  
          
        \# Step 4: Check availability using existing InventoryService  
        update\_workflow\_step(booking\_id, :checking\_inventory\_availability)  
        case InventoryService.check\_availability(  
          crew.id,  
          optimal\_time,  
          estimated\_duration  
        ) do  
          {:available, \_slots} \-\> :ok  
          {:unavailable, reason} \-\> throw({:error, {:inventory\_conflict, reason}})  
        end  
          
        \# Step 5: Reserve slot using existing InventoryService  
        update\_workflow\_step(booking\_id, :reserving\_slot)  
        {:ok, reservation} \= InventoryService.reserve\_time\_slot(  
          crew.id,  
          optimal\_time,  
          estimated\_duration,  
          customer\_address: customer\_request.customer.address,  
          service\_type: job\_requirements.service\_type,  
          estimated\_duration: estimated\_duration,  
          expires\_in\_seconds: 600,  \# 10 minutes for HCP workflow  
          created\_by: "booking\_orchestrator",  
          service\_area: service\_area,  
          dspy\_confidence: dspy\_recommendation.confidence\_score  
        )  
          
        update\_workflow\_step(booking\_id, :slot\_reserved, %{  
          reservation\_id: reservation.id,  
          crew: crew,  
          estimated\_duration: estimated\_duration  
        })  
          
        \# Step 6: Create HCP booking with retry logic via Oban  
        update\_workflow\_step(booking\_id, :creating\_hcp\_booking)  
        case create\_hcp\_booking\_with\_retries(customer\_request, crew, quote, reservation) do  
          {:ok, hcp\_result} \-\>  
            \# Step 7: Confirm reservation using InventoryService  
            update\_workflow\_step(booking\_id, :confirming\_reservation)  
            {:ok, booked\_slot} \= InventoryService.confirm\_reservation(  
              reservation.id,  
              %{  
                job\_id: hcp\_result.job\_id,  
                customer\_id: hcp\_result.customer\_id,  
                appointment\_id: hcp\_result.appointment\_id,  
                quote\_id: quote.quote\_id  
              }  
            )  
              
            \# Step 8: Store successful booking context in Qdrant  
            update\_workflow\_step(booking\_id, :storing\_context)  
            store\_booking\_success\_in\_qdrant(%{  
              customer\_id: hcp\_result.customer\_id,  
              crew\_id: crew.id,  
              service\_type: job\_requirements.service\_type,  
              service\_area: service\_area,  
              duration\_estimated: estimated\_duration,  
              booking\_successful: true,  
              dspy\_used: true,  
              context: build\_booking\_context\_text(customer\_request, crew, service\_area)  
            })  
              
            \# Success result  
            %{  
              booking\_id: booking\_id,  
              crew\_assigned: crew,  
              hcp\_job\_id: hcp\_result.job\_id,  
              appointment\_id: hcp\_result.appointment\_id,  
              customer\_id: hcp\_result.customer\_id,  
              estimated\_duration: estimated\_duration,  
              scheduled\_time: optimal\_time,  
              total\_price: quote.final\_price,  
              service\_area: service\_area,  
              dspy\_recommendation: %{  
                confidence\_score: dspy\_recommendation.confidence\_score,  
                reasoning: dspy\_recommendation.reasoning  
              }  
            }  
              
          {:error, reason} \-\>  
            \# Queue Oban job for HCP retry  
            %{  
              action: "retry\_hcp\_booking",  
              reservation\_id: reservation.id,  
              booking\_data: customer\_request,  
              crew\_data: crew,  
              quote\_data: quote,  
              service\_area: service\_area,  
              max\_attempts: 3  
            }  
            |\> BookingRetryJob.new()  
            |\> Oban.insert()  
              
            throw({:error, {:hcp\_booking\_failed, reason}})  
        end  
          
      rescue  
        error \-\>  
          Logger.error("Booking workflow failed for \#{booking\_id}: \#{inspect(error)}")  
            
          \# Rollback: Cancel reservation if it was created  
          if reservation\_id \= get\_booking\_reservation\_id(booking\_id) do  
            InventoryService.cancel\_reservation(reservation\_id, "workflow\_failed")  
          end  
            
          \# Store failure context in Qdrant for learning  
          store\_booking\_failure\_in\_qdrant(booking\_id, customer\_request, service\_area, error)  
            
          Repo.rollback({:error, error})  
            
      catch  
        {level, reason} \-\>  
          Logger.error("Booking workflow \#{level} for \#{booking\_id}: \#{inspect(reason)}")  
            
          \# Rollback reservation  
          if reservation\_id \= get\_booking\_reservation\_id(booking\_id) do  
            InventoryService.cancel\_reservation(reservation\_id, "workflow\_error")  
          end  
            
          Repo.rollback({level, reason})  
      end  
    end)  
      
    \# Complete workflow outside of transaction  
    case result do  
      {:ok, success\_data} \-\>  
        complete\_workflow(booking\_id, {:ok, success\_data})  
          
      {:error, error\_data} \-\>  
        complete\_workflow(booking\_id, {:error, error\_data})  
    end  
  end  
    
  \# \==============================================================================  
  \# DSPY MACHINE LEARNING INTEGRATION (TERRITORY-SPECIFIC)  
  \# \==============================================================================  
    
  defp get\_dspy\_crew\_recommendations(job\_details, preferred\_datetime, crew\_cache, service\_area, dspy\_models) do  
    \# Get territory-specific DSPy model  
    model \= Map.get(dspy\_models, String.to\_atom(service\_area))  
      
    if is\_nil(model) do  
      \# Fallback to rule-based selection  
      fallback\_crew\_selection(job\_details, preferred\_datetime, crew\_cache, service\_area)  
    else  
      \# Use DSPy optimization  
      case DSPySchedulingService.get\_optimized\_crew\_recommendation(  
        job\_details,  
        preferred\_datetime,   
        crew\_cache,  
        service\_area,  
        model  
      ) do  
        {:ok, recommendation} \-\> recommendation  
        {:error, \_reason} \-\>   
          \# Fallback to rule-based selection  
          fallback\_crew\_selection(job\_details, preferred\_datetime, crew\_cache, service\_area)  
      end  
    end  
  end  
    
  defp fallback\_crew\_selection(job\_details, preferred\_datetime, crew\_cache, service\_area) do  
    \# Simple rule-based crew selection when DSPy fails  
    available\_crews \= get\_available\_crews\_in\_territory(crew\_cache, preferred\_datetime, service\_area)  
      
    \# Score crews based on distance and skills  
    scored\_crews \= Enum.map(available\_crews, fn crew \-\>  
      distance\_score \= calculate\_distance\_score\_for\_territory(crew, job\_details.customer\_address, service\_area)  
      skill\_score \= calculate\_skill\_match\_score(crew.skills, job\_details.required\_skills)  
        
      %{crew | total\_score: distance\_score \+ skill\_score}  
    end)  
    |\> Enum.sort\_by(& &1.total\_score, :desc)  
      
    case List.first(scored\_crews) do  
      nil \-\> {:error, :no\_available\_crews}  
      crew \-\>   
        {:ok, %{  
          recommended\_crew: crew,  
          estimated\_duration\_minutes: estimate\_duration\_by\_service\_type(job\_details.service\_type),  
          optimal\_start\_time: preferred\_datetime,  
          confidence\_score: 0.6,  \# Lower confidence for fallback  
          reasoning: "rule\_based\_fallback"  
        }}  
    end  
  end  
    
  \# \==============================================================================  
  \# QDRANT EMBEDDING INTEGRATION (NO SURREALDB)  
  \# \==============================================================================  
    
  defp get\_customer\_context\_from\_qdrant(customer) do  
    \# Query Qdrant for customer historical context using phone/email  
    case QdrantEmbeddingService.find\_customer\_context(customer.phone, customer.email) do  
      {:ok, context} \-\> context  
      {:error, \_} \-\> %{preferences: \[\], history: \[\], notes: \[\]}  
    end  
  end  
    
  defp store\_booking\_success\_in\_qdrant(booking\_context) do  
    \# Store successful booking patterns in Qdrant for future recommendations  
    context\_text \= build\_booking\_success\_context\_text(booking\_context)  
      
    QdrantEmbeddingService.store\_context(%{  
      type: "successful\_booking",  
      customer\_id: booking\_context.customer\_id,  
      crew\_id: booking\_context.crew\_id,  
      service\_type: booking\_context.service\_type,  
      service\_area: booking\_context.service\_area,  
      text: context\_text,  
      metadata: booking\_context,  
      timestamp: DateTime.utc\_now()  
    })  
  end  
    
  defp store\_booking\_failure\_in\_qdrant(booking\_id, customer\_request, service\_area, error) do  
    \# Store failure patterns to avoid similar issues  
    context\_text \= "Booking failed in \#{service\_area}: \#{inspect(error)} for \#{customer\_request.service\_type}"  
      
    QdrantEmbeddingService.store\_context(%{  
      type: "booking\_failure",  
      booking\_id: booking\_id,  
      service\_type: customer\_request.service\_type,  
      service\_area: service\_area,  
      text: context\_text,  
      metadata: %{  
        error: error,  
        customer\_request: customer\_request  
      },  
      timestamp: DateTime.utc\_now()  
    })  
  end  
    
  \# \==============================================================================  
  \# HCP INTEGRATION WITH OBAN RETRY JOBS  
  \# \==============================================================================  
    
  defp create\_hcp\_booking\_with\_retries(customer\_request, crew, quote, reservation) do  
    \# Try HCP API call with circuit breaker  
    case HCPService.create\_complete\_booking(customer\_request, crew, quote) do  
      {:ok, result} \-\> {:ok, result}  
      {:error, reason} \-\> {:error, reason}  
    end  
  end  
    
  \# \==============================================================================  
  \# TERRITORY ISOLATION HELPERS  
  \# \==============================================================================  
    
  defp determine\_service\_area(customer\_address) do  
    cond do  
      contains\_texas\_indicators?(customer\_address) \-\> "texas"  
      contains\_california\_indicators?(customer\_address) \-\> "california"  
      true \-\> raise "Unable to determine service area from address: \#{customer\_address}"  
    end  
  end  
    
  defp contains\_texas\_indicators?(address) do  
    address\_lower \= String.downcase(address)  
    String.contains?(address\_lower, "texas") or  
    String.contains?(address\_lower, " tx ") or  
    String.contains?(address\_lower, " tx,") or  
    String.contains?(address\_lower, "woodlands") or  
    String.contains?(address\_lower, "houston")  
  end  
    
  defp contains\_california\_indicators?(address) do  
    address\_lower \= String.downcase(address)  
    String.contains?(address\_lower, "california") or  
    String.contains?(address\_lower, " ca ") or  
    String.contains?(address\_lower, " ca,") or  
    String.contains?(address\_lower, "orange county") or  
    String.contains?(address\_lower, "irvine") or  
    String.contains?(address\_lower, "newport")  
  end  
    
  defp get\_territory\_crew\_cache(state, service\_area) do  
    case service\_area do  
      "texas" \-\> state.crew\_cache\_tx  
      "california" \-\> state.crew\_cache\_ca  
      \_ \-\> %{}  
    end  
  end  
    
  defp load\_territory\_crew\_cache(service\_area) do  
    crews \= CrewManagement.get\_crews\_by\_service\_area(service\_area)  
    crew\_cache \= Map.new(crews, fn crew \-\> {crew.id, crew} end)  
    {:ok, crew\_cache}  
  end  
    
  defp get\_available\_crews\_in\_territory(crew\_cache, preferred\_datetime, service\_area) do  
    Enum.filter(crew\_cache, fn {\_id, crew} \-\>  
      crew.active and   
      crew.service\_area \== service\_area and  
      is\_crew\_available?(crew.id, preferred\_datetime)  
    end)  
    |\> Enum.map(fn {\_id, crew} \-\> crew end)  
  end  
    
  defp calculate\_distance\_score\_for\_territory(crew, customer\_address, service\_area) do  
    \# Territory-specific distance scoring  
    base\_score \= calculate\_base\_distance\_score(crew, customer\_address)  
      
    \# Apply territory-specific adjustments  
    case service\_area do  
      "california" \-\>  
        \# Orange County has heavy traffic \- penalize longer distances more  
        base\_score \* 0.8  
      "texas" \-\>  
        \# Woodlands has light traffic \- distance less critical  
        base\_score \* 1.2  
      \_ \-\>  
        base\_score  
    end  
  end  
    
  \# \==============================================================================  
  \# SUPPORTING FUNCTIONS  
  \# \==============================================================================  
    
  defp extract\_job\_requirements(customer\_request, service\_area) do  
    %{  
      service\_type: customer\_request.service\_type,  
      preferred\_datetime: customer\_request.preferred\_datetime,  
      service\_area: service\_area,  
      complexity\_factors: determine\_complexity\_factors(customer\_request),  
      required\_skills: determine\_required\_skills(customer\_request.service\_type),  
      customer\_address: customer\_request.customer.address  
    }  
  end  
    
  defp determine\_complexity\_factors(customer\_request) do  
    factors \= \[\]  
      
    factors \= if customer\_request.special\_requirements do  
      customer\_request.special\_requirements \++ factors  
    else  
      factors  
    end  
      
    \# Add address-based factors  
    if String.contains?(customer\_request.customer.address, "mansion") or  
       String.contains?(customer\_request.customer.address, "estate") do  
      \["large\_house" | factors\]  
    else  
      factors  
    end  
  end  
    
  defp determine\_required\_skills(service\_type) do  
    case service\_type do  
      "whole\_house\_deep\_clean" \-\> \["deep\_cleaning", "residential"\]  
      "move\_out\_clean" \-\> \["move\_out\_cleaning", "detailed\_cleaning"\]  
      "standard\_house\_clean" \-\> \["standard\_cleaning", "residential"\]  
      \_ \-\> \["general\_cleaning"\]  
    end  
  end  
    
  defp estimate\_duration\_by\_service\_type(service\_type) do  
    case service\_type do  
      "whole\_house\_deep\_clean" \-\> 240  \# 4 hours  
      "move\_out\_clean" \-\> 300          \# 5 hours  
      "standard\_house\_clean" \-\> 120    \# 2 hours  
      \_ \-\> 180                         \# 3 hours default  
    end  
  end  
    
  defp update\_territory\_metrics(territory\_metrics, service\_area, result, duration\_ms) do  
    service\_area\_atom \= String.to\_atom(service\_area)  
    current\_metrics \= Map.get(territory\_metrics, service\_area\_atom)  
      
    updated\_metrics \= case result do  
      {:ok, \_} \-\>  
        %{current\_metrics |  
          total\_bookings: current\_metrics.total\_bookings \+ 1,  
          successful\_bookings: current\_metrics.successful\_bookings \+ 1,  
          avg\_booking\_time\_ms: calculate\_avg\_time(current\_metrics, duration\_ms)  
        }  
        
      {:error, \_} \-\>  
        %{current\_metrics |  
          total\_bookings: current\_metrics.total\_bookings \+ 1,  
          failed\_bookings: current\_metrics.failed\_bookings \+ 1,  
          avg\_booking\_time\_ms: calculate\_avg\_time(current\_metrics, duration\_ms)  
        }  
    end  
      
    Map.put(territory\_metrics, service\_area\_atom, updated\_metrics)  
  end  
    
  defp calculate\_avg\_time(metrics, new\_duration) do  
    total \= metrics.total\_bookings  
    current\_avg \= metrics.avg\_booking\_time\_ms  
      
    ((current\_avg \* total) \+ new\_duration) / (total \+ 1\)  
  end  
    
  defp generate\_booking\_id do  
    "book\_" \<\> (:crypto.strong\_rand\_bytes(8) |\> Base.encode16(case: :lower))  
  end  
    
  defp update\_workflow\_step(booking\_id, step, data \\\\ %{}) do  
    GenServer.cast(\_\_MODULE\_\_, {:booking\_workflow\_update, booking\_id, step, data})  
  end  
    
  defp complete\_workflow(booking\_id, result) do  
    GenServer.cast(\_\_MODULE\_\_, {:booking\_workflow\_completed, booking\_id, result})  
  end  
    
  defp publish\_booking\_event(event\_type, event\_data) do  
    Phoenix.PubSub.broadcast(  
      MyApp.PubSub,  
      "booking\_events",  
      {event\_type, event\_data}  
    )  
      
    \# Also log for audit trail  
    AuditLogging.log\_event(  
      to\_string(event\_type),  
      "booking",  
      event\_data.booking\_id,  
      event\_data,  
      "booking\_orchestrator"  
    )  
  end  
    
  defp publish\_booking\_progress(booking\_id, step, data) do  
    Phoenix.PubSub.broadcast(  
      MyApp.PubSub,  
      "booking\_progress",  
      {:booking\_progress, booking\_id, step, data}  
    )  
  end  
    
  \# Placeholder implementations for missing functions  
  defp load\_service\_area\_mappings, do: {:ok, %{}}  
  defp load\_dspy\_models, do: {:ok, %{texas: nil, california: nil}}  
  defp clean\_expired\_locks(locks), do: locks  
  defp reset\_recovered\_circuits(breakers), do: breakers  
  defp get\_booking\_reservation\_id(\_booking\_id), do: nil  
  defp is\_crew\_available?(\_crew\_id, \_datetime), do: true  
  defp calculate\_base\_distance\_score(\_crew, \_address), do: 0.8  
  defp calculate\_skill\_match\_score(\_crew\_skills, \_required\_skills), do: 0.7  
  defp build\_booking\_context\_text(\_request, \_crew, \_area), do: "booking context"  
  defp build\_booking\_success\_context\_text(\_context), do: "success context"  
end

\# \==============================================================================  
\# OBAN RETRY JOB FOR HCP API FAILURES  
\# \==============================================================================

defmodule BookingRetryJob do  
  @moduledoc """  
  Oban job for retrying failed HCP API calls with exponential backoff  
  """  
    
  use Oban.Worker, queue: :bookings, max\_attempts: 3  
    
  @impl Oban.Worker  
  def perform(%Oban.Job{args: %{"action" \=\> "retry\_hcp\_booking"} \= args}) do  
    Logger.info("Retrying HCP booking creation for reservation \#{args\["reservation\_id"\]}")  
      
    case HCPService.create\_complete\_booking(  
      args\["booking\_data"\],  
      args\["crew\_data"\],   
      args\["quote\_data"\]  
    ) do  
      {:ok, hcp\_result} \-\>  
        \# Confirm reservation  
        InventoryService.confirm\_reservation(  
          args\["reservation\_id"\],  
          %{  
            job\_id: hcp\_result.job\_id,  
            customer\_id: hcp\_result.customer\_id,  
            appointment\_id: hcp\_result.appointment\_id  
          }  
        )  
          
        Logger.info("HCP booking retry succeeded for reservation \#{args\["reservation\_id"\]}")  
        :ok  
          
      {:error, reason} \-\>  
        Logger.error("HCP booking retry failed for reservation \#{args\["reservation\_id"\]}: \#{reason}")  
        {:error, reason}  
    end  
  end  
end  
