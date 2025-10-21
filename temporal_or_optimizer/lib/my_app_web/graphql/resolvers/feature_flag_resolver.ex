defmodule MyAppWeb.GraphQL.Resolvers.FeatureFlagResolver do
  @moduledoc """
  GraphQL resolvers for feature flag management (admin only)
  """

  alias MyApp.FeatureFlags

  def list_feature_flags(_parent, _args, %{context: %{current_user: %{role: "admin"}}}) do
    flags = [
      :dspy_crew_selection,
      :advanced_routing,
      :realtime_webhooks,
      :ai_duration_estimation,
      :smart_dispatch_suggestions,
      :predictive_crew_assignment,
      :dynamic_pricing,
      :ai_customer_communication,
      :proactive_rescheduling
    ]

    flag_statuses = Enum.map(flags, fn flag ->
      FeatureFlags.get_flag_status(flag)
    end)

    {:ok, flag_statuses}
  end

  def list_feature_flags(_parent, _args, _resolution) do
    {:error, "Access denied - admin privileges required"}
  end

  def update_feature_flag(_parent, args, %{context: %{current_user: %{role: "admin"}}}) do
    %{flag_name: flag_name, enabled: enabled} = args
    territory = args[:service_area]

    case {enabled, territory} do
      {true, territory} when territory != nil ->
        FeatureFlags.enable_for_territory(String.to_atom(flag_name), territory)

      {false, territory} when territory != nil ->
        FeatureFlags.disable_for_territory(String.to_atom(flag_name), territory)

      {true, nil} ->
        FunWithFlags.enable(String.to_atom(flag_name))

      {false, nil} ->
        FunWithFlags.disable(String.to_atom(flag_name))
    end

    updated_status = FeatureFlags.get_flag_status(String.to_atom(flag_name))

    {:ok, %{
      success: true,
      feature_flag: updated_status,
      errors: []
    }}
  end

  def update_feature_flag(_parent, _args, _resolution) do
    {:error, "Access denied - admin privileges required"}
  end

  def get_feature_flag_analytics(_parent, args, %{context: %{current_user: %{role: role}}}) when role in ["admin", "owner"] do
    %{flag_name: flag_name} = args
    date_range = args[:date_range]

    analytics = FeatureFlags.get_flag_analytics(String.to_atom(flag_name), date_range)
    {:ok, analytics}
  end

  def get_feature_flag_analytics(_parent, _args, _resolution) do
    {:error, "Access denied - admin or owner privileges required"}
  end
end
