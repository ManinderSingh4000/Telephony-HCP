defmodule HCPWebhookHandler.DuplicateDetector do
  @moduledoc """
  Detects duplicate webhook events to prevent duplicate processing
  """

  def check_duplicate(duplicate_map, webhook_id) do
    case Map.get(duplicate_map, webhook_id) do
      nil -> :unique
      processed_at -> {:duplicate, processed_at}
    end
  end
end
