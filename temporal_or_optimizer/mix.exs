defmodule TemporalOrOptimizer.MixProject do
  use Mix.Project

  def project do
    [
      app: :temporal_or_optimizer,
      version: "0.1.0",
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  # Run "mix help compile.app" to learn about applications.
  def application do
    [
      extra_applications: [:logger],
      mod: {TemporalOrOptimizer.Application, []}
    ]
  end

  # Run "mix help deps" to learn about dependencies.
  defp deps do
    [
      # Core Phoenix dependencies
      {:phoenix, "~> 1.7"},
      {:phoenix_ecto, "~> 4.4"},
      {:phoenix_pubsub, "~> 2.1"},
      {:phoenix_live_view, "~> 0.19"},
      {:phoenix_live_dashboard, "~> 0.8"},

      # Database and ORM
      {:ecto_sql, "~> 3.10"},
      {:postgrex, "~> 0.17"},

      # Background jobs
      {:oban, "~> 2.17"},

      # Feature flags (disabled for now)
      # {:fun_with_flags, "~> 1.11"},

      # Circuit breaker pattern
      {:fuse, "~> 2.5"},

      # HTTP client for external APIs
      {:httpoison, "~> 2.0"},
      {:tesla, "~> 1.8"},
    {:req_fuse, ">= 0.2.0"},


      # JSON handling
      {:jason, "~> 1.4"},
      {:poison, "~> 5.0"},

      # GraphQL
      {:absinthe, "~> 1.7"},
      {:absinthe_plug, "~> 1.5"},
      {:absinthe_phoenix, "~> 2.0"},

      # Configuration management
      {:configparser_ex, "~> 4.0"},

      # Development and testing
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:phoenix_live_reload, "~> 1.4", only: :dev}
    ]
  end
end
