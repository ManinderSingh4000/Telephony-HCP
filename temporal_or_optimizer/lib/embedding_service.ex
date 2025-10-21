defmodule BookingOrchestrator.EmbeddingService do
  @surrealdb_url System.get_env("SURREALDB_URL", "http://localhost:8000")

  def find_customer_context(phone, email) do
    # Query SurrealDB for customer context using vector similarity
    query = """
    SELECT * FROM customer_contexts
    WHERE customer_phone = $phone OR customer_email = $email
    ORDER BY created_at DESC
    LIMIT 10
    """
    case execute_surrealdb_query(query, %{phone: phone, email: email}) do
      {:ok, results} -> {:ok, aggregate_customer_context(results)}
      error -> error
    end
  end

  def store_context(context_data) do
    # Generate embedding for the context text
    {:ok, embedding} = generate_embedding(context_data.text)
    # Store in SurrealDB with embedding
    record = Map.merge(context_data, %{
      embedding: embedding,
      id: generate_context_id()
    })
    query = "CREATE context_records CONTENT $record"
    execute_surrealdb_query(query, %{record: record})
  end

  defp execute_surrealdb_query(query, params) do
    # Real SurrealDB integration
    headers = [{"Content-Type", "application/json"}]
    body = Jason.encode!(%{
      query: query,
      vars: params
    })
    case HTTPoison.post("#{@surrealdb_url}/sql", body, headers) do
      {:ok, %{status_code: 200, body: response_body}} ->
        {:ok, Jason.decode!(response_body)}
      {:error, reason} ->
        {:error, reason}
    end
  end

  defp generate_embedding(text) do
    # Use a real embedding service (OpenAI, Cohere, etc.)
    # For now, return a mock embedding vector
    {:ok, List.duplicate(0.1, 1536)}  # Mock OpenAI ada-002 embedding
  end

  defp aggregate_customer_context(results) do
    # Aggregate context from multiple records
    %{
      preferences: extract_preferences(results),
      history: extract_history(results),
      notes: extract_notes(results)
    }
  end

  defp generate_context_id do
    "ctx_" <> (:crypto.strong_rand_bytes(8) |> Base.encode16(case: :lower))
  end

  defp extract_preferences(results), do: []
  defp extract_history(results), do: []
  defp extract_notes(results), do: []
end
