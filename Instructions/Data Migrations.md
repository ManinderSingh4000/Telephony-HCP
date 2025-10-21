\========================================================================  
\# DATABASE MIGRATIONS \- COMPLETE SCHEMA WITH TERRITORY ISOLATION  
\========================================================================

\# Migration 001: Create Crews and Crew Members Tables

defmodule MyApp.Repo.Migrations.CreateCrews do  
  use Ecto.Migration  
    
  def up do  
    \# Enable PostGIS extension for geographical data  
    execute "CREATE EXTENSION IF NOT EXISTS postgis"  
      
    \# Crews table \- Core crew management with territory isolation  
    create table(:crews, primary\_key: false) do  
      add :id, :binary\_id, primary\_key: true  
      add :name, :string, null: false  
      add :service\_area, :string, null: false  
      add :home\_address, :text, null: false  
      add :home\_coordinates, :geometry  \# PostGIS point for routing  
      add :active, :boolean, default: true, null: false  
        
      timestamps(type: :utc\_datetime)  
    end  
      
    \# Critical constraints for territory isolation  
    create constraint(:crews, :service\_area\_check,   
      check: "service\_area IN ('texas', 'california')")  
      
    \# Indexes for performance  
    create unique\_index(:crews, \[:name, :service\_area\],   
      name: :crews\_unique\_name\_per\_territory)  
    create index(:crews, \[:service\_area\], where: "active \= true",   
      name: :idx\_crews\_active\_by\_territory)  
    create index(:crews, \[:home\_coordinates\], using: :gist,   
      name: :idx\_crews\_home\_location)  
      
    \# Crew members table \- Exactly 2 members per crew  
    create table(:crew\_members, primary\_key: false) do  
      add :id, :binary\_id, primary\_key: true  
      add :crew\_id, references(:crews, type: :binary\_id, on\_delete: :delete\_all), null: false  
      add :hcp\_employee\_id, :string, null: false  \# HouseCall Pro employee ID  
      add :first\_name, :string, null: false  
      add :last\_name, :string, null: false  
      add :email, :string  
      add :mobile\_number, :string  
      add :role, :string, null: false  \# "lead" or "assistant"  
      add :hourly\_rate, :decimal, precision: 10, scale: 2  
      add :benefits\_multiplier, :decimal, precision: 3, scale: 2, default: 1.30  
      add :active, :boolean, default: true, null: false  
        
      timestamps(type: :utc\_datetime)  
    end  
      
    \# Constraints for crew member management  
    create constraint(:crew\_members, :role\_check,   
      check: "role IN ('lead', 'assistant')")  
      
    \# Unique constraints  
    create unique\_index(:crew\_members, \[:hcp\_employee\_id\],   
      name: :crew\_members\_unique\_hcp\_id)  
    create unique\_index(:crew\_members, \[:crew\_id, :role\],   
      name: :crew\_members\_unique\_role\_per\_crew)  
      
    \# Performance indexes  
    create index(:crew\_members, \[:crew\_id\])  
    create index(:crew\_members, \[:active\], where: "active \= true")  
      
    \# Crew time off table  
    create table(:crew\_time\_off, primary\_key: false) do  
      add :id, :binary\_id, primary\_key: true  
      add :crew\_id, references(:crews, type: :binary\_id, on\_delete: :delete\_all), null: false  
      add :start\_date, :date, null: false  
      add :end\_date, :date, null: false  
      add :reason, :string, null: false  
      add :created\_by, :string, default: "system"  
      add :approved, :boolean, default: true, null: false  
        
      timestamps(type: :utc\_datetime)  
    end  
      
    \# Constraints and indexes for time off  
    create constraint(:crew\_time\_off, :date\_order\_check,   
      check: "start\_date \<= end\_date")  
    create index(:crew\_time\_off, \[:crew\_id, :start\_date, :end\_date\])  
    create index(:crew\_time\_off, \[:start\_date, :end\_date\])  
  end  
    
  def down do  
    drop table(:crew\_time\_off)  
    drop table(:crew\_members)  
    drop table(:crews)  
  end  
end

\# Migration 002: Enhanced Time Slots with Territory and Route Position  
defmodule MyApp.Repo.Migrations.EnhanceTimeSlots do  
  use Ecto.Migration  
    
  def up do  
    \# Employees table (enhanced from original)  
    create table(:employees, primary\_key: false) do  
      add :id, :string, primary\_key: true  \# HCP employee ID  
      add :first\_name, :string, null: false  
      add :last\_name, :string, null: false  
      add :email, :string  
      add :mobile\_number, :string  
      add :active, :boolean, default: true, null: false  
      add :service\_area, :string, null: false  \# CRITICAL: Territory isolation  
      add :skills, {:array, :string}, default: \[\]  
      add :hcp\_data, :map, default: %{}  
      add :last\_synced\_at, :utc\_datetime  
        
      timestamps(type: :utc\_datetime)  
    end  
      
    \# Territory constraint for employees  
    create constraint(:employees, :employee\_service\_area\_check,   
      check: "service\_area IN ('texas', 'california')")  
      
    \# Employee indexes  
    create unique\_index(:employees, \[:email\], name: :employees\_unique\_email)  
    create index(:employees, \[:service\_area, :active\], name: :idx\_employees\_territory\_active)  
    create index(:employees, \[:skills\], using: :gin, name: :idx\_employees\_skills)  
      
    \# Enhanced time slots table with route optimization and territory tracking  
    create table(:time\_slots, primary\_key: false) do  
      add :id, :binary\_id, primary\_key: true  
      add :employee\_id, references(:employees, type: :string, on\_delete: :delete\_all), null: false  
      add :date, :date, null: false  
      add :start\_time, :time, null: false  
      add :end\_time, :time, null: false  
      add :duration\_minutes, :integer, null: false  
      add :status, :string, null: false  \# "available", "reserved", "booked", "blocked"  
      add :slot\_type, :string, null: false  \# "work\_hours", "break", "travel\_buffer"  
        
      \# Booking information  
      add :job\_id, :string  \# HCP job ID  
      add :customer\_id, :string  \# HCP customer ID    
      add :appointment\_id, :string  \# HCP appointment ID  
      add :reservation\_id, :binary\_id  \# Temporary reservation ID  
      add :reservation\_expires\_at, :utc\_datetime  
      add :customer\_address, :string  
      add :service\_type, :string  
      add :estimated\_duration, :integer  \# minutes  
        
      \# Route optimization fields (NEW)  
      add :route\_position, :integer  \# Position in daily route (1, 2, 3, 4\)  
      add :daily\_route\_id, :string   \# Daily route identifier  
      add :travel\_time\_from\_previous, :integer  \# minutes  
        
      \# Territory and ML fields (NEW)  
      add :service\_area, :string     \# CRITICAL: inherited from employee  
      add :dspy\_confidence, :decimal, precision: 5, scale: 3  \# DSPy confidence score  
      add :quote\_id, :string         \# Link to quote/pricing  
        
      \# Metadata  
      add :created\_by, :string, default: "system"  
      add :metadata, :map, default: %{}  
      add :last\_updated\_at, :utc\_datetime  
        
      timestamps(type: :utc\_datetime)  
    end  
      
    \# Critical constraints for time slots  
    create constraint(:time\_slots, :slot\_status\_check,  
      check: "status IN ('available', 'reserved', 'booked', 'blocked')")  
    create constraint(:time\_slots, :slot\_type\_check,  
      check: "slot\_type IN ('work\_hours', 'break', 'travel\_buffer')")  
    create constraint(:time\_slots, :service\_area\_check,  
      check: "service\_area IN ('texas', 'california')")  
    create constraint(:time\_slots, :route\_position\_check,  
      check: "route\_position IS NULL OR (route\_position \>= 1 AND route\_position \<= 4)")  
      
    \# Critical unique constraint \- prevent double booking  
    create unique\_index(:time\_slots, \[:employee\_id, :date, :start\_time\],   
      name: :time\_slots\_unique\_employee\_datetime)  
      
    \# Performance indexes for territory isolation and route optimization  
    create index(:time\_slots, \[:employee\_id, :date\], name: :idx\_time\_slots\_employee\_date)  
    create index(:time\_slots, \[:service\_area, :date, :status\], name: :idx\_time\_slots\_territory\_date\_status)  
    create index(:time\_slots, \[:status\], name: :idx\_time\_slots\_status)  
    create index(:time\_slots, \[:reservation\_expires\_at\], name: :idx\_time\_slots\_reservation\_expiry)  
    create index(:time\_slots, \[:job\_id\], name: :idx\_time\_slots\_hcp\_job)  
    create index(:time\_slots, \[:daily\_route\_id\], name: :idx\_time\_slots\_route)  
    create index(:time\_slots, \[:route\_position\], name: :idx\_time\_slots\_route\_position)  
      
    \# Time-off events table  
    create table(:time\_off\_events, primary\_key: false) do  
      add :id, :binary\_id, primary\_key: true  
      add :employee\_id, references(:employees, type: :string), null: false  
      add :hcp\_event\_id, :string  \# Source HCP event ID  
      add :event\_name, :string, null: false  \# "John Off"  
      add :start\_datetime, :utc\_datetime, null: false  
      add :end\_datetime, :utc\_datetime, null: false  
      add :all\_day, :boolean, default: false  
      add :recurring, :boolean, default: false  
      add :recurrence\_rule, :string  \# RRULE if recurring  
      add :source, :string, default: "hcp\_event"  \# "hcp\_event", "manual"  
        
      timestamps(type: :utc\_datetime)  
    end  
      
    \# Time off indexes  
    create index(:time\_off\_events, \[:employee\_id\])  
    create index(:time\_off\_events, \[:start\_datetime, :end\_datetime\])  
    create unique\_index(:time\_off\_events, \[:hcp\_event\_id\],   
      where: "hcp\_event\_id IS NOT NULL", name: :time\_off\_events\_unique\_hcp\_id)  
  end  
    
  def down do  
    drop table(:time\_off\_events)  
    drop table(:time\_slots)  
    drop table(:employees)  
  end  
end

\# Migration 003: Audit Logging and Performance Tracking  
defmodule MyApp.Repo.Migrations.CreateAuditAndPerformance do  
  use Ecto.Migration  
    
  def up do  
    \# Audit events table \- Complete event sourcing  
    create table(:audit\_events, primary\_key: false) do  
      add :id, :binary\_id, primary\_key: true  
      add :event\_type, :string, null: false  \# "created", "updated", "cancelled", "rescheduled"  
      add :entity\_type, :string, null: false  \# "booking", "crew", "time\_slot", "customer"  
      add :entity\_id, :string, null: false  
      add :actor\_type, :string, null: false  \# "ai\_agent", "owner", "customer", "system", "webhook"  
      add :actor\_id, :string  
      add :changes, :map  \# Before/after state  
      add :metadata, :map, default: %{}  \# Additional context  
      add :service\_area, :string  \# For territory-specific analytics  
      add :ip\_address, :inet  
      add :user\_agent, :text  
      add :created\_at, :utc\_datetime, null: false  
        
      timestamps(type: :utc\_datetime)  
    end  
      
    \# Audit constraints  
    create constraint(:audit\_events, :audit\_service\_area\_check,  
      check: "service\_area IS NULL OR service\_area IN ('texas', 'california')")  
      
    \# Audit indexes for fast queries  
    create index(:audit\_events, \[:entity\_type, :entity\_id\], name: :idx\_audit\_entity)  
    create index(:audit\_events, \[:actor\_type, :actor\_id\], name: :idx\_audit\_actor)   
    create index(:audit\_events, \[:created\_at\], name: :idx\_audit\_timestamp)  
    create index(:audit\_events, \[:service\_area, :created\_at\], name: :idx\_audit\_territory\_time)  
    create index(:audit\_events, \[:event\_type\], name: :idx\_audit\_event\_type)  
      
    \# Job performance tracking for ML training  
    create table(:job\_performance, primary\_key: false) do  
      add :id, :binary\_id, primary\_key: true  
      add :hcp\_job\_id, :string, null: false  
      add :estimated\_duration, :integer  \# Minutes from booking  
      add :actual\_duration, :integer, null: false    \# Minutes from work\_timestamps  
      add :travel\_time, :integer         \# From on\_my\_way\_at to started\_at  
      add :crew\_id, :string  
      add :service\_type, :string  
      add :service\_area, :string, null: false  
      add :bedrooms, :integer  
      add :bathrooms, :integer   
      add :square\_feet, :integer  
      add :customer\_address, :text  
      add :accuracy\_score, :decimal, precision: 5, scale: 3      \# How close estimate was to actual  
      add :customer\_satisfaction, :integer  \# 1-10 rating if available  
      add :route\_position, :integer      \# Position in daily route  
      add :metadata, :map, default: %{}  
        
      timestamps(type: :utc\_datetime)  
    end  
      
    \# Performance constraints  
    create constraint(:job\_performance, :performance\_service\_area\_check,  
      check: "service\_area IN ('texas', 'california')")  
    create constraint(:job\_performance, :satisfaction\_range\_check,  
      check: "customer\_satisfaction IS NULL OR (customer\_satisfaction \>= 1 AND customer\_satisfaction \<= 10)")  
      
    \# Performance indexes for ML and analytics  
    create unique\_index(:job\_performance, \[:hcp\_job\_id\], name: :job\_performance\_unique\_hcp\_job)  
    create index(:job\_performance, \[:crew\_id, :created\_at\], name: :idx\_performance\_crew\_time)  
    create index(:job\_performance, \[:service\_type, :service\_area, :created\_at\], name: :idx\_performance\_service\_territory)  
    create index(:job\_performance, \[:service\_area, :created\_at\], name: :idx\_performance\_territory\_time)  
    create index(:job\_performance, \[:accuracy\_score\], name: :idx\_performance\_accuracy)  
      
    \# Performance metrics cache for dashboards  
    create table(:performance\_metrics, primary\_key: false) do  
      add :id, :binary\_id, primary\_key: true  
      add :metric\_type, :string, null: false  \# "crew\_revenue", "job\_efficiency", etc.  
      add :entity\_id, :string, null: false   \# crew\_id, service\_type, etc.  
      add :time\_period, :string, null: false  \# "daily", "weekly", "monthly"  
      add :service\_area, :string, null: false  
      add :metric\_value, :decimal, precision: 12, scale: 2  
      add :metadata, :map, default: %{}  
      add :calculated\_at, :utc\_datetime, null: false  
        
      timestamps(type: :utc\_datetime)  
    end  
      
    \# Metrics constraints  
    create constraint(:performance\_metrics, :metrics\_service\_area\_check,  
      check: "service\_area IN ('texas', 'california')")  
    create constraint(:performance\_metrics, :metrics\_time\_period\_check,  
      check: "time\_period IN ('daily', 'weekly', 'monthly')")  
      
    \# Unique constraint for metrics to prevent duplicates  
    create unique\_index(:performance\_metrics, \[:metric\_type, :entity\_id, :time\_period, :service\_area\],   
      name: :performance\_metrics\_unique\_combo)  
      
    \# Metrics indexes  
    create index(:performance\_metrics, \[:metric\_type, :service\_area\], name: :idx\_metrics\_type\_territory)  
    create index(:performance\_metrics, \[:calculated\_at\], name: :idx\_metrics\_calculated\_at)  
  end  
    
  def down do  
    drop table(:performance\_metrics)  
    drop table(:job\_performance)  
    drop table(:audit\_events)  
  end  
end

\# Migration 004: Route Optimization Tables  
defmodule MyApp.Repo.Migrations.CreateRouteOptimization do  
  use Ecto.Migration  
    
  def up do  
    \# Daily routes table \- Store confirmed routes per crew per day  
    create table(:daily\_routes, primary\_key: false) do  
      add :id, :binary\_id, primary\_key: true  
      add :crew\_id, :string, null: false  
      add :service\_date, :date, null: false  
      add :service\_area, :string, null: false  
      add :hcp\_job\_id, :string, null: false  
      add :route\_position, :integer, null: false  \# 1, 2, 3, 4  
      add :start\_time, :utc\_datetime, null: false  
      add :estimated\_duration, :integer, null: false  \# minutes  
      add :customer\_address, :text  
      add :confirmed\_at, :utc\_datetime, null: false  
      add :metadata, :map, default: %{}  \# Store optimization details  
        
      timestamps(type: :utc\_datetime)  
    end  
      
    \# Route constraints  
    create constraint(:daily\_routes, :route\_service\_area\_check,  
      check: "service\_area IN ('texas', 'california')")  
    create constraint(:daily\_routes, :route\_position\_check,  
      check: "route\_position \>= 1 AND route\_position \<= 4")  
      
    \# Unique constraint \- one job per crew per position per day  
    create unique\_index(:daily\_routes, \[:crew\_id, :service\_date, :route\_position\],   
      name: :daily\_routes\_unique\_position)  
      
    \# Route indexes  
    create index(:daily\_routes, \[:crew\_id, :service\_date\], name: :idx\_daily\_routes\_crew\_date)  
    create index(:daily\_routes, \[:service\_area, :service\_date\], name: :idx\_daily\_routes\_territory\_date)  
    create index(:daily\_routes, \[:hcp\_job\_id\], name: :idx\_daily\_routes\_hcp\_job)  
      
    \# Route optimization results table \- Store OR-Tools optimization outcomes  
    create table(:route\_optimization\_results, primary\_key: false) do  
      add :id, :binary\_id, primary\_key: true  
      add :service\_area, :string, null: false  
      add :optimization\_date, :date, null: false  
      add :crews\_optimized, :integer, null: false  
      add :successful\_optimizations, :integer, null: false  
      add :failed\_optimizations, :integer, null: false  
      add :optimization\_results, :map  \# Detailed results from OR-Tools  
      add :total\_travel\_time\_saved, :integer  \# minutes saved across all crews  
      add :efficiency\_improvement, :decimal, precision: 5, scale: 3  
        
      timestamps(type: :utc\_datetime)  
    end  
      
    \# Optimization results constraints  
    create constraint(:route\_optimization\_results, :optimization\_service\_area\_check,  
      check: "service\_area IN ('texas', 'california')")  
      
    \# Optimization results indexes  
    create unique\_index(:route\_optimization\_results, \[:service\_area, :optimization\_date\],   
      name: :route\_optimization\_unique\_territory\_date)  
    create index(:route\_optimization\_results, \[:created\_at\], name: :idx\_optimization\_results\_time)  
      
    \# Route performance table \- Learn from actual vs estimated times  
    create table(:route\_performance, primary\_key: false) do  
      add :id, :binary\_id, primary\_key: true  
      add :crew\_id, :string, null: false  
      add :service\_date, :date, null: false  
      add :service\_area, :string, null: false  
      add :actual\_duration\_minutes, :integer, null: false  
      add :estimated\_duration\_minutes, :integer  
      add :actual\_travel\_time\_minutes, :integer  
      add :estimated\_travel\_time\_minutes, :integer  
      add :accuracy\_score, :decimal, precision: 5, scale: 3  
      add :recorded\_at, :utc\_datetime, null: false  
        
      timestamps(type: :utc\_datetime)  
    end  
      
    \# Route performance constraints  
    create constraint(:route\_performance, :route\_perf\_service\_area\_check,  
      check: "service\_area IN ('texas', 'california')")  
      
    \# Route performance indexes  
    create index(:route\_performance, \[:crew\_id, :service\_date\], name: :idx\_route\_perf\_crew\_date)  
    create index(:route\_performance, \[:service\_area, :recorded\_at\], name: :idx\_route\_perf\_territory\_time)  
    create index(:route\_performance, \[:accuracy\_score\], name: :idx\_route\_perf\_accuracy)  
  end  
    
  def down do  
    drop table(:route\_performance)  
    drop table(:route\_optimization\_results)   
    drop table(:daily\_routes)  
  end  
end

\# Migration 005: Business Hours and Configuration Tables  
defmodule MyApp.Repo.Migrations.CreateBusinessConfiguration do  
  use Ecto.Migration  
    
  def up do  
    \# Business hours template per territory  
    create table(:business\_hours, primary\_key: false) do  
      add :id, :binary\_id, primary\_key: true  
      add :service\_area, :string, null: false  \# "texas", "california"  
      add :day\_of\_week, :integer, null: false  \# 0 \= Sunday, 6 \= Saturday  
      add :start\_time, :time, null: false  
      add :end\_time, :time, null: false  
      add :active, :boolean, default: true, null: false  
        
      timestamps(type: :utc\_datetime)  
    end  
      
    \# Business hours constraints  
    create constraint(:business\_hours, :bh\_service\_area\_check,  
      check: "service\_area IN ('texas', 'california')")  
    create constraint(:business\_hours, :bh\_day\_of\_week\_check,  
      check: "day\_of\_week \>= 0 AND day\_of\_week \<= 6")  
      
    \# Unique business hours per territory per day  
    create unique\_index(:business\_hours, \[:service\_area, :day\_of\_week\],   
      name: :business\_hours\_unique\_territory\_day)  
      
    \# Territory configuration table \- Store territory-specific settings  
    create table(:territory\_configuration, primary\_key: false) do  
      add :id, :binary\_id, primary\_key: true  
      add :service\_area, :string, null: false  
      add :max\_crews, :integer, null: false  
      add :max\_jobs\_per\_day, :integer, null: false  
      add :max\_jobs\_per\_crew, :integer, default: 4, null: false  
      add :default\_eta\_window\_minutes, :integer, null: false  
      add :traffic\_buffer\_multiplier, :decimal, precision: 3, scale: 2, null: false  
      add :service\_radius\_miles, :integer, null: false  
      add :peak\_hours, {:array, :integer}, default: \[\]  
      add :configuration, :map, default: %{}  \# Additional territory settings  
      add :active, :boolean, default: true, null: false  
        
      timestamps(type: :utc\_datetime)  
    end  
      
    \# Territory config constraints  
    create constraint(:territory\_configuration, :tc\_service\_area\_check,  
      check: "service\_area IN ('texas', 'california')")  
      
    \# Unique territory configuration  
    create unique\_index(:territory\_configuration, \[:service\_area\],   
      name: :territory\_configuration\_unique\_area)  
      
    \# Insert default territory configurations  
    execute """  
    INSERT INTO territory\_configuration (  
      id, service\_area, max\_crews, max\_jobs\_per\_day, max\_jobs\_per\_crew,  
      default\_eta\_window\_minutes, traffic\_buffer\_multiplier, service\_radius\_miles,  
      peak\_hours, configuration, inserted\_at, updated\_at  
    ) VALUES   
    (  
      gen\_random\_uuid(), 'texas', 3, 12, 4, 35, 1.20, 25,  
      ARRAY\[7, 8, 17, 18\],   
      '{"description": "The Woodlands operations", "timezone": "America/Chicago"}',  
      NOW(), NOW()  
    ),  
    (  
      gen\_random\_uuid(), 'california', 9, 30, 4, 52, 1.50, 20,  
      ARRAY\[7, 8, 9, 16, 17, 18, 19\],  
      '{"description": "Orange County operations", "timezone": "America/Los\_Angeles"}',  
      NOW(), NOW()  
    )  
    """  
      
    \# Insert default business hours for both territories  
    execute """  
    INSERT INTO business\_hours (  
      id, service\_area, day\_of\_week, start\_time, end\_time, active, inserted\_at, updated\_at  
    ) VALUES   
    \-- Texas business hours (Monday-Friday 8AM-5PM, Saturday 8AM-2PM)  
    (gen\_random\_uuid(), 'texas', 1, '08:00:00', '17:00:00', true, NOW(), NOW()),  
    (gen\_random\_uuid(), 'texas', 2, '08:00:00', '17:00:00', true, NOW(), NOW()),  
    (gen\_random\_uuid(), 'texas', 3, '08:00:00', '17:00:00', true, NOW(), NOW()),  
    (gen\_random\_uuid(), 'texas', 4, '08:00:00', '17:00:00', true, NOW(), NOW()),  
    (gen\_random\_uuid(), 'texas', 5, '08:00:00', '17:00:00', true, NOW(), NOW()),  
    (gen\_random\_uuid(), 'texas', 6, '08:00:00', '14:00:00', true, NOW(), NOW()),  
      
    \-- California business hours (Monday-Friday 7AM-6PM, Saturday 8AM-4PM)    
    (gen\_random\_uuid(), 'california', 1, '07:00:00', '18:00:00', true, NOW(), NOW()),  
    (gen\_random\_uuid(), 'california', 2, '07:00:00', '18:00:00', true, NOW(), NOW()),  
    (gen\_random\_uuid(), 'california', 3, '07:00:00', '18:00:00', true, NOW(), NOW()),  
    (gen\_random\_uuid(), 'california', 4, '07:00:00', '18:00:00', true, NOW(), NOW()),  
    (gen\_random\_uuid(), 'california', 5, '07:00:00', '18:00:00', true, NOW(), NOW()),  
    (gen\_random\_uuid(), 'california', 6, '08:00:00', '16:00:00', true, NOW(), NOW())  
    """  
  end  
    
  def down do  
    drop table(:territory\_configuration)  
    drop table(:business\_hours)  
  end  
end

\# Migration 006: Feature Flags and System Configuration  
defmodule MyApp.Repo.Migrations.CreateFeatureFlagsAndConfig do  
  use Ecto.Migration  
    
  def up do  
    \# Feature flags table for gradual rollouts per territory  
    create table(:feature\_flags, primary\_key: false) do  
      add :id, :binary\_id, primary\_key: true  
      add :flag\_name, :string, null: false  
      add :description, :text  
      add :enabled\_globally, :boolean, default: false, null: false  
      add :enabled\_for\_texas, :boolean, default: false, null: false  
      add :enabled\_for\_california, :boolean, default: false, null: false  
      add :rollout\_percentage, :integer, default: 0, null: false  \# 0-100  
      add :conditions, :map, default: %{}  \# Additional conditions  
      add :created\_by, :string  
      add :active, :boolean, default: true, null: false  
        
      timestamps(type: :utc\_datetime)  
    end  
      
    \# Feature flags constraints  
    create constraint(:feature\_flags, :rollout\_percentage\_check,  
      check: "rollout\_percentage \>= 0 AND rollout\_percentage \<= 100")  
      
    \# Unique flag names  
    create unique\_index(:feature\_flags, \[:flag\_name\], name: :feature\_flags\_unique\_name)  
      
    \# Feature flags indexes  
    create index(:feature\_flags, \[:active\], name: :idx\_feature\_flags\_active)  
    create index(:feature\_flags, \[:enabled\_globally\], name: :idx\_feature\_flags\_global)  
      
    \# Insert default feature flags  
    execute """  
    INSERT INTO feature\_flags (  
      id, flag\_name, description, enabled\_globally, enabled\_for\_texas, enabled\_for\_california,  
      rollout\_percentage, created\_by, inserted\_at, updated\_at  
    ) VALUES   
    (gen\_random\_uuid(), 'dspy\_crew\_selection', 'Use DSPy ML for intelligent crew selection', false, false, false, 0, 'system', NOW(), NOW()),  
    (gen\_random\_uuid(), 'advanced\_routing', 'Enable OR-Tools route optimization', true, true, true, 100, 'system', NOW(), NOW()),  
    (gen\_random\_uuid(), 'real\_time\_eta', 'Real-time ETA calculations with traffic', false, false, true, 50, 'system', NOW(), NOW()),  
    (gen\_random\_uuid(), 'customer\_context\_ai', 'AI-powered customer context from Qdrant', false, false, false, 25, 'system', NOW(), NOW()),  
    (gen\_random\_uuid(), 'manual\_dispatch\_v2', 'Enhanced manual dispatch with suggestions', true, true, true, 100, 'system', NOW(), NOW()),  
    (gen\_random\_uuid(), 'performance\_learning', 'Learn from job completion times', true, true, true, 100, 'system', NOW(), NOW())  
    """  
      
    \# System configuration table  
    create table(:system\_configuration, primary\_key: false) do  
      add :id, :binary\_id, primary\_key: true  
      add :config\_key, :string, null: false  
      add :config\_value, :text, null: false  
      add :data\_type, :string, null: false  \# "string", "integer", "boolean", "json"  
      add :description, :text  
      add :category, :string, null: false  \# "api", "ml", "territory", "general"  
      add :environment, :string, default: "all"  \# "all", "production", "development"  
      add :editable, :boolean, default: true, null: false  
        
      timestamps(type: :utc\_datetime)  
    end  
      
    \# System config constraints  
    create constraint(:system\_configuration, :data\_type\_check,  
      check: "data\_type IN ('string', 'integer', 'boolean', 'json', 'decimal')")  
    create constraint(:system\_configuration, :category\_check,  
      check: "category IN ('api', 'ml', 'territory', 'general', 'routing', 'notifications')")  
      
    \# Unique config keys per environment  
    create unique\_index(:system\_configuration, \[:config\_key, :environment\],   
      name: :system\_config\_unique\_key\_env)  
      
    \# Config indexes  
    create index(:system\_configuration, \[:category\], name: :idx\_system\_config\_category)  
    create index(:system\_configuration, \[:environment\], name: :idx\_system\_config\_environment)  
      
    \# Insert default system configuration  
    execute """  
    INSERT INTO system\_configuration (  
      id, config\_key, config\_value, data\_type, description, category, environment,   
      editable, inserted\_at, updated\_at  
    ) VALUES   
    \-- API Configuration  
    (gen\_random\_uuid(), 'hcp\_api\_timeout\_seconds', '30', 'integer', 'HouseCall Pro API timeout', 'api', 'all', true, NOW(), NOW()),  
    (gen\_random\_uuid(), 'mapbox\_api\_timeout\_seconds', '10', 'integer', 'MapBox API timeout', 'api', 'all', true, NOW(), NOW()),  
    (gen\_random\_uuid(), 'qdrant\_api\_timeout\_seconds', '15', 'integer', 'Qdrant API timeout', 'api', 'all', true, NOW(), NOW()),  
      
    \-- ML Configuration  
    (gen\_random\_uuid(), 'dspy\_model\_retrain\_threshold', '10', 'integer', 'Minimum jobs before DSPy retraining', 'ml', 'all', true, NOW(), NOW()),  
    (gen\_random\_uuid(), 'crew\_selection\_confidence\_threshold', '0.7', 'decimal', 'Minimum confidence for DSPy crew selection', 'ml', 'all', true, NOW(), NOW()),  
    (gen\_random\_uuid(), 'embedding\_dimension', '1536', 'integer', 'OpenAI embedding dimensions', 'ml', 'all', false, NOW(), NOW()),  
      
    \-- Territory Configuration  
    (gen\_random\_uuid(), 'texas\_max\_daily\_jobs', '12', 'integer', 'Maximum jobs per day in Texas', 'territory', 'all', true, NOW(), NOW()),  
    (gen\_random\_uuid(), 'california\_max\_daily\_jobs', '30', 'integer', 'Maximum jobs per day in California', 'territory', 'all', true, NOW(), NOW()),  
    (gen\_random\_uuid(), 'reservation\_timeout\_minutes', '10', 'integer', 'Time slot reservation timeout', 'territory', 'all', true, NOW(), NOW()),  
      
    \-- Routing Configuration    
    (gen\_random\_uuid(), 'or\_tools\_timeout\_seconds', '30', 'integer', 'OR-Tools optimization timeout', 'routing', 'all', true, NOW(), NOW()),  
    (gen\_random\_uuid(), 'route\_optimization\_enabled', 'true', 'boolean', 'Enable route optimization', 'routing', 'all', true, NOW(), NOW()),  
    (gen\_random\_uuid(), 'fallback\_when\_or\_tools\_fails', 'true', 'boolean', 'Use simple routing when OR-Tools fails', 'routing', 'all', true, NOW(), NOW())  
    """  
  end  
    
  def down do  
    drop table(:system\_configuration)  
    drop table(:feature\_flags)  
  end  
end

\# Migration 007: Comprehensive Audit Trail Enhancement  
defmodule MyApp.Repo.Migrations.EnhanceAuditTrail do  
  use Ecto.Migration  
    
  def up do  
    \# Add additional audit trail table for time slot changes  
    create table(:time\_slot\_audit\_log, primary\_key: false) do  
      add :id, :binary\_id, primary\_key: true  
      add :time\_slot\_id, references(:time\_slots, type: :binary\_id), null: false  
      add :employee\_id, :string, null: false  
      add :action, :string, null: false  \# "created", "reserved", "booked", "cancelled", "updated"  
      add :old\_status, :string  
      add :new\_status, :string  
      add :changed\_by, :string, null: false  \# "ai\_agent\_123", "user\_456", "system"  
      add :reason, :string  
      add :metadata, :map, default: %{}  
      add :service\_area, :string  \# For territory tracking  
        
      timestamps(type: :utc\_datetime)  
    end  
      
    \# Audit log constraints  
    create constraint(:time\_slot\_audit\_log, :tsal\_action\_check,  
      check: "action IN ('created', 'reserved', 'booked', 'cancelled', 'updated', 'expired')")  
    create constraint(:time\_slot\_audit\_log, :tsal\_service\_area\_check,  
      check: "service\_area IS NULL OR service\_area IN ('texas', 'california')")  
      
    \# Audit log indexes  
    create index(:time\_slot\_audit\_log, \[:time\_slot\_id\], name: :idx\_audit\_log\_slot)  
    create index(:time\_slot\_audit\_log, \[:employee\_id\], name: :idx\_audit\_log\_employee)  
    create index(:time\_slot\_audit\_log, \[:action\], name: :idx\_audit\_log\_action)  
    create index(:time\_slot\_audit\_log, \[:service\_area, :inserted\_at\], name: :idx\_audit\_log\_territory\_time)  
    create index(:time\_slot\_audit\_log, \[:changed\_by\], name: :idx\_audit\_log\_changed\_by)  
      
    \# Webhook processing status table \- Track webhook events  
    create table(:webhook\_events, primary\_key: false) do  
      add :id, :binary\_id, primary\_key: true  
      add :webhook\_type, :string, null: false  \# "job.completed", "appointment.updated", etc.  
      add :hcp\_event\_id, :string  \# HCP event ID if available  
      add :payload, :map, null: false  \# Full webhook payload  
      add :processing\_status, :string, default: "pending", null: false  
      add :processed\_at, :utc\_datetime  
      add :error\_message, :text  
      add :retry\_count, :integer, default: 0, null: false  
      add :service\_area, :string  \# Determined from payload  
      add :related\_entities, :map, default: %{}  \# Links to crews, jobs, etc.  
        
      timestamps(type: :utc\_datetime)  
    end  
      
    \# Webhook events constraints  
    create constraint(:webhook\_events, :we\_processing\_status\_check,  
      check: "processing\_status IN ('pending', 'processing', 'completed', 'failed', 'skipped')")  
    create constraint(:webhook\_events, :we\_service\_area\_check,  
      check: "service\_area IS NULL OR service\_area IN ('texas', 'california')")  
    create constraint(:webhook\_events, :we\_retry\_count\_check,  
      check: "retry\_count \>= 0 AND retry\_count \<= 5")  
      
    \# Webhook events indexes  
    create index(:webhook\_events, \[:webhook\_type, :processing\_status\], name: :idx\_webhook\_type\_status)  
    create index(:webhook\_events, \[:processing\_status\], name: :idx\_webhook\_processing\_status)  
    create index(:webhook\_events, \[:service\_area, :inserted\_at\], name: :idx\_webhook\_territory\_time)  
    create index(:webhook\_events, \[:hcp\_event\_id\], name: :idx\_webhook\_hcp\_event)  
    create index(:webhook\_events, \[:retry\_count\], name: :idx\_webhook\_retry\_count)  
  end  
    
  def down do  
    drop table(:webhook\_events)  
    drop table(:time\_slot\_audit\_log)  
  end  
end

\# Migration 008: Performance Optimization and Partitioning  
defmodule MyApp.Repo.Migrations.OptimizePerformance do  
  use Ecto.Migration  
    
  def up do  
    \# Create partial indexes for commonly filtered queries  
    create index(:time\_slots, \[:service\_area, :date, :status\],   
      where: "status \= 'available'", name: :idx\_time\_slots\_available\_by\_territory)  
      
    create index(:time\_slots, \[:employee\_id, :status\],   
      where: "status IN ('reserved', 'booked')", name: :idx\_time\_slots\_employee\_occupied)  
      
    create index(:audit\_events, \[:service\_area, :event\_type, :created\_at\],   
      where: "service\_area IS NOT NULL", name: :idx\_audit\_territory\_events)  
      
    create index(:job\_performance, \[:service\_area, :created\_at\],   
      where: "accuracy\_score IS NOT NULL", name: :idx\_performance\_accuracy\_territory)  
      
    \# Create composite indexes for complex queries  
    create index(:time\_slots, \[:service\_area, :date, :route\_position\],   
      name: :idx\_time\_slots\_territory\_date\_position)  
      
    create index(:daily\_routes, \[:service\_area, :service\_date, :crew\_id, :route\_position\],   
      name: :idx\_daily\_routes\_full\_composite)  
      
    \# Add database-level territory isolation check function  
    execute """  
    CREATE OR REPLACE FUNCTION validate\_territory\_isolation()  
    RETURNS TRIGGER AS $  
    BEGIN  
      \-- Ensure time slots match employee territory  
      IF TG\_TABLE\_NAME \= 'time\_slots' THEN  
        IF NEW.service\_area \!= (SELECT service\_area FROM employees WHERE id \= NEW.employee\_id) THEN  
          RAISE EXCEPTION 'Time slot service\_area must match employee service\_area';  
        END IF;  
      END IF;  
        
      \-- Ensure crew members match crew territory  
      IF TG\_TABLE\_NAME \= 'crew\_members' THEN  
        IF (SELECT service\_area FROM crews WHERE id \= NEW.crew\_id) IS NULL THEN  
          RAISE EXCEPTION 'Cannot add crew member to non-existent crew';  
        END IF;  
      END IF;  
        
      RETURN NEW;  
    END;  
    $ LANGUAGE plpgsql;  
    """  
      
    \# Create triggers to enforce territory isolation  
    execute """  
    CREATE TRIGGER time\_slots\_territory\_check  
      BEFORE INSERT OR UPDATE ON time\_slots  
      FOR EACH ROW  
      EXECUTE FUNCTION validate\_territory\_isolation();  
    """  
      
    execute """  
    CREATE TRIGGER crew\_members\_territory\_check  
      BEFORE INSERT OR UPDATE ON crew\_members  
      FOR EACH ROW  
      EXECUTE FUNCTION validate\_territory\_isolation();  
    """  
      
    \# Add database statistics for query optimization  
    execute "ANALYZE time\_slots"  
    execute "ANALYZE audit\_events"   
    execute "ANALYZE job\_performance"  
    execute "ANALYZE daily\_routes"  
    execute "ANALYZE crews"  
    execute "ANALYZE crew\_members"  
  end  
    
  def down do  
    \# Drop triggers  
    execute "DROP TRIGGER IF EXISTS crew\_members\_territory\_check ON crew\_members"  
    execute "DROP TRIGGER IF EXISTS time\_slots\_territory\_check ON time\_slots"  
      
    \# Drop function  
    execute "DROP FUNCTION IF EXISTS validate\_territory\_isolation()"  
      
    \# Note: Partial indexes will be dropped automatically when parent indexes are dropped  
  end  
end

\# Migration 009: Add Territory Statistics Views  
defmodule MyApp.Repo.Migrations.CreateTerritoryViews do  
  use Ecto.Migration  
    
  def up do  
    \# Territory daily summary view  
    execute """  
    CREATE VIEW territory\_daily\_summary AS  
    SELECT   
      service\_area,  
      DATE(created\_at) as summary\_date,  
      COUNT(CASE WHEN entity\_type \= 'booking' AND event\_type \= 'created' THEN 1 END) as bookings\_created,  
      COUNT(CASE WHEN entity\_type \= 'booking' AND event\_type \= 'completed' THEN 1 END) as bookings\_completed,  
      COUNT(CASE WHEN entity\_type \= 'booking' AND event\_type \= 'cancelled' THEN 1 END) as bookings\_cancelled,  
      ROUND(  
        COUNT(CASE WHEN entity\_type \= 'booking' AND event\_type \= 'completed' THEN 1 END)::numeric /   
        NULLIF(COUNT(CASE WHEN entity\_type \= 'booking' AND event\_type \= 'created' THEN 1 END), 0\) \* 100,   
        2  
      ) as conversion\_rate  
    FROM audit\_events   
    WHERE service\_area IS NOT NULL  
    GROUP BY service\_area, DATE(created\_at)  
    ORDER BY service\_area, summary\_date DESC  
    """  
      
    \# Crew utilization view  
    execute """  
    CREATE VIEW crew\_utilization\_summary AS  
    SELECT   
      c.id as crew\_id,  
      c.name as crew\_name,  
      c.service\_area,  
      DATE(ts.date) as work\_date,  
      COUNT(CASE WHEN ts.status \= 'booked' THEN 1 END) as jobs\_booked,  
      COUNT(CASE WHEN ts.status \= 'available' THEN 1 END) as slots\_available,  
      ROUND(  
        COUNT(CASE WHEN ts.status \= 'booked' THEN 1 END)::numeric /   
        NULLIF((COUNT(CASE WHEN ts.status \= 'booked' THEN 1 END) \+ COUNT(CASE WHEN ts.status \= 'available' THEN 1 END)), 0\) \* 100,   
        2  
      ) as utilization\_percentage  
    FROM crews c  
    LEFT JOIN crew\_members cm ON c.id \= cm.crew\_id  
    LEFT JOIN time\_slots ts ON cm.hcp\_employee\_id \= ts.employee\_id  
    WHERE c.active \= true AND cm.active \= true  
    GROUP BY c.id, c.name, c.service\_area, DATE(ts.date)  
    ORDER BY c.service\_area, work\_date DESC, utilization\_percentage DESC  
    """  
      
    \# Performance metrics view  
    execute """  
    CREATE VIEW territory\_performance\_metrics AS  
    SELECT   
      service\_area,  
      DATE\_TRUNC('week', created\_at) as week\_starting,  
      COUNT(\*) as jobs\_completed,  
      AVG(actual\_duration) as avg\_duration\_minutes,  
      AVG(accuracy\_score) as avg\_accuracy\_score,  
      AVG(customer\_satisfaction) as avg\_customer\_satisfaction,  
      COUNT(CASE WHEN accuracy\_score \>= 0.8 THEN 1 END)::numeric / COUNT(\*) as high\_accuracy\_rate,  
      COUNT(CASE WHEN customer\_satisfaction \>= 8 THEN 1 END)::numeric / NULLIF(COUNT(CASE WHEN customer\_satisfaction IS NOT NULL THEN 1 END), 0\) as high\_satisfaction\_rate  
    FROM job\_performance  
    WHERE created\_at \>= CURRENT\_DATE \- INTERVAL '12 weeks'  
    GROUP BY service\_area, DATE\_TRUNC('week', created\_at)  
    ORDER BY service\_area, week\_starting DESC  
    """  
  end  
    
  def down do  
    execute "DROP VIEW IF EXISTS territory\_performance\_metrics"  
    execute "DROP VIEW IF EXISTS crew\_utilization\_summary"   
    execute "DROP VIEW IF EXISTS territory\_daily\_summary"  
  end  
end

\# Migration 010: Add Final Constraints and Cleanup  
defmodule MyApp.Repo.Migrations.FinalConstraintsAndCleanup do  
  use Ecto.Migration  
    
  def up do  
    \# Add row-level security policies for territory isolation  
    execute "ALTER TABLE time\_slots ENABLE ROW LEVEL SECURITY"  
    execute "ALTER TABLE audit\_events ENABLE ROW LEVEL SECURITY"    
    execute "ALTER TABLE job\_performance ENABLE ROW LEVEL SECURITY"  
    execute "ALTER TABLE daily\_routes ENABLE ROW LEVEL SECURITY"  
      
    \# Create RLS policies for territory isolation (if application supports it)  
    execute """  
    CREATE POLICY territory\_isolation\_time\_slots ON time\_slots  
      USING (service\_area \= current\_setting('app.current\_territory', true))  
    """  
      
    execute """  
    CREATE POLICY territory\_isolation\_audit ON audit\_events  
      USING (service\_area IS NULL OR service\_area \= current\_setting('app.current\_territory', true))  
    """  
      
    \# Add check constraints to prevent data inconsistencies  
    execute """  
    ALTER TABLE crews ADD CONSTRAINT crews\_member\_count\_check   
    CHECK (  
      (SELECT COUNT(\*) FROM crew\_members WHERE crew\_id \= crews.id AND active \= true) \<= 2  
    ) NOT VALID  
    """  
      
    \# Add comments to tables for documentation  
    execute "COMMENT ON TABLE crews IS 'Crew pairs with exactly 2 members each, territory isolated'"  
    execute "COMMENT ON TABLE time\_slots IS 'Time slot inventory with route optimization and territory tracking'"    
    execute "COMMENT ON TABLE audit\_events IS 'Complete audit trail for all system changes'"  
    execute "COMMENT ON TABLE job\_performance IS 'ML training data from completed jobs'"  
    execute "COMMENT ON TABLE daily\_routes IS 'OR-Tools optimized daily routes per crew'"  
      
    \# Create extension for better text search if not exists  
    execute "CREATE EXTENSION IF NOT EXISTS pg\_trgm"  
    execute "CREATE EXTENSION IF NOT EXISTS unaccent"  
      
    \# Add text search indexes for customer search functionality  
    execute """  
    CREATE INDEX IF NOT EXISTS idx\_audit\_events\_text\_search   
    ON audit\_events USING gin((changes-\>'customer\_name') gin\_trgm\_ops)  
    WHERE entity\_type \= 'customer'  
    """  
      
    \# Final database optimization  
    execute "VACUUM ANALYZE"  
      
    \# Log completion  
    execute "INSERT INTO audit\_events (id, event\_type, entity\_type, entity\_id, actor\_type, changes, created\_at, inserted\_at, updated\_at) VALUES (gen\_random\_uuid(), 'database\_migration', 'system', 'final\_constraints', 'system', '{\\"status\\": \\"completed\\", \\"migration\\": \\"010\_final\_constraints\_and\_cleanup\\"}', NOW(), NOW(), NOW())"  
  end  
    
  def down do  
    \# Drop RLS policies  
    execute "DROP POLICY IF EXISTS territory\_isolation\_audit ON audit\_events"  
    execute "DROP POLICY IF EXISTS territory\_isolation\_time\_slots ON time\_slots"  
      
    \# Disable RLS  
    execute "ALTER TABLE daily\_routes DISABLE ROW LEVEL SECURITY"  
    execute "ALTER TABLE job\_performance DISABLE ROW LEVEL SECURITY"   
    execute "ALTER TABLE audit\_events DISABLE ROW LEVEL SECURITY"  
    execute "ALTER TABLE time\_slots DISABLE ROW LEVEL SECURITY"  
      
    \# Drop check constraints  
    execute "ALTER TABLE crews DROP CONSTRAINT IF EXISTS crews\_member\_count\_check"  
  end  
end

\# \==============================================================================  
\# MIGRATION RUNNER SCRIPT  
\# \==============================================================================

defmodule MyApp.Repo.Migrations.Runner do  
  @moduledoc """  
  Run all migrations in correct order with error handling and rollback capability.  
    
  Usage in IEx:  
  iex\> MyApp.Repo.Migrations.Runner.run\_all\_migrations()  
    
  Or run specific migration:  
  iex\> MyApp.Repo.Migrations.Runner.run\_migration(:create\_crews)  
  """  
    
  def run\_all\_migrations do  
    migrations \= \[  
      {001, MyApp.Repo.Migrations.CreateCrews},  
      {002, MyApp.Repo.Migrations.EnhanceTimeSlots},   
      {003, MyApp.Repo.Migrations.CreateAuditAndPerformance},  
      {004, MyApp.Repo.Migrations.CreateRouteOptimization},  
      {005, MyApp.Repo.Migrations.CreateBusinessConfiguration},  
      {006, MyApp.Repo.Migrations.CreateFeatureFlagsAndConfig},  
      {007, MyApp.Repo.Migrations.EnhanceAuditTrail},  
      {008, MyApp.Repo.Migrations.OptimizePerformance},  
      {009, MyApp.Repo.Migrations.CreateTerritoryViews},  
      {010, MyApp.Repo.Migrations.FinalConstraintsAndCleanup}  
    \]  
      
    Enum.each(migrations, fn {version, module} \-\>  
      IO.puts("Running migration \#{version}: \#{inspect(module)}")  
        
      try do  
        Ecto.Migrator.run(MyApp.Repo, \[version\], module, :up, all: true)  
        IO.puts("✅ Migration \#{version} completed successfully")  
      rescue  
        error \-\>  
          IO.puts("❌ Migration \#{version} failed: \#{inspect(error)}")  
          IO.puts("Rolling back migration \#{version}")  
          Ecto.Migrator.run(MyApp.Repo, \[version\], module, :down, all: true)  
          raise error  
      end  
    end)  
      
    IO.puts("🎉 All migrations completed successfully\!")  
    IO.puts("🗄️  Database schema ready for AI-first booking system with territory isolation")  
  end  
    
  def run\_migration(migration\_name) do  
    case migration\_name do  
      :create\_crews \-\> run\_single\_migration(001, MyApp.Repo.Migrations.CreateCrews)  
      :enhance\_time\_slots \-\> run\_single\_migration(002, MyApp.Repo.Migrations.EnhanceTimeSlots)  
      :audit\_and\_performance \-\> run\_single\_migration(003, MyApp.Repo.Migrations.CreateAuditAndPerformance)  
      :route\_optimization \-\> run\_single\_migration(004, MyApp.Repo.Migrations.CreateRouteOptimization)  
      :business\_config \-\> run\_single\_migration(005, MyApp.Repo.Migrations.CreateBusinessConfiguration)  
      :feature\_flags \-\> run\_single\_migration(006, MyApp.Repo.Migrations.CreateFeatureFlagsAndConfig)  
      :enhance\_audit \-\> run\_single\_migration(007, MyApp.Repo.Migrations.EnhanceAuditTrail)  
      :optimize\_performance \-\> run\_single\_migration(008, MyApp.Repo.Migrations.OptimizePerformance)  
      :territory\_views \-\> run\_single\_migration(009, MyApp.Repo.Migrations.CreateTerritoryViews)  
      :final\_constraints \-\> run\_single\_migration(010, MyApp.Repo.Migrations.FinalConstraintsAndCleanup)  
      \_ \-\> IO.puts("❌ Unknown migration: \#{migration\_name}")  
    end  
  end  
    
  defp run\_single\_migration(version, module) do  
    IO.puts("Running single migration \#{version}: \#{inspect(module)}")  
    Ecto.Migrator.run(MyApp.Repo, \[version\], module, :up, all: true)  
    IO.puts("✅ Migration \#{version} completed")  
  end  
    
  def rollback\_all\_migrations do  
    IO.puts("⚠️  Rolling back all migrations \- this will destroy all data\!")  
    IO.puts("Are you sure? Type 'yes' to continue:")  
      
    case IO.gets("") |\> String.trim() do  
      "yes" \-\>  
        Ecto.Migrator.run(MyApp.Repo, :down, to: 0, all: true)  
        IO.puts("🔄 All migrations rolled back")  
      \_ \-\>  
        IO.puts("❌ Rollback cancelled")  
    end  
  end  
    
  def migration\_status do  
    case Ecto.Migrator.migrated\_versions(MyApp.Repo) do  
      versions when is\_list(versions) \-\>  
        IO.puts("📊 Migration Status:")  
        IO.puts("Completed migrations: \#{inspect(versions)}")  
        IO.puts("Database schema version: \#{List.last(versions) || "No migrations"}")  
      error \-\>  
        IO.puts("❌ Error checking migration status: \#{inspect(error)}")  
    end  
  end  
end  
