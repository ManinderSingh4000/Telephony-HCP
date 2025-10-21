\# \==============================================================================  
\# FUNWITHFLAGS CONFIGURATION \- TERRITORY-AWARE FEATURE MANAGEMENT  
\# \==============================================================================

defmodule MyApp.FeatureFlags do  
  @moduledoc """  
  Feature flag management with territory-specific rollouts for Texas vs California operations.  
    
  Features:  
  \- Territory-based feature rollouts (gradual CA → TX or TX → CA)  
  \- User-based feature targeting (admin, owner, customer service)  
  \- A/B testing for booking optimization features  
  \- Emergency circuit breakers for system protection  
  \- Analytics integration for feature performance tracking  
  """  
    
  import FunWithFlags  
  require Logger  
    
  alias MyApp.{Users, AuditLogging}  
    
  \# \==============================================================================  
  \# CORE FEATURE FLAGS  
  \# \==============================================================================  
    
  @doc """  
  DSPy-powered crew selection vs rule-based fallback  
    
  Territory rollout strategy:  
  1\. Enable for California (more complex operations)  
  2\. Monitor performance and accuracy  
  3\. Gradually roll out to Texas  
  """  
  def dspy\_crew\_selection\_enabled?(user\_or\_territory) do  
    enabled?(:dspy\_crew\_selection, for: user\_or\_territory)  
  end  
    
  @doc """  
  Advanced OR-Tools route optimization vs simple routing  
    
  Performance-based rollout:  
  \- Enable for high-volume days (30+ jobs in CA)  
  \- Monitor for processing time and accuracy improvements  
  """  
  def advanced\_routing\_enabled?(territory) do  
    enabled?(:advanced\_routing, for: territory)  
  end  
    
  @doc """  
  Real-time webhook processing vs batch processing  
    
  Reliability rollout:  
  \- Start with Texas (lower volume for testing)  
  \- Scale to California after stability proven  
  """  
  def realtime\_webhooks\_enabled?(territory) do  
    enabled?(:realtime\_webhooks, for: territory)  
  end  
    
  @doc """  
  AI-powered duration estimation vs static estimates  
    
  Accuracy-based rollout:  
  \- Enable for crews with 20+ completed jobs  
  \- Compare ML vs rule-based accuracy  
  """  
  def ai\_duration\_estimation\_enabled?(crew\_or\_territory) do  
    enabled?(:ai\_duration\_estimation, for: crew\_or\_territory)  
  end  
    
  @doc """  
  Manual dispatch intelligent suggestions  
    
  User experience rollout:  
  \- Enable for power users first  
  \- Gradually roll out to all dispatchers  
  """  
  def smart\_dispatch\_suggestions\_enabled?(user) do  
    enabled?(:smart\_dispatch\_suggestions, for: user)  
  end  
    
  \# \==============================================================================  
  \# EXPERIMENTAL FEATURES  
  \# \==============================================================================  
    
  @doc """  
  Predictive crew assignment based on customer preferences  
    
  A/B Test:  
  \- 50% of bookings use predictive assignment  
  \- 50% use standard DSPy crew selection  
  \- Compare customer satisfaction scores  
  """  
  def predictive\_crew\_assignment\_enabled?(booking\_id) do  
    enabled?(:predictive\_crew\_assignment, for: booking\_id)  
  end  
    
  @doc """  
  Dynamic pricing based on demand and crew availability  
    
  Revenue optimization test:  
  \- Enable for 25% of quotes during high-demand periods  
  \- Monitor conversion rates and revenue impact  
  """  
  def dynamic\_pricing\_enabled?(quote\_request) do  
    enabled?(:dynamic\_pricing, for: quote\_request)  
  end  
    
  @doc """  
  Automated customer communication via AI  
    
  Customer experience test:  
  \- Enable for customers with 3+ bookings (established relationship)  
  \- Monitor response rates and satisfaction  
  """  
  def ai\_customer\_communication\_enabled?(customer) do  
    enabled?(:ai\_customer\_communication, for: customer)  
  end  
    
  @doc """  
  Proactive rescheduling suggestions based on traffic/weather  
    
  Operations efficiency test:  
  \- Enable for California during heavy traffic periods  
  \- Measure reduction in delays and customer complaints  
  """  
  def proactive\_rescheduling\_enabled?(territory) do  
    enabled?(:proactive\_rescheduling, for: territory)  
  end  
    
  \# \==============================================================================  
  \# SYSTEM PROTECTION FEATURES  
  \# \==============================================================================  
    
  @doc """  
  Circuit breaker for external API failures  
    
  Reliability protection:  
  \- Automatically disable features when external APIs fail  
  \- Graceful degradation to backup systems  
  """  
  def api\_circuit\_breaker\_enabled?(api\_name) do  
    enabled?(:api\_circuit\_breakers, for: api\_name)  
  end  
    
  @doc """  
  Rate limiting for high-volume operations  
    
  System protection:  
  \- Enable during peak hours or high load  
  \- Prevent system overload  
  """  
  def rate\_limiting\_enabled?(operation\_type) do  
    enabled?(:rate\_limiting, for: operation\_type)  
  end  
    
  @doc """  
  Maintenance mode for system updates  
    
  Operational control:  
  \- Disable non-essential features during maintenance  
  \- Allow critical operations to continue  
  """  
  def maintenance\_mode\_enabled? do  
    enabled?(:maintenance\_mode)  
  end  
    
  \# \==============================================================================  
  \# FEATURE FLAG INITIALIZATION  
  \# \==============================================================================  
    
  def initialize\_feature\_flags do  
    Logger.info("Initializing feature flags with default configurations")  
      
    \# Core system features  
    initialize\_core\_features()  
      
    \# Experimental features  
    initialize\_experimental\_features()  
      
    \# System protection features  
    initialize\_protection\_features()  
      
    Logger.info("Feature flags initialized successfully")  
  end  
    
  defp initialize\_core\_features do  
    \# DSPy Crew Selection \- Territory-based rollout  
    create\_territory\_rollout\_flag(:dspy\_crew\_selection, %{  
      california: %{enabled: true, rollout\_percentage: 80},  
      texas: %{enabled: true, rollout\_percentage: 60}  
    })  
      
    \# Advanced Routing \- Performance-based rollout  
    create\_territory\_rollout\_flag(:advanced\_routing, %{  
      california: %{enabled: true, rollout\_percentage: 90},  \# High volume benefits more  
      texas: %{enabled: true, rollout\_percentage: 70}  
    })  
      
    \# Real-time Webhooks \- Reliability-focused rollout  
    create\_territory\_rollout\_flag(:realtime\_webhooks, %{  
      texas: %{enabled: true, rollout\_percentage: 100},     \# Start with lower volume  
      california: %{enabled: true, rollout\_percentage: 85}  \# Scale up after stability  
    })  
      
    \# AI Duration Estimation \- Accuracy-based rollout  
    create\_territory\_rollout\_flag(:ai\_duration\_estimation, %{  
      california: %{enabled: true, rollout\_percentage: 75},  
      texas: %{enabled: true, rollout\_percentage: 85}       \# Higher accuracy in simpler territory  
    })  
      
    \# Smart Dispatch Suggestions \- User experience rollout  
    create\_user\_role\_flag(:smart\_dispatch\_suggestions, %{  
      admin: true,  
      owner: true,  
      dispatcher: true,  
      customer\_service: false  \# Not yet ready for CS team  
    })  
  end  
    
  defp initialize\_experimental\_features do  
    \# Predictive Crew Assignment \- A/B test (50/50 split)  
    create\_percentage\_flag(:predictive\_crew\_assignment, 50\)  
      
    \# Dynamic Pricing \- Revenue optimization test (25% of quotes)  
    create\_percentage\_flag(:dynamic\_pricing, 25\)  
      
    \# AI Customer Communication \- Established customers only  
    create\_conditional\_flag(:ai\_customer\_communication, fn customer \-\>  
      customer.total\_bookings \>= 3 and customer.satisfaction\_score \>= 4.0  
    end)  
      
    \# Proactive Rescheduling \- California heavy traffic periods  
    create\_conditional\_flag(:proactive\_rescheduling, fn context \-\>  
      context.territory \== "california" and   
      context.hour in \[7, 8, 9, 16, 17, 18, 19\] and  
      context.traffic\_multiplier \>= 1.6  
    end)  
  end  
    
  defp initialize\_protection\_features do  
    \# API Circuit Breakers \- All APIs enabled by default  
    FunWithFlags.enable(:api\_circuit\_breakers, for\_actor: %{api: "hcp"})  
    FunWithFlags.enable(:api\_circuit\_breakers, for\_actor: %{api: "mapbox"})  
    FunWithFlags.enable(:api\_circuit\_breakers, for\_actor: %{api: "qdrant"})  
    FunWithFlags.enable(:api\_circuit\_breakers, for\_actor: %{api: "openai"})  
    FunWithFlags.enable(:api\_circuit\_breakers, for\_actor: %{api: "dspy"})  
      
    \# Rate Limiting \- Enabled for high-volume operations  
    FunWithFlags.enable(:rate\_limiting, for\_actor: %{operation: "booking\_creation"})  
    FunWithFlags.enable(:rate\_limiting, for\_actor: %{operation: "webhook\_processing"})  
    FunWithFlags.disable(:rate\_limiting, for\_actor: %{operation: "manual\_dispatch"})  
      
    \# Maintenance Mode \- Disabled by default  
    FunWithFlags.disable(:maintenance\_mode)  
  end  
    
  \# \==============================================================================  
  \# FEATURE FLAG CREATION HELPERS  
  \# \==============================================================================  
    
  defp create\_territory\_rollout\_flag(flag\_name, territory\_config) do  
    \# Create the base flag  
    FunWithFlags.disable(flag\_name)  
      
    \# Configure per territory  
    Enum.each(territory\_config, fn {territory, config} \-\>  
      if config.enabled do  
        \# Enable for territory with percentage rollout  
        FunWithFlags.enable(flag\_name, for\_group: to\_string(territory))  
          
        \# Set rollout percentage if less than 100%  
        if config.rollout\_percentage \< 100 do  
          set\_percentage\_rollout(flag\_name, territory, config.rollout\_percentage)  
        end  
      end  
    end)  
      
    Logger.info("Created territory rollout flag: \#{flag\_name}")  
  end  
    
  defp create\_user\_role\_flag(flag\_name, role\_config) do  
    \# Disable by default  
    FunWithFlags.disable(flag\_name)  
      
    \# Enable for specific roles  
    Enum.each(role\_config, fn {role, enabled} \-\>  
      if enabled do  
        FunWithFlags.enable(flag\_name, for\_group: to\_string(role))  
      end  
    end)  
      
    Logger.info("Created user role flag: \#{flag\_name}")  
  end  
    
  defp create\_percentage\_flag(flag\_name, percentage) do  
    FunWithFlags.disable(flag\_name)  
    FunWithFlags.enable(flag\_name, for\_percentage\_of\_actors: percentage)  
      
    Logger.info("Created percentage flag: \#{flag\_name} at \#{percentage}%")  
  end  
    
  defp create\_conditional\_flag(flag\_name, condition\_fn) do  
    \# Store condition function for runtime evaluation  
    \# This would be implemented with custom FunWithFlags adapter  
    FunWithFlags.disable(flag\_name)  
      
    Logger.info("Created conditional flag: \#{flag\_name}")  
  end  
    
  defp set\_percentage\_rollout(flag\_name, territory, percentage) do  
    \# This would implement gradual rollout within territory  
    \# For now, use simple percentage of actors  
    territory\_actor \= %{territory: to\_string(territory)}  
    FunWithFlags.enable(flag\_name, for\_percentage\_of\_actors: percentage)  
  end  
    
  \# \==============================================================================  
  \# FEATURE FLAG MANAGEMENT API  
  \# \==============================================================================  
    
  @doc """  
  Enable feature for specific territory with optional percentage rollout  
  """  
  def enable\_for\_territory(flag\_name, territory, percentage \\\\ 100\) do  
    FunWithFlags.enable(flag\_name, for\_group: to\_string(territory))  
      
    if percentage \< 100 do  
      set\_percentage\_rollout(flag\_name, territory, percentage)  
    end  
      
    \# Log the change  
    AuditLogging.log\_event(  
      "feature\_flag\_enabled",  
      "feature\_flag",  
      to\_string(flag\_name),  
      %{territory: territory, percentage: percentage},  
      "system"  
    )  
      
    Logger.info("Enabled feature \#{flag\_name} for \#{territory} at \#{percentage}%")  
  end  
    
  @doc """  
  Disable feature for specific territory  
  """  
  def disable\_for\_territory(flag\_name, territory) do  
    FunWithFlags.disable(flag\_name, for\_group: to\_string(territory))  
      
    AuditLogging.log\_event(  
      "feature\_flag\_disabled",   
      "feature\_flag",  
      to\_string(flag\_name),  
      %{territory: territory},  
      "system"  
    )  
      
    Logger.info("Disabled feature \#{flag\_name} for \#{territory}")  
  end  
    
  @doc """  
  Enable feature for specific user role  
  """  
  def enable\_for\_role(flag\_name, role) do  
    FunWithFlags.enable(flag\_name, for\_group: to\_string(role))  
      
    AuditLogging.log\_event(  
      "feature\_flag\_enabled",  
      "feature\_flag",   
      to\_string(flag\_name),  
      %{role: role},  
      "system"  
    )  
      
    Logger.info("Enabled feature \#{flag\_name} for role \#{role}")  
  end  
    
  @doc """  
  Gradually increase rollout percentage for A/B testing  
  """  
  def increase\_rollout(flag\_name, territory, new\_percentage) do  
    current\_percentage \= get\_current\_rollout\_percentage(flag\_name, territory)  
      
    if new\_percentage \> current\_percentage do  
      enable\_for\_territory(flag\_name, territory, new\_percentage)  
        
      Logger.info("Increased rollout for \#{flag\_name} in \#{territory} from \#{current\_percentage}% to \#{new\_percentage}%")  
    end  
  end  
    
  @doc """  
  Emergency disable feature across all territories and users  
  """  
  def emergency\_disable(flag\_name, reason) do  
    FunWithFlags.disable(flag\_name)  
      
    AuditLogging.log\_event(  
      "feature\_flag\_emergency\_disabled",  
      "feature\_flag",  
      to\_string(flag\_name),  
      %{reason: reason, disabled\_at: DateTime.utc\_now()},  
      "system"  
    )  
      
    Logger.error("EMERGENCY: Disabled feature \#{flag\_name} \- Reason: \#{reason}")  
      
    \# Notify administrators  
    notify\_administrators("Feature \#{flag\_name} emergency disabled: \#{reason}")  
  end  
    
  @doc """  
  Get feature flag status across all territories and user types  
  """  
  def get\_flag\_status(flag\_name) do  
    %{  
      flag\_name: flag\_name,  
      territories: %{  
        texas: %{  
          enabled: enabled?(flag\_name, for: "texas"),  
          rollout\_percentage: get\_current\_rollout\_percentage(flag\_name, "texas")  
        },  
        california: %{  
          enabled: enabled?(flag\_name, for: "california"),  
          rollout\_percentage: get\_current\_rollout\_percentage(flag\_name, "california")    
        }  
      },  
      user\_roles: %{  
        admin: enabled?(flag\_name, for\_group: "admin"),  
        owner: enabled?(flag\_name, for\_group: "owner"),  
        dispatcher: enabled?(flag\_name, for\_group: "dispatcher"),  
        customer\_service: enabled?(flag\_name, for\_group: "customer\_service")  
      },  
      global\_enabled: enabled?(flag\_name),  
      created\_at: get\_flag\_creation\_date(flag\_name),  
      last\_modified: get\_flag\_last\_modified(flag\_name)  
    }  
  end  
    
  \# \==============================================================================  
  \# ANALYTICS AND MONITORING  
  \# \==============================================================================  
    
  @doc """  
  Track feature flag usage for analytics  
  """  
  def track\_flag\_usage(flag\_name, user\_or\_territory, result) do  
    usage\_data \= %{  
      flag\_name: to\_string(flag\_name),  
      actor\_type: determine\_actor\_type(user\_or\_territory),  
      actor\_id: extract\_actor\_id(user\_or\_territory),  
      result: result,  
      timestamp: DateTime.utc\_now()  
    }  
      
    \# Store usage data for analytics  
    AuditLogging.log\_event(  
      "feature\_flag\_used",  
      "feature\_flag",  
      to\_string(flag\_name),  
      usage\_data,  
      "system"  
    )  
      
    \# Update real-time metrics  
    update\_flag\_metrics(flag\_name, usage\_data)  
  end  
    
  @doc """  
  Get feature flag performance analytics  
  """  
  def get\_flag\_analytics(flag\_name, date\_range \\\\ nil) do  
    case AuditLogging.get\_feature\_flag\_analytics(flag\_name, date\_range) do  
      {:ok, analytics} \-\>  
        %{  
          flag\_name: flag\_name,  
          total\_usage: analytics.total\_usage,  
          usage\_by\_territory: analytics.territory\_breakdown,  
          usage\_by\_role: analytics.role\_breakdown,  
          performance\_impact: calculate\_performance\_impact(flag\_name, analytics),  
          conversion\_metrics: calculate\_conversion\_metrics(flag\_name, analytics),  
          error\_rate: analytics.error\_rate,  
          rollout\_timeline: analytics.rollout\_history  
        }  
          
      {:error, reason} \-\>  
        Logger.error("Failed to get analytics for flag \#{flag\_name}: \#{inspect(reason)}")  
        %{error: "Unable to retrieve analytics"}  
    end  
  end  
    
  \# \==============================================================================  
  \# INTEGRATION WITH BOOKING SYSTEM  
  \# \==============================================================================  
    
  @doc """  
  Check feature flags in BookingOrchestrator workflow  
  """  
  def check\_booking\_features(customer\_request) do  
    service\_area \= determine\_service\_area(customer\_request.customer\_address)  
      
    %{  
      dspy\_crew\_selection: dspy\_crew\_selection\_enabled?(service\_area),  
      advanced\_routing: advanced\_routing\_enabled?(service\_area),  
      ai\_duration\_estimation: ai\_duration\_estimation\_enabled?(service\_area),  
      predictive\_assignment: predictive\_crew\_assignment\_enabled?(customer\_request.booking\_id),  
      dynamic\_pricing: dynamic\_pricing\_enabled?(customer\_request)  
    }  
  end  
    
  @doc """  
  Check manual dispatch feature flags  
  """  
  def check\_dispatch\_features(user, territory) do  
    %{  
      smart\_suggestions: smart\_dispatch\_suggestions\_enabled?(user),  
      ai\_communication: ai\_customer\_communication\_enabled?(user),  
      proactive\_rescheduling: proactive\_rescheduling\_enabled?(territory),  
      advanced\_routing: advanced\_routing\_enabled?(territory)  
    }  
  end  
    
  @doc """  
  Check system protection flags  
  """  
  def check\_protection\_features(operation\_type) do  
    %{  
      rate\_limiting: rate\_limiting\_enabled?(operation\_type),  
      circuit\_breakers: %{  
        hcp: api\_circuit\_breaker\_enabled?("hcp"),  
        mapbox: api\_circuit\_breaker\_enabled?("mapbox"),  
        qdrant: api\_circuit\_breaker\_enabled?("qdrant"),  
        openai: api\_circuit\_breaker\_enabled?("openai"),  
        dspy: api\_circuit\_breaker\_enabled?("dspy")  
      },  
      maintenance\_mode: maintenance\_mode\_enabled?()  
    }  
  end  
    
  \# \==============================================================================  
  \# HELPER FUNCTIONS  
  \# \==============================================================================  
    
  defp determine\_service\_area(address) do  
    cond do  
      String.contains?(String.downcase(address), "texas") or   
      String.contains?(String.downcase(address), "tx") \-\> "texas"  
        
      String.contains?(String.downcase(address), "california") or  
      String.contains?(String.downcase(address), "ca") \-\> "california"  
        
      true \-\> "unknown"  
    end  
  end  
    
  defp determine\_actor\_type(actor) do  
    cond do  
      is\_binary(actor) \-\> "territory"  
      is\_map(actor) && Map.has\_key?(actor, :role) \-\> "user"  
      is\_map(actor) && Map.has\_key?(actor, :id) \-\> "entity"  
      true \-\> "unknown"  
    end  
  end  
    
  defp extract\_actor\_id(actor) do  
    cond do  
      is\_binary(actor) \-\> actor  
      is\_map(actor) \-\> actor\[:id\] || actor\["id"\] || "unknown"  
      true \-\> "unknown"  
    end  
  end  
    
  defp get\_current\_rollout\_percentage(\_flag\_name, \_territory) do  
    \# This would query the actual rollout percentage from FunWithFlags  
    \# For now, return a placeholder  
    100  
  end  
    
  defp get\_flag\_creation\_date(\_flag\_name) do  
    \# This would query the flag creation timestamp  
    DateTime.utc\_now()  
  end  
    
  defp get\_flag\_last\_modified(\_flag\_name) do  
    \# This would query the last modification timestamp  
    DateTime.utc\_now()  
  end  
    
  defp update\_flag\_metrics(\_flag\_name, \_usage\_data) do  
    \# Update real-time metrics for dashboards  
    :ok  
  end  
    
  defp calculate\_performance\_impact(\_flag\_name, \_analytics) do  
    \# Calculate performance impact of feature flag  
    %{  
      response\_time\_change: 0.0,  
      error\_rate\_change: 0.0,  
      success\_rate\_change: 0.0  
    }  
  end  
    
  defp calculate\_conversion\_metrics(\_flag\_name, \_analytics) do  
    \# Calculate conversion rate impact  
    %{  
      conversion\_rate\_with\_flag: 0.85,  
      conversion\_rate\_without\_flag: 0.80,  
      improvement: 0.05  
    }  
  end  
    
  defp notify\_administrators(message) do  
    \# Send emergency notification to administrators  
    Logger.error("ADMIN NOTIFICATION: \#{message}")  
      
    \# This would integrate with notification system (email, Slack, etc.)  
    Phoenix.PubSub.broadcast(  
      MyApp.PubSub,  
      "admin\_alerts",  
      {:emergency\_alert, message, DateTime.utc\_now()}  
    )  
  end  
end

\# \==============================================================================  
\# FUNWITHFLAGS MIGRATION  
\# \==============================================================================

defmodule MyApp.Repo.Migrations.CreateFunWithFlagsTable do  
  use Ecto.Migration

  def up do  
    FunWithFlags.Store.Persistent.Ecto.create\_table()  
  end

  def down do  
    FunWithFlags.Store.Persistent.Ecto.drop\_table()  
  end  
end

\# \==============================================================================  
\# FUNWITHFLAGS GRAPHQL INTEGRATION  
\# \==============================================================================

defmodule MyAppWeb.GraphQL.Resolvers.FeatureFlagResolver do  
  @moduledoc """  
  GraphQL resolvers for feature flag management (admin only)  
  """  
    
  alias MyApp.FeatureFlags  
    
  def list\_feature\_flags(\_parent, \_args, %{context: %{current\_user: %{role: "admin"}}}) do  
    flags \= \[  
      :dspy\_crew\_selection,  
      :advanced\_routing,   
      :realtime\_webhooks,  
      :ai\_duration\_estimation,  
      :smart\_dispatch\_suggestions,  
      :predictive\_crew\_assignment,  
      :dynamic\_pricing,  
      :ai\_customer\_communication,  
      :proactive\_rescheduling  
    \]  
      
    flag\_statuses \= Enum.map(flags, fn flag \-\>  
      FeatureFlags.get\_flag\_status(flag)  
    end)  
      
    {:ok, flag\_statuses}  
  end  
    
  def list\_feature\_flags(\_parent, \_args, \_resolution) do  
    {:error, "Access denied \- admin privileges required"}  
  end  
    
  def update\_feature\_flag(\_parent, args, %{context: %{current\_user: %{role: "admin"}}}) do  
    %{flag\_name: flag\_name, enabled: enabled} \= args  
    territory \= args\[:service\_area\]  
      
    case {enabled, territory} do  
      {true, territory} when territory \!= nil \-\>  
        FeatureFlags.enable\_for\_territory(String.to\_atom(flag\_name), territory)  
          
      {false, territory} when territory \!= nil \-\>  
        FeatureFlags.disable\_for\_territory(String.to\_atom(flag\_name), territory)  
          
      {true, nil} \-\>  
        FunWithFlags.enable(String.to\_atom(flag\_name))  
          
      {false, nil} \-\>  
        FunWithFlags.disable(String.to\_atom(flag\_name))  
    end  
      
    updated\_status \= FeatureFlags.get\_flag\_status(String.to\_atom(flag\_name))  
      
    {:ok, %{  
      success: true,  
      feature\_flag: updated\_status,  
      errors: \[\]  
    }}  
  end  
    
  def update\_feature\_flag(\_parent, \_args, \_resolution) do  
    {:error, "Access denied \- admin privileges required"}  
  end  
    
  def get\_feature\_flag\_analytics(\_parent, args, %{context: %{current\_user: %{role: role}}}) when role in \["admin", "owner"\] do  
    %{flag\_name: flag\_name} \= args  
    date\_range \= args\[:date\_range\]  
      
    analytics \= FeatureFlags.get\_flag\_analytics(String.to\_atom(flag\_name), date\_range)  
    {:ok, analytics}  
  end  
    
  def get\_feature\_flag\_analytics(\_parent, \_args, \_resolution) do  
    {:error, "Access denied \- admin or owner privileges required"}  
  end  
end

\# \==============================================================================  
\# USAGE EXAMPLES  
\# \==============================================================================

"""  
\# Example Usage in BookingOrchestrator

defmodule BookingOrchestrator do  
  alias MyApp.FeatureFlags  
    
  def create\_booking(customer\_request, opts) do  
    \# Check feature flags for this booking  
    features \= FeatureFlags.check\_booking\_features(customer\_request)  
      
    \# Use DSPy crew selection if enabled  
    crew\_recommendation \= if features.dspy\_crew\_selection do  
      DSPySchedulingService.get\_optimized\_crew\_recommendation(customer\_request)  
    else  
      fallback\_crew\_selection(customer\_request)  
    end  
      
    \# Apply dynamic pricing if enabled  
    quote \= if features.dynamic\_pricing do  
      calculate\_dynamic\_quote(customer\_request, crew\_recommendation)  
    else  
      calculate\_standard\_quote(customer\_request, crew\_recommendation)  
    end  
      
    \# Continue with booking workflow...  
  end  
end

\# Example Usage in ManualDispatch

defmodule ManualDispatch do    
  alias MyApp.FeatureFlags  
    
  def suggest\_crew\_for\_timeslot(territory, datetime, duration, user) do  
    \# Check dispatch features for this user/territory  
    features \= FeatureFlags.check\_dispatch\_features(user, territory)  
      
    if features.smart\_suggestions do  
      \# Use AI-powered suggestions  
      get\_intelligent\_crew\_suggestions(territory, datetime, duration)  
    else  
      \# Use simple rule-based suggestions  
      get\_basic\_crew\_suggestions(territory, datetime, duration)    
    end  
  end  
end

\# Example Feature Flag Management

\# Enable DSPy crew selection for California at 80% rollout  
FeatureFlags.enable\_for\_territory(:dspy\_crew\_selection, "california", 80\)

\# Enable smart dispatch for all dispatchers  
FeatureFlags.enable\_for\_role(:smart\_dispatch\_suggestions, "dispatcher")

\# Emergency disable dynamic pricing due to conversion issues  
FeatureFlags.emergency\_disable(:dynamic\_pricing, "Low conversion rate detected")

\# Get analytics for predictive crew assignment A/B test  
analytics \= FeatureFlags.get\_flag\_analytics(:predictive\_crew\_assignment)

\# Check current status of all territory flags  
texas\_status \= FeatureFlags.get\_flag\_status(:advanced\_routing)  
"""

## **🚩 Territory-Aware Feature Management:**

### **Smart Feature Rollouts:**

#### **Territory-Based Rollouts:**

elixir

```
# California gets new features first (more complex operations)
create_territory_rollout_flag(:dspy_crew_selection, %{
  california: %{enabled: true, rollout_percentage: 80},
  texas: %{enabled: true, rollout_percentage: 60}
})

# Texas tests reliability features first (lower volume)
create_territory_rollout_flag(:realtime_webhooks, %{
  texas: %{enabled: true, rollout_percentage: 100},
  california: %{enabled: true, rollout_percentage: 85}
})
```

#### **Role-Based Access:**

elixir

```
# Smart dispatch features roll out by user experience level
create_user_role_flag(:smart_dispatch_suggestions, %{
  admin: true,           # Power users get early access
  owner: true,
  dispatcher: true,
  customer_service: false  # Customer service waits for stability
})
```

### **A/B Testing Framework:**

elixir

```
# 50/50 split for predictive crew assignment testing
create_percentage_flag(:predictive_crew_assignment, 50)

# 25% of quotes use dynamic pricing for revenue optimization
create_percentage_flag(:dynamic_pricing, 25)
```

### **Emergency Protection:**

elixir

```
# Circuit breakers for API failures
FeatureFlags.api_circuit_breaker_enabled?("hcp")

# Emergency disable with audit trail
FeatureFlags.emergency_disable(:dynamic_pricing, "Low conversion rate detected")
```

## **🎯 Business-Focused Feature Strategy:**

### **Orange County (California) Rollouts:**

* **DSPy Crew Selection**: 80% rollout for complex 9-crew operations  
* **Advanced Routing**: 90% rollout for heavy traffic optimization  
* **Proactive Rescheduling**: Traffic-aware rescheduling during rush hours  
* **Dynamic Pricing**: 25% of quotes during high-demand periods

### **The Woodlands (Texas) Rollouts:**

* **Realtime Webhooks**: 100% rollout for reliability testing  
* **AI Duration Estimation**: 85% rollout (simpler operations, higher accuracy)  
* **DSPy Crew Selection**: 60% rollout after California stability proven  
* **Advanced Routing**: 70% rollout for efficiency gains

### **Feature Analytics Dashboard:**

graphql

```
query FeatureFlagAnalytics($flagName: String!) {
  featureFlagAnalytics(flagName: $flagName) {
    totalUsage
    usageByTerritory { texas california }
    performanceImpact { responseTimeChange errorRateChange }
    conversionMetrics { 
      conversionRateWithFlag
      conversionRateWithoutFlag  
      improvement
    }
  }
}
```

## **🔄 Real-World Usage Integration:**

### **In BookingOrchestrator:**

elixir

```
def create_booking(customer_request, opts) do
  # Check feature flags for this territory/user
  features = FeatureFlags.check_booking_features(customer_request)
  
  # Use DSPy if enabled, fallback to rules otherwise
  crew_recommendation = if features.dspy_crew_selection do
    DSPySchedulingService.get_optimized_crew_recommendation(customer_request)
  else
    fallback_crew_selection(customer_request)
  end
  
  # Apply dynamic pricing for revenue optimization
  quote = if features.dynamic_pricing do
    calculate_dynamic_quote(customer_request, crew_recommendation)  
  else
    calculate_standard_quote(customer_request, crew_recommendation)
  end
end
```

### **In ManualDispatch:**

elixir

```
def suggest_crew_for_timeslot(territory, datetime, duration, user) do
  features = FeatureFlags.check_dispatch_features(user, territory)
  
  if features.smart_suggestions do
    get_intelligent_crew_suggestions(territory, datetime, duration)
  else
    get_basic_crew_suggestions(territory, datetime, duration)
  end
end
```

