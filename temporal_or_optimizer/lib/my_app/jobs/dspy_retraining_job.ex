defmodule MyApp.Jobs.DSPyRetrainingJob do
  @moduledoc """
  Background DSPy model retraining with performance data.

  Features:
  - Territory-specific model training
  - Incremental learning from job completions
  - Model versioning and rollback
  - Performance validation
  """

  use Oban.Worker, queue: :ml_training, max_attempts: 1

  require Logger
  alias DSPySchedulingService
  alias AuditLogging

  @impl Oban.Worker
  def perform(%Oban.Job{args: args}) do
    %{
      "action" => action,
      "service_area" => service_area
    } = args

    case action do
      "retrain_dspy_model" ->
        retrain_territory_models(service_area)

      "validate_model_performance" ->
        validate_model_performance(service_area)

      "rollback_model" ->
        rollback_model_version(service_area, args["previous_version"])

      unknown_action ->
        Logger.error("Unknown DSPy training action: #{unknown_action}")
        {:error, :unknown_action}
    end
  end

  defp retrain_territory_models(service_area) do
    Logger.info("Starting DSPy model retraining for #{service_area}")

    # Get recent job performance data for training
    case AuditLogging.get_recent_job_performance(days: 30, service_area: service_area) do
      {:ok, training_data} when length(training_data) >= 10 ->
        case DSPySchedulingService.retrain_models(service_area, training_data) do
          {:ok, training_result} ->
            # Log successful retraining
            AuditLogging.log_event(
              "dspy_retraining_success",
              "ml_model",
              "#{service_area}_model",
              %{
                training_data_count: length(training_data),
                accuracy_improvement: training_result.accuracy_improvement,
                model_version: training_result.model_version
              },
              "dspy_retraining_job"
            )

            # Queue model validation
            %{
              action: "validate_model_performance",
              service_area: service_area,
              model_version: training_result.model_version
            }
            |> DSPyRetrainingJob.new(schedule_in: 300)  # Validate after 5 minutes
            |> Oban.insert()

            Logger.info("DSPy retraining completed successfully for #{service_area}")
            :ok

          {:error, reason} ->
            Logger.error("DSPy retraining failed for #{service_area}: #{inspect(reason)}")

            AuditLogging.log_event(
              "dspy_retraining_failed",
              "ml_model",
              "#{service_area}_model",
              %{error: reason, training_data_count: length(training_data)},
              "dspy_retraining_job"
            )

            {:error, reason}
        end

      {:ok, training_data} ->
        Logger.info("Insufficient training data for #{service_area}: #{length(training_data)} jobs (need 10+)")
        :ok

      {:error, reason} ->
        Logger.error("Failed to get training data for #{service_area}: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp validate_model_performance(service_area) do
    Logger.info("Validating DSPy model performance for #{service_area}")

    case DSPySchedulingService.get_model_metrics(service_area) do
      {:ok, metrics} ->
        # Check if model performance meets thresholds
        crew_accuracy = metrics.crew_selection_accuracy
        duration_accuracy = metrics.duration_estimation_accuracy

        if crew_accuracy >= 0.75 and duration_accuracy >= 0.70 do
          Logger.info("Model validation passed for #{service_area}")

          AuditLogging.log_event(
            "dspy_validation_passed",
            "ml_model",
            "#{service_area}_model",
            metrics,
            "dspy_retraining_job"
          )

          :ok
        else
          Logger.warn("Model validation failed for #{service_area} - rolling back")

          # Queue rollback job
          %{
            action: "rollback_model",
            service_area: service_area,
            reason: "validation_failed",
            metrics: metrics
          }
          |> DSPyRetrainingJob.new()
          |> Oban.insert()

          {:error, :validation_failed}
        end

      {:error, reason} ->
        Logger.error("Failed to get model metrics for #{service_area}: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp rollback_model_version(service_area, previous_version) do
    Logger.info("Rolling back DSPy model for #{service_area} to version #{previous_version}")

    # This would restore previous model version
    # For now, just log the action

    AuditLogging.log_event(
      "dspy_model_rollback",
      "ml_model",
      "#{service_area}_model",
      %{rolled_back_to_version: previous_version},
      "dspy_retraining_job"
    )

    :ok
  end
end
