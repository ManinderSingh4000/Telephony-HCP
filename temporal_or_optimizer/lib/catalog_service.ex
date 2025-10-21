defmodule BookingOrchestrator.CatalogService do
  def get_job_specifications(service_type, complexity_factors \\ []) do
    # Get job duration estimates and pricing based on service type
    base_specs = get_base_service_specs(service_type)
    # Apply complexity modifiers
    adjusted_specs = apply_complexity_modifiers(base_specs, complexity_factors)
    {:ok, adjusted_specs}
  end

  defp get_base_service_specs(service_type) do
    case service_type do
      "whole_house_deep_clean" ->
        %{
          service_type: service_type,
          description: "Complete whole house deep cleaning service",
          estimated_duration: 240,  # 4 hours
          price: 200.00,
          required_skills: ["deep_cleaning", "residential"],
          line_items: [
            %{name: "Whole House Deep Clean", description: "Complete deep cleaning service", price: 200.00, quantity: 1, cost: 120.00}
          ]
        }
      "standard_house_clean" ->
        %{
          service_type: service_type,
          description: "Standard house cleaning service",
          estimated_duration: 120,  # 2 hours
          price: 100.00,
          required_skills: ["standard_cleaning", "residential"],
          line_items: [
            %{name: "Standard House Clean", description: "Regular house cleaning", price: 100.00, quantity: 1, cost: 60.00}
          ]
        }
      "move_out_clean" ->
        %{
          service_type: service_type,
          description: "Move-out cleaning service",
          estimated_duration: 300,  # 5 hours
          price: 250.00,
          required_skills: ["move_out_cleaning", "detailed_cleaning"],
          line_items: [
            %{name: "Move-Out Cleaning", description: "Complete move-out cleaning", price: 250.00, quantity: 1, cost: 150.00}
          ]
        }
      _ ->
        # Default service
        %{
          service_type: service_type,
          description: "Custom cleaning service",
          estimated_duration: 180,  # 3 hours
          price: 150.00,
          required_skills: ["general_cleaning"],
          line_items: [
            %{name: "Custom Cleaning Service", description: "Customized cleaning", price: 150.00, quantity: 1, cost: 90.00}
          ]
        }
    end
  end

  defp apply_complexity_modifiers(base_specs, complexity_factors) do
    Enum.reduce(complexity_factors, base_specs, fn factor, specs ->
      case factor do
        "large_house" ->
          %{specs |
            estimated_duration: round(specs.estimated_duration * 1.5),
            price: specs.price * 1.3
          }
        "pet_friendly" ->
          %{specs |
            estimated_duration: specs.estimated_duration + 30,
            price: specs.price * 1.1
          }
        "eco_products" ->
          %{specs |
            price: specs.price * 1.05
          }
        _ -> specs
      end
    end)
  end
end
