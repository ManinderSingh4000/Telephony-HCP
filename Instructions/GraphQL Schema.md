 \=======================================================================  
\# COMPLETE GRAPHQL SCHEMA \- TERRITORY-AWARE BOOKING SYSTEM  
\========================================================================

defmodule MyAppWeb.GraphQL.Schema do  
  @moduledoc """  
  Complete GraphQL schema for AI-first booking system with territory isolation.  
    
  Features:  
  \- Territory-specific queries and mutations (TX vs CA)  
  \- Real-time subscriptions for live updates  
  \- Complete booking workflow operations  
  \- Manual dispatch with intelligent suggestions  
  \- Crew management and scheduling  
  \- Performance analytics per territory  
  \- Audit trail queries  
  """  
    
  use Absinthe.Schema  
    
  import\_types MyAppWeb.GraphQL.Types.{  
    BookingTypes,  
    CrewTypes,  
    CustomerTypes,  
    ScheduleTypes,  
    AnalyticsTypes,  
    AuditTypes  
  }  
    
  \========================================================================  
  \# ROOT QUERY TYPE  
\========================================================================  
    
  query do  
    \========================================================================  
    \# BOOKING QUERIE  
\========================================================================  
      
    @desc "Get list of bookings with filtering and territory isolation"  
    field :bookings, list\_of(:booking) do  
      arg :filter, :booking\_filter  
      arg :service\_area, :service\_area\_enum  
      arg :date\_range, :date\_range\_input  
      arg :status, list\_of(:booking\_status\_enum)  
      arg :limit, :integer, default\_value: 50  
      arg :offset, :integer, default\_value: 0  
        
      resolve \&BookingResolver.list\_bookings/3  
        
      middleware Absinthe.Middleware.Dataloader, MyApp.Bookings  
    end  
      
    @desc "Get single booking by ID"  
    field :booking, :booking do  
      arg :id, non\_null(:id)  
        
      resolve \&BookingResolver.get\_booking/3  
        
      middleware Absinthe.Middleware.Dataloader, MyApp.Bookings  
    end  
      
    @desc "Get booking progress for active booking workflows"  
    field :booking\_progress, :booking\_progress do  
      arg :booking\_id, non\_null(:id)  
        
      resolve \&BookingResolver.get\_booking\_progress/3  
    end  
      
    \========================================================================  
    \# CREW QUERIES  
\========================================================================  
      
    @desc "Get crews filtered by service area"  
    field :crews, list\_of(:crew) do  
      arg :service\_area, :service\_area\_enum  
      arg :active\_only, :boolean, default\_value: true  
      arg :with\_availability, :boolean, default\_value: false  
        
      resolve \&CrewResolver.list\_crews/3  
    end  
      
    @desc "Get single crew with details"  
    field :crew, :crew do  
      arg :id, non\_null(:id)  
      arg :include\_schedule, :boolean, default\_value: false  
      arg :schedule\_date, :date  
        
      resolve \&CrewResolver.get\_crew/3  
    end  
      
    @desc "Get crew schedule for specific date"  
    field :crew\_schedule, :crew\_schedule do  
      arg :crew\_id, non\_null(:id)  
      arg :date, non\_null(:date)  
        
      resolve \&CrewResolver.get\_schedule/3  
    end  
      
    @desc "Get crew performance metrics"  
    field :crew\_performance, :crew\_performance\_metrics do  
      arg :crew\_id, non\_null(:id)  
      arg :date\_range, non\_null(:date\_range\_input)  
      arg :include\_comparisons, :boolean, default\_value: false  
        
      resolve \&CrewResolver.get\_performance\_metrics/3  
    end  
      
    \========================================================================  
    \# MANUAL DISPATCH QUERIES   \========================================================================  
      
    @desc "Get intelligent crew suggestions for manual dispatch"  
    field :crew\_suggestions, list\_of(:crew\_suggestion) do  
      arg :territory, non\_null(:service\_area\_enum)  
      arg :customer\_address, non\_null(:string)  
      arg :service\_type, non\_null(:string)  
      arg :preferred\_datetime, non\_null(:datetime)  
      arg :duration\_minutes, non\_null(:integer)  
      arg :max\_suggestions, :integer, default\_value: 5  
        
      resolve \&ManualDispatchResolver.suggest\_crews/3  
    end  
      
    @desc "Get timeslot suggestions for specific crew"  
    field :timeslot\_suggestions, list\_of(:timeslot\_suggestion) do  
      arg :crew\_id, non\_null(:id)  
      arg :date, non\_null(:date)  
      arg :duration\_minutes, non\_null(:integer)  
      arg :preferred\_time\_range, :time\_range\_input  
        
      resolve \&ManualDispatchResolver.suggest\_timeslots/3  
    end  
      
    @desc "Get customer with booking history and context"  
    field :customer\_with\_context, :customer\_with\_context do  
      arg :customer\_id, :id  
      arg :phone, :string  
      arg :email, :string  
        
      resolve \&ManualDispatchResolver.get\_customer\_with\_context/3  
    end  
      
    @desc "Calculate ETA window for crew to customer address"  
    field :eta\_calculation, :eta\_calculation do  
      arg :crew\_id, non\_null(:id)  
      arg :customer\_address, non\_null(:string)  
      arg :appointment\_time, non\_null(:datetime)  
        
      resolve \&ManualDispatchResolver.calculate\_eta/3  
    end  
      
  \========================================================================  
    \# SCHEDULE & AVAILABILITY QUERIES \========================================================================  
      
    @desc "Check availability across multiple crews"  
    field :multi\_crew\_availability, list\_of(:crew\_availability) do  
      arg :service\_area, non\_null(:service\_area\_enum)  
      arg :date\_range, non\_null(:date\_range\_input)  
      arg :duration\_minutes, non\_null(:integer)  
      arg :crew\_ids, list\_of(:id)  
        
      resolve \&ScheduleResolver.check\_multi\_crew\_availability/3  
    end  
      
    @desc "Get time slot inventory for crew on date"  
    field :time\_slot\_inventory, list\_of(:time\_slot) do  
      arg :crew\_id, non\_null(:id)  
      arg :date, non\_null(:date)  
      arg :include\_blocked, :boolean, default\_value: false  
        
      resolve \&ScheduleResolver.get\_time\_slot\_inventory/3  
    end  
      
    @desc "Get crew time off events"  
    field :crew\_time\_off, list\_of(:time\_off\_event) do  
      arg :crew\_id, :id  
      arg :service\_area, :service\_area\_enum  
      arg :date\_range, :date\_range\_input  
        
      resolve \&ScheduleResolver.get\_crew\_time\_off/3  
    end  
      
    \# \==============================================================================  
    \# ROUTE OPTIMIZATION QUERIES  
    \# \==============================================================================  
      
    @desc "Get optimized daily routes for territory"  
    field :daily\_routes, list\_of(:route\_summary) do  
      arg :service\_area, non\_null(:service\_area\_enum)  
      arg :date, non\_null(:date)  
      arg :include\_optimization\_details, :boolean, default\_value: false  
        
      resolve \&RouteResolver.get\_daily\_routes/3  
    end  
      
    @desc "Get route optimization history and performance"  
    field :route\_optimization\_history, list\_of(:route\_optimization\_result) do  
      arg :service\_area, non\_null(:service\_area\_enum)  
      arg :date\_range, non\_null(:date\_range\_input)  
      arg :crew\_id, :id  
        
      resolve \&RouteResolver.get\_optimization\_history/3  
    end  
      
    \# \==============================================================================  
    \# ANALYTICS QUERIES  
    \# \==============================================================================  
      
    @desc "Territory summary analytics"  
    field :territory\_analytics, :territory\_analytics do  
      arg :service\_area, non\_null(:service\_area\_enum)  
      arg :date\_range, non\_null(:date\_range\_input)  
      arg :include\_forecasts, :boolean, default\_value: false  
        
      resolve \&AnalyticsResolver.territory\_summary/3  
    end  
      
    @desc "Booking conversion metrics"  
    field :booking\_conversion\_metrics, :booking\_conversion\_metrics do  
      arg :service\_area, :service\_area\_enum  
      arg :date\_range, non\_null(:date\_range\_input)  
      arg :breakdown\_by, :conversion\_breakdown\_enum  
        
      resolve \&AnalyticsResolver.booking\_conversion\_metrics/3  
    end  
      
    @desc "Revenue analytics per territory"  
    field :revenue\_analytics, :revenue\_analytics do  
      arg :service\_area, non\_null(:service\_area\_enum)  
      arg :date\_range, non\_null(:date\_range\_input)  
      arg :group\_by, :revenue\_group\_by\_enum, default\_value: :daily  
        
      resolve \&AnalyticsResolver.revenue\_analytics/3  
    end  
      
    @desc "AI performance metrics \- how well AI booking vs manual"  
    field :ai\_performance\_metrics, :ai\_performance\_metrics do  
      arg :service\_area, :service\_area\_enum  
      arg :date\_range, non\_null(:date\_range\_input)  
        
      resolve \&AnalyticsResolver.ai\_performance\_metrics/3  
    end  
      
    \# \==============================================================================  
    \# AUDIT & COMPLIANCE QUERIES  
    \# \==============================================================================  
      
    @desc "Audit trail for specific entity"  
    field :audit\_trail, list\_of(:audit\_event) do  
      arg :entity\_type, non\_null(:audit\_entity\_type\_enum)  
      arg :entity\_id, non\_null(:string)  
      arg :date\_range, :date\_range\_input  
      arg :actor\_type, :audit\_actor\_type\_enum  
      arg :limit, :integer, default\_value: 100  
        
      resolve \&AuditResolver.get\_audit\_trail/3  
    end  
      
    @desc "User activity log"  
    field :user\_activity, list\_of(:audit\_event) do  
      arg :user\_id, non\_null(:string)  
      arg :date\_range, non\_null(:date\_range\_input)  
      arg :action\_types, list\_of(:audit\_action\_type\_enum)  
        
      resolve \&AuditResolver.get\_user\_activity/3  
    end  
      
    @desc "System health and webhook processing status"  
    field :system\_health, :system\_health do  
      resolve \&SystemResolver.get\_system\_health/3  
    end  
      
    \# \==============================================================================  
    \# WEBHOOK & INTEGRATION QUERIES  
    \# \==============================================================================  
      
    @desc "Webhook processing status"  
    field :webhook\_processing\_status, list\_of(:webhook\_event\_status) do  
      arg :date\_range, :date\_range\_input  
      arg :event\_type, :string  
      arg :status, :webhook\_status\_enum  
      arg :service\_area, :service\_area\_enum  
        
      resolve \&WebhookResolver.get\_webhook\_status/3  
    end  
  end  
    
  \# \==============================================================================  
  \# ROOT MUTATION TYPE  
  \# \==============================================================================  
    
  mutation do  
    \# \==============================================================================  
    \# BOOKING MUTATIONS  
    \# \==============================================================================  
      
    @desc "Create AI-powered booking with intelligent crew selection"  
    field :create\_booking, :booking\_result do  
      arg :input, non\_null(:booking\_input)  
        
      resolve \&BookingResolver.create\_booking/3  
        
      middleware \&build\_context/2  
    end  
      
    @desc "Create manual booking with human override"  
    field :create\_manual\_booking, :booking\_result do  
      arg :input, non\_null(:manual\_booking\_input)  
        
      resolve \&BookingResolver.create\_manual\_booking/3  
    end  
      
    @desc "Reschedule existing booking"  
    field :reschedule\_booking, :booking\_result do  
      arg :booking\_id, non\_null(:id)  
      arg :new\_datetime, non\_null(:datetime)  
      arg :reason, :string  
      arg :notify\_customer, :boolean, default\_value: true  
        
      resolve \&BookingResolver.reschedule\_booking/3  
    end  
      
    @desc "Cancel booking"  
    field :cancel\_booking, :booking\_result do  
      arg :booking\_id, non\_null(:id)  
      arg :reason, non\_null(:string)  
      arg :refund\_amount, :decimal  
      arg :notify\_customer, :boolean, default\_value: true  
        
      resolve \&BookingResolver.cancel\_booking/3  
    end  
      
    @desc "Update booking details"  
    field :update\_booking, :booking\_result do  
      arg :booking\_id, non\_null(:id)  
      arg :updates, non\_null(:booking\_update\_input)  
        
      resolve \&BookingResolver.update\_booking/3  
    end  
      
    \# \==============================================================================  
    \# MANUAL DISPATCH MUTATIONS  
    \# \==============================================================================  
      
    @desc "Create manual job with intelligent suggestions"  
    field :create\_manual\_job, :manual\_job\_result do  
      arg :input, non\_null(:manual\_job\_input)  
        
      resolve \&ManualDispatchResolver.create\_manual\_job/3  
    end  
      
    @desc "Assign crew to existing job"  
    field :assign\_crew\_to\_job, :crew\_assignment\_result do  
      arg :job\_id, non\_null(:string)  \# HCP job ID  
      arg :crew\_id, non\_null(:id)  
      arg :scheduled\_start, non\_null(:datetime)  
      arg :estimated\_duration, non\_null(:integer)  
        
      resolve \&ManualDispatchResolver.assign\_crew\_to\_job/3  
    end  
      
    \# \==============================================================================  
    \# CREW MANAGEMENT MUTATIONS  
    \# \==============================================================================  
      
    @desc "Create new crew pair"  
    field :create\_crew\_pair, :crew\_result do  
      arg :input, non\_null(:crew\_pair\_input)  
        
      resolve \&CrewResolver.create\_crew\_pair/3  
    end  
      
    @desc "Update crew information"  
    field :update\_crew, :crew\_result do  
      arg :crew\_id, non\_null(:id)  
      arg :updates, non\_null(:crew\_update\_input)  
        
      resolve \&CrewResolver.update\_crew/3  
    end  
      
    @desc "Set crew time off"  
    field :set\_crew\_time\_off, :time\_off\_result do  
      arg :input, non\_null(:crew\_time\_off\_input)  
        
      resolve \&CrewResolver.set\_time\_off/3  
    end  
      
    @desc "Update crew home address for routing"  
    field :update\_crew\_home\_address, :crew\_result do  
      arg :crew\_id, non\_null(:id)  
      arg :new\_address, non\_null(:string)  
        
      resolve \&CrewResolver.update\_home\_address/3  
    end  
      
    \# \==============================================================================  
    \# SCHEDULE MUTATIONS  
    \# \==============================================================================  
      
    @desc "Block time slots for crew"  
    field :block\_time\_slots, :time\_slot\_result do  
      arg :crew\_id, non\_null(:id)  
      arg :start\_datetime, non\_null(:datetime)  
      arg :end\_datetime, non\_null(:datetime)  
      arg :reason, non\_null(:string)  
        
      resolve \&ScheduleResolver.block\_time\_slots/3  
    end  
      
    @desc "Generate daily time slot inventory"  
    field :generate\_daily\_inventory, :inventory\_generation\_result do  
      arg :crew\_id, non\_null(:id)  
      arg :date, non\_null(:date)  
      arg :force\_regenerate, :boolean, default\_value: false  
        
      resolve \&ScheduleResolver.generate\_daily\_inventory/3  
    end  
      
    \# \==============================================================================  
    \# ROUTE OPTIMIZATION MUTATIONS  
    \# \==============================================================================  
      
    @desc "Trigger route optimization for territory"  
    field :optimize\_territory\_routes, :route\_optimization\_result do  
      arg :service\_area, non\_null(:service\_area\_enum)  
      arg :date, non\_null(:date)  
      arg :force\_recalculation, :boolean, default\_value: false  
        
      resolve \&RouteResolver.optimize\_routes/3  
    end  
      
    @desc "Override route optimization with manual route"  
    field :set\_manual\_route, :route\_override\_result do  
      arg :crew\_id, non\_null(:id)  
      arg :date, non\_null(:date)  
      arg :job\_sequence, non\_null(list\_of(:string))  \# HCP job IDs in order  
        
      resolve \&RouteResolver.set\_manual\_route/3  
    end  
      
    \# \==============================================================================  
    \# CUSTOMER MUTATIONS  
    \# \==============================================================================  
      
    @desc "Create customer with AI context"  
    field :create\_customer\_with\_context, :customer\_result do  
      arg :input, non\_null(:customer\_input)  
        
      resolve \&CustomerResolver.create\_customer\_with\_context/3  
    end  
      
    @desc "Update customer preferences and context"  
    field :update\_customer\_context, :customer\_result do  
      arg :customer\_id, non\_null(:string)  
      arg :preferences, :customer\_preferences\_input  
      arg :notes, :string  
        
      resolve \&CustomerResolver.update\_customer\_context/3  
    end  
      
    \# \==============================================================================  
    \# SYSTEM MUTATIONS  
    \# \==============================================================================  
      
    @desc "Retry failed webhook processing"  
    field :retry\_webhook\_processing, :webhook\_retry\_result do  
      arg :webhook\_id, non\_null(:string)  
        
      resolve \&WebhookResolver.retry\_webhook\_processing/3  
    end  
      
    @desc "Trigger DSPy model retraining"  
    field :trigger\_dspy\_retraining, :dspy\_retraining\_result do  
      arg :service\_area, :service\_area\_enum  
      arg :force\_retrain, :boolean, default\_value: false  
        
      resolve \&AIResolver.trigger\_dspy\_retraining/3  
    end  
      
    @desc "Update feature flag configuration"  
    field :update\_feature\_flag, :feature\_flag\_result do  
      arg :flag\_name, non\_null(:string)  
      arg :enabled, non\_null(:boolean)  
      arg :service\_area, :service\_area\_enum  
        
      resolve \&SystemResolver.update\_feature\_flag/3  
    end  
  end  
    
  \# \==============================================================================  
  \# ROOT SUBSCRIPTION TYPE  
  \# \==============================================================================  
    
  subscription do  
    \# \==============================================================================  
    \# BOOKING SUBSCRIPTIONS  
    \# \==============================================================================  
      
    @desc "Real-time booking progress updates"  
    field :booking\_updates, :booking\_progress\_update do  
      arg :booking\_id, :id  
      arg :service\_area, :service\_area\_enum  
        
      config fn args, %{context: %{current\_user: user}} \-\>  
        case args do  
          %{booking\_id: booking\_id} \-\>   
            {:ok, topic: "booking\_updates:\#{booking\_id}"}  
            
          %{service\_area: service\_area} \-\>   
            {:ok, topic: "territory\_bookings:\#{service\_area}"}  
            
          \_ \-\>   
            {:ok, topic: "all\_bookings"}  
        end  
      end  
    end  
      
    @desc "Booking status changes"  
    field :booking\_status\_changes, :booking\_status\_change do  
      arg :service\_area, :service\_area\_enum  
        
      config fn args, \_info \-\>  
        case args do  
          %{service\_area: service\_area} \-\>   
            {:ok, topic: "booking\_status:\#{service\_area}"}  
          \_ \-\>   
            {:ok, topic: "booking\_status:all"}  
        end  
      end  
    end  
      
    \# \==============================================================================  
    \# CREW SCHEDULE SUBSCRIPTIONS  
    \# \==============================================================================  
      
    @desc "Real-time crew schedule updates"  
    field :crew\_schedule\_updates, :crew\_schedule\_update do  
      arg :crew\_id, :id  
      arg :service\_area, :service\_area\_enum  
        
      config fn args, \_info \-\>  
        case args do  
          %{crew\_id: crew\_id} \-\>   
            {:ok, topic: "crew\_schedule:\#{crew\_id}"}  
            
          %{service\_area: service\_area} \-\>   
            {:ok, topic: "territory\_schedules:\#{service\_area}"}  
            
          \_ \-\>   
            {:ok, topic: "all\_schedules"}  
        end  
      end  
    end  
      
    @desc "Time slot availability changes"  
    field :availability\_updates, :availability\_update do  
      arg :service\_area, non\_null(:service\_area\_enum)  
      arg :date, :date  
        
      config fn args, \_info \-\>  
        topic \= case args do  
          %{service\_area: area, date: date} \-\>   
            "availability:\#{area}:\#{Date.to\_string(date)}"  
          %{service\_area: area} \-\>   
            "availability:\#{area}"  
        end  
          
        {:ok, topic: topic}  
      end  
    end  
      
    \# \==============================================================================  
    \# ROUTE OPTIMIZATION SUBSCRIPTIONS  
    \# \==============================================================================  
      
    @desc "Route optimization progress and results"  
    field :route\_optimization\_updates, :route\_optimization\_update do  
      arg :service\_area, non\_null(:service\_area\_enum)  
        
      config fn args, \_info \-\>  
        {:ok, topic: "route\_optimization:\#{args.service\_area}"}  
      end  
    end  
      
    \# \==============================================================================  
    \# SYSTEM HEALTH SUBSCRIPTIONS  
    \# \==============================================================================  
      
    @desc "System health and performance monitoring"  
    field :system\_health\_updates, :system\_health\_update do  
      config fn \_args, %{context: %{current\_user: %{role: role}}} \-\>  
        if role in \["admin", "owner"\] do  
          {:ok, topic: "system\_health"}  
        else  
          {:error, "Unauthorized"}  
        end  
      end  
    end  
      
    @desc "Webhook processing status updates"  
    field :webhook\_processing\_updates, :webhook\_processing\_update do  
      arg :service\_area, :service\_area\_enum  
        
      config fn args, %{context: %{current\_user: %{role: role}}} \-\>  
        if role in \["admin", "owner"\] do  
          topic \= case args do  
            %{service\_area: area} \-\> "webhook\_processing:\#{area}"  
            \_ \-\> "webhook\_processing:all"  
          end  
          {:ok, topic: topic}  
        else  
          {:error, "Unauthorized"}  
        end  
      end  
    end  
      
    \# \==============================================================================  
    \# TERRITORY-SPECIFIC SUBSCRIPTIONS  
    \# \==============================================================================  
      
    @desc "All territory updates for dashboard"  
    field :territory\_updates, :territory\_update do  
      arg :service\_area, non\_null(:service\_area\_enum)  
        
      config fn args, \_info \-\>  
        {:ok, topic: "territory:\#{args.service\_area}"}  
      end  
    end  
  end  
    
  \# \==============================================================================  
  \# ENUMS  
  \# \==============================================================================  
    
  enum :service\_area\_enum do  
    description "Service area territories"  
      
    value :texas, description: "The Woodlands, TX \- 3 crews, light traffic"  
    value :california, description: "Orange County, CA \- 9 crews, heavy traffic"  
  end  
    
  enum :booking\_status\_enum do  
    value :pending  
    value :confirmed  
    value :in\_progress  
    value :completed  
    value :cancelled  
    value :rescheduled  
  end  
    
  enum :webhook\_status\_enum do  
    value :pending  
    value :processing  
    value :completed  
    value :failed  
  end  
    
  enum :audit\_entity\_type\_enum do  
    value :booking  
    value :crew  
    value :customer  
    value :time\_slot  
    value :route  
    value :webhook  
  end  
    
  enum :audit\_actor\_type\_enum do  
    value :ai\_agent  
    value :owner  
    value :customer  
    value :system  
    value :webhook  
  end  
    
  enum :audit\_action\_type\_enum do  
    value :created  
    value :updated  
    value :cancelled  
    value :rescheduled  
    value :completed  
    value :assigned  
  end  
    
  enum :conversion\_breakdown\_enum do  
    value :daily  
    value :weekly  
    value :by\_source  
    value :by\_service\_type  
  end  
    
  enum :revenue\_group\_by\_enum do  
    value :daily  
    value :weekly  
    value :monthly  
    value :by\_crew  
    value :by\_service\_type  
  end  
    
  \# \==============================================================================  
  \# CONTEXT BUILDER  
  \# \==============================================================================  
    
  defp build\_context(resolution, \_config) do  
    \# Add territory isolation context  
    resolution  
    |\> Map.put(:context, Map.put(resolution.context, :territory\_aware, true))  
  end  
    
  \# \==============================================================================  
  \# MIDDLEWARE CONFIGURATION  
  \# \==============================================================================  
    
  def middleware(middleware, field, object) do  
    \# Add territory filtering middleware for all queries  
    middleware \= case object.identifier do  
      :query \-\>   
        \[Absinthe.Middleware.Dataloader | middleware\]  
        
      :mutation \-\>   
        \[MyAppWeb.Middleware.AuditLogger | middleware\] \++   
        \[MyAppWeb.Middleware.TerritoryValidator | middleware\]  
        
      \_ \-\>   
        middleware  
    end  
      
    \# Add rate limiting for mutations  
    case field.identifier do  
      field when field in \[:create\_booking, :create\_manual\_booking\] \-\>  
        \[MyAppWeb.Middleware.RateLimit | middleware\]  
        
      \_ \-\>   
        middleware  
    end  
  end  
    
  def plugins do  
    \[Absinthe.Middleware.Dataloader | Absinthe.Plugin.defaults()\]  
  end  
    
  def dataloader() do  
    Dataloader.new()  
    |\> Dataloader.add\_source(MyApp.Bookings, MyApp.Bookings.datasource())  
    |\> Dataloader.add\_source(MyApp.Crews, MyApp.Crews.datasource())  
    |\> Dataloader.add\_source(MyApp.Analytics, MyApp.Analytics.datasource())  
  end  
    
  def context(ctx) do  
    Map.put(ctx, :loader, dataloader())  
  end  
end

\# \==============================================================================  
\# GRAPHQL TYPE DEFINITIONS  
\# \==============================================================================

defmodule MyAppWeb.GraphQL.Types.BookingTypes do  
  use Absinthe.Schema.Notation  
    
  \# \==============================================================================  
  \# BOOKING OBJECT TYPES  
  \# \==============================================================================  
    
  object :booking do  
    field :id, non\_null(:id)  
    field :booking\_id, non\_null(:string)  
    field :status, non\_null(:booking\_status\_enum)  
    field :service\_area, non\_null(:service\_area\_enum)  
      
    field :customer, :customer do  
      resolve dataloader(MyApp.Customers)  
    end  
      
    field :crew, :crew do  
      resolve dataloader(MyApp.Crews)  
    end  
      
    field :service\_details, :service\_details  
    field :scheduling, :booking\_scheduling  
    field :pricing, :booking\_pricing  
    field :ai\_metadata, :ai\_booking\_metadata  
      
    field :created\_at, non\_null(:datetime)  
    field :updated\_at, non\_null(:datetime)  
  end  
    
  object :booking\_result do  
    field :success, non\_null(:boolean)  
    field :booking, :booking  
    field :errors, list\_of(:booking\_error)  
    field :workflow\_id, :string  
  end  
    
  object :booking\_progress do  
    field :booking\_id, non\_null(:string)  
    field :current\_step, non\_null(:string)  
    field :steps\_completed, list\_of(:string)  
    field :progress\_percentage, non\_null(:integer)  
    field :estimated\_completion, :datetime  
    field :metadata, :json  
  end  
    
  object :service\_details do  
    field :service\_type, non\_null(:string)  
    field :description, non\_null(:string)  
    field :estimated\_duration, non\_null(:integer)  
    field :special\_requirements, list\_of(:string)  
  end  
    
  object :booking\_scheduling do  
    field :preferred\_datetime, :datetime  
    field :scheduled\_datetime, :datetime  
    field :arrival\_window\_start, :datetime  
    field :arrival\_window\_end, :datetime  
    field :route\_position, :integer  
  end  
    
  object :booking\_pricing do  
    field :base\_price, non\_null(:decimal)  
    field :tax\_amount, non\_null(:decimal)  
    field :total\_amount, non\_null(:decimal)  
    field :currency, non\_null(:string)  
    field :quote\_id, :string  
  end  
    
  object :ai\_booking\_metadata do  
    field :crew\_selection\_method, :string  
    field :confidence\_score, :float  
    field :alternative\_crews, list\_of(:crew\_suggestion)  
    field :route\_optimization\_used, :boolean  
    field :ml\_predictions, :json  
  end  
    
  \# \==============================================================================  
  \# BOOKING INPUT TYPES  
  \# \==============================================================================  
    
  input\_object :booking\_input do  
    field :customer, non\_null(:customer\_input)  
    field :service\_type, non\_null(:string)  
    field :preferred\_datetime, non\_null(:datetime)  
    field :special\_requirements, list\_of(:string)  
    field :duration\_override, :integer  
    field :crew\_preference, :id  
  end  
    
  input\_object :manual\_booking\_input do  
    field :customer, non\_null(:customer\_input)  
    field :service\_type, non\_null(:string)  
    field :scheduled\_datetime, non\_null(:datetime)  
    field :crew\_id, non\_null(:id)  
    field :duration\_minutes, non\_null(:integer)  
    field :override\_ai\_suggestions, :boolean  
    field :notes, :string  
  end  
    
  input\_object :booking\_update\_input do  
    field :service\_type, :string  
    field :special\_requirements, list\_of(:string)  
    field :notes, :string  
  end  
    
  input\_object :booking\_filter do  
    field :status, :booking\_status\_enum  
    field :service\_type, :string  
    field :crew\_id, :id  
    field :customer\_id, :string  
    field :date\_from, :date  
    field :date\_to, :date  
  end  
    
  object :booking\_error do  
    field :field, :string  
    field :message, non\_null(:string)  
    field :code, :string  
  end  
end

defmodule MyAppWeb.GraphQL.Types.CrewTypes do  
  use Absinthe.Schema.Notation  
    
  object :crew do  
    field :id, non\_null(:id)  
    field :name, non\_null(:string)  
    field :service\_area, non\_null(:service\_area\_enum)  
    field :home\_address, non\_null(:string)  
    field :active, non\_null(:boolean)  
      
    field :members, list\_of(:crew\_member) do  
      resolve dataloader(MyApp.Crews)  
    end  
      
    field :current\_schedule, :crew\_schedule do  
      arg :date, :date  
      resolve \&CrewResolver.get\_current\_schedule/3  
    end  
      
    field :performance\_metrics, :crew\_performance\_metrics do  
      arg :date\_range, :date\_range\_input  
      resolve \&CrewResolver.get\_performance\_metrics/3  
    end  
      
    field :created\_at, non\_null(:datetime)  
    field :updated\_at, non\_null(:datetime)  
  end  
    
  object :crew\_member do  
    field :id, non\_null(:id)  
    field :hcp\_employee\_id, non\_null(:string)  
    field :first\_name, non\_null(:string)  
    field :last\_name, non\_null(:string)  
    field :role, non\_null(:crew\_role\_enum)  
    field :hourly\_rate, :decimal  
    field :benefits\_multiplier, :decimal  
  end  
    
  object :crew\_schedule do  
    field :crew\_id, non\_null(:id)  
    field :date, non\_null(:date)  
    field :jobs, list\_of(:scheduled\_job)  
    field :time\_off, list\_of(:time\_off\_event)  
    field :utilization\_percentage, :float  
    field :route\_optimization, :route\_summary  
  end  
    
  object :scheduled\_job do  
    field :hcp\_job\_id, non\_null(:string)  
    field :customer\_name, non\_null(:string)  
    field :customer\_address, non\_null(:string)  
    field :start\_time, non\_null(:datetime)  
    field :end\_time, non\_null(:datetime)  
    field :duration\_minutes, non\_null(:integer)  
    field :route\_position, :integer  
    field :service\_type, :string  
    field :status, :string  
  end  
    
  object :crew\_suggestion do  
    field :crew, non\_null(:crew)  
    field :confidence\_score, non\_null(:float)  
    field :travel\_time\_minutes, :integer  
    field :travel\_distance\_miles, :float  
    field :availability\_score, :float  
    field :experience\_score, :float  
    field :recommendation\_reason, :string  
  end  
    
  object :crew\_availability do  
    field :crew, non\_null(:crew)  
    field :available\_slots, list\_of(:available\_time\_slot)  
    field :utilization\_percentage, :float  
    field :next\_available\_datetime, :datetime  
  end  
    
  object :available\_time\_slot do  
    field :start\_time, non\_null(:datetime)  
    field :end\_time, non\_null(:datetime)  
    field :duration\_minutes, non\_null(:integer)  
  end  
    
  \# Input types  
  input\_object :crew\_pair\_input do  
    field :name, non\_null(:string)  
    field :service\_area, non\_null(:service\_area\_enum)  
    field :home\_address, non\_null(:string)  
    field :lead\_employee\_hcp\_id, non\_null(:string)  
    field :assistant\_employee\_hcp\_id, non\_null(:string)  
    field :lead\_hourly\_rate, :decimal  
    field :assistant\_hourly\_rate, :decimal  
  end  
    
  input\_object :crew\_update\_input do  
    field :name, :string  
    field :home\_address, :string  
    field :active, :boolean  
  end  
    
  input\_object :crew\_time\_off\_input do  
    field :crew\_id, non\_null(:id)  
    field :start\_date, non\_null(:date)  
    field :end\_date, non\_null(:date)  
    field :reason, :string  
    field :all\_day, :boolean  
  end  
    
  object :crew\_result do  
    field :success, non\_null(:boolean)  
    field :crew, :crew  
    field :errors, list\_of(:field\_error)  
  end  
    
  object :time\_off\_result do  
    field :success, non\_null(:boolean)  
    field :time\_off\_event, :time\_off\_event  
    field :errors, list\_of(:field\_error)  
  end  
    
  enum :crew\_role\_enum do  
    value :lead  
    value :assistant  
  end  
end

defmodule MyAppWeb.GraphQL.Types.CustomerTypes do  
  use Absinthe.Schema.Notation  
    
  object :customer do  
    field :id, non\_null(:string)  \# HCP customer ID  
    field :first\_name, non\_null(:string)  
    field :last\_name, non\_null(:string)  
    field :email, :string  
    field :phone, :string  
    field :addresses, list\_of(:customer\_address)  
    field :preferences, :customer\_preferences  
    field :created\_at, :datetime  
  end  
    
  object :customer\_with\_context do  
    field :customer, non\_null(:customer)  
    field :booking\_history, list\_of(:historical\_booking)  
    field :preferences, :customer\_preferences  
    field :ai\_context, :customer\_ai\_context  
    field :total\_bookings, :integer  
    field :total\_revenue, :decimal  
    field :average\_satisfaction, :float  
  end  
    
  object :customer\_address do  
    field :id, :string  
    field :street, non\_null(:string)  
    field :city, non\_null(:string)  
    field :state, non\_null(:string)  
    field :zip, non\_null(:string)  
    field :type, :string  
  end  
    
  object :customer\_preferences do  
    field :preferred\_crew\_id, :id  
    field :preferred\_time\_of\_day, :string  
    field :special\_instructions, :string  
    field :communication\_preference, :string  
    field :service\_frequency, :string  
  end  
    
  object :customer\_ai\_context do  
    field :sentiment\_score, :float  
    field :booking\_patterns, list\_of(:string)  
    field :service\_preferences, list\_of(:string)  
    field :predicted\_satisfaction, :float  
    field :churn\_risk\_score, :float  
  end  
    
  object :historical\_booking do  
    field :booking\_id, non\_null(:string)  
    field :service\_type, non\_null(:string)  
    field :scheduled\_date, non\_null(:date)  
    field :completion\_status, :string  
    field :satisfaction\_rating, :integer  
    field :crew\_name, :string  
  end  
    
  input\_object :customer\_input do  
    field :first\_name, non\_null(:string)  
    field :last\_name, non\_null(:string)  
    field :email, :string  
    field :phone, non\_null(:string)  
    field :address, non\_null(:address\_input)  
  end  
    
  input\_object :address\_input do  
    field :street, non\_null(:string)  
    field :city, non\_null(:string)  
    field :state, non\_null(:string)  
    field :zip, non\_null(:string)  
  end  
    
  input\_object :customer\_preferences\_input do  
    field :preferred\_crew\_id, :id  
    field :preferred\_time\_of\_day, :string  
    field :special\_instructions, :string  
    field :communication\_preference, :string  
  end  
    
  object :customer\_result do  
    field :success, non\_null(:boolean)  
    field :customer, :customer  
    field :errors, list\_of(:field\_error)  
  end  
end

defmodule MyAppWeb.GraphQL.Types.ScheduleTypes do  
  use Absinthe.Schema.Notation  
    
  object :time\_slot do  
    field :id, non\_null(:id)  
    field :crew\_id, non\_null(:id)  
    field :date, non\_null(:date)  
    field :start\_time, non\_null(:time)  
    field :end\_time, non\_null(:time)  
    field :duration\_minutes, non\_null(:integer)  
    field :status, non\_null(:time\_slot\_status\_enum)  
    field :slot\_type, non\_null(:time\_slot\_type\_enum)  
    field :booking\_info, :time\_slot\_booking\_info  
  end  
    
  object :time\_slot\_booking\_info do  
    field :hcp\_job\_id, :string  
    field :customer\_name, :string  
    field :customer\_address, :string  
    field :service\_type, :string  
    field :estimated\_duration, :integer  
  end  
    
  object :time\_off\_event do  
    field :id, non\_null(:id)  
    field :crew\_id, non\_null(:id)  
    field :event\_name, non\_null(:string)  
    field :start\_datetime, non\_null(:datetime)  
    field :end\_datetime, non\_null(:datetime)  
    field :all\_day, non\_null(:boolean)  
    field :recurring, non\_null(:boolean)  
    field :source, :string  
  end  
    
  object :timeslot\_suggestion do  
    field :suggested\_time, non\_null(:datetime)  
    field :confidence\_score, non\_null(:float)  
    field :reasoning, :string  
    field :alternative\_times, list\_of(:datetime)  
    field :route\_impact, :route\_impact\_analysis  
  end  
    
  object :route\_impact\_analysis do  
    field :travel\_time\_change, :integer  
    field :route\_efficiency\_score, :float  
    field :total\_jobs\_in\_route, :integer  
  end  
    
  object :eta\_calculation do  
    field :estimated\_arrival, non\_null(:datetime)  
    field :window\_start, non\_null(:datetime)  
    field :window\_end, non\_null(:datetime)  
    field :travel\_time\_minutes, :integer  
    field :confidence\_level, :string  
    field :traffic\_conditions, :string  
  end  
    
  enum :time\_slot\_status\_enum do  
    value :available  
    value :reserved  
    value :booked  
    value :blocked  
  end  
    
  enum :time\_slot\_type\_enum do  
    value :work\_hours  
    value :break  
    value :travel\_buffer  
  end  
    
  input\_object :time\_range\_input do  
    field :start\_time, non\_null(:time)  
    field :end\_time, non\_null(:time)  
  end  
    
  object :time\_slot\_result do  
    field :success, non\_null(:boolean)  
    field :time\_slots, list\_of(:time\_slot)  
    field :errors, list\_of(:field\_error)  
  end  
    
  object :inventory\_generation\_result do  
    field :success, non\_null(:boolean)  
    field :slots\_created, :integer  
    field :date, :date  
    field :crew\_id, :id  
  end  
end

\# Continue with remaining type files...  
defmodule MyAppWeb.GraphQL.Types.AnalyticsTypes do  
  use Absinthe.Schema.Notation  
    
  \# Analytics types for territory performance tracking  
  \# ... (additional analytics types would be defined here)  
end

\# \==============================================================================  
\# COMMON INPUT TYPES  
\# \==============================================================================

defmodule MyAppWeb.GraphQL.Types.CommonTypes do  
  use Absinthe.Schema.Notation  
    
  input\_object :date\_range\_input do  
    field :start\_date, non\_null(:date)  
    field :end\_date, non\_null(:date)  
  end  
    
  object :field\_error do  
    field :field, :string  
    field :message, non\_null(:string)  
    field :code, :string  
  end  
    
  scalar :datetime do  
    description "DateTime in ISO 8601 format"  
      
    serialize \&DateTime.to\_iso8601/1  
    parse \&parse\_datetime/1  
  end  
    
  scalar :date do  
    description "Date in ISO 8601 format (YYYY-MM-DD)"  
      
    serialize \&Date.to\_iso8601/1  
    parse \&parse\_date/1  
  end  
    
  scalar :time do  
    description "Time in ISO 8601 format (HH:MM:SS)"  
      
    serialize \&Time.to\_iso8601/1  
    parse \&parse\_time/1  
  end  
    
  scalar :decimal do  
    description "Decimal number"  
      
    serialize \&Decimal.to\_string/1  
    parse \&parse\_decimal/1  
  end  
    
  scalar :json do  
    description "JSON data"  
      
    serialize \&Jason.encode\!/1  
    parse \&parse\_json/1  
  end  
    
  \# Scalar parsing functions  
  defp parse\_datetime(%Absinthe.Blueprint.Input.String{value: value}) do  
    case DateTime.from\_iso8601(value) do  
      {:ok, datetime, \_} \-\> {:ok, datetime}  
      \_ \-\> :error  
    end  
  end  
    
  defp parse\_datetime(%Absinthe.Blueprint.Input.Null{}), do: {:ok, nil}  
  defp parse\_datetime(\_), do: :error  
    
  defp parse\_date(%Absinthe.Blueprint.Input.String{value: value}) do  
    case Date.from\_iso8601(value) do  
      {:ok, date} \-\> {:ok, date}  
      \_ \-\> :error  
    end  
  end  
    
  defp parse\_date(%Absinthe.Blueprint.Input.Null{}), do: {:ok, nil}  
  defp parse\_date(\_), do: :error  
    
  defp parse\_time(%Absinthe.Blueprint.Input.String{value: value}) do  
    case Time.from\_iso8601(value) do  
      {:ok, time} \-\> {:ok, time}  
      \_ \-\> :error  
    end  
  end  
    
  defp parse\_time(%Absinthe.Blueprint.Input.Null{}), do: {:ok, nil}  
  defp parse\_time(\_), do: :error  
    
  defp parse\_decimal(%Absinthe.Blueprint.Input.String{value: value}) do  
    case Decimal.parse(value) do  
      {decimal, \_} \-\> {:ok, decimal}  
      \_ \-\> :error  
    end  
  end  
    
  defp parse\_decimal(%Absinthe.Blueprint.Input.Float{value: value}) do  
    {:ok, Decimal.from\_float(value)}  
  end  
    
  defp parse\_decimal(%Absinthe.Blueprint.Input.Integer{value: value}) do  
    {:ok, Decimal.new(value)}  
  end  
    
  defp parse\_decimal(%Absinthe.Blueprint.Input.Null{}), do: {:ok, nil}  
  defp parse\_decimal(\_), do: :error  
    
  defp parse\_json(%Absinthe.Blueprint.Input.String{value: value}) do  
    case Jason.decode(value) do  
      {:ok, data} \-\> {:ok, data}  
      \_ \-\> :error  
    end  
  end  
    
  defp parse\_json(%Absinthe.Blueprint.Input.Null{}), do: {:ok, nil}  
  defp parse\_json(\_), do: :error  
end  
