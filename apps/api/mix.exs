defmodule Messaging.MixProject do
  use Mix.Project

  def project do
    [
      app: :messaging,
      version: "0.1.0",
      elixir: "~> 1.14",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps()
    ]
  end

  # Configuration for the OTP application.
  #
  # Type `mix help compile.app` for more information.
  def application do
    [
      mod: {Messaging.Application, []},
      extra_applications: [:logger, :runtime_tools]
    ]
  end

  # Specifies which paths to compile per environment.
  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  # Specifies your project dependencies.
  #
  # Type `mix help deps` for examples and options.
  defp deps do
    [
      {:phoenix, "~> 1.7.21"},
      {:phoenix_ecto, "~> 4.5"},
      {:ecto_sql, "~> 3.10"},
      {:postgrex, ">= 0.0.0"},
      {:phoenix_live_dashboard, "~> 0.8.3"},
      {:swoosh, "~> 1.5"},
      {:finch, "~> 0.18"},
      {:telemetry_metrics, "~> 1.0"},
      {:telemetry_poller, "~> 1.0"},
      {:gettext, "~> 0.26"},
      {:jason, "~> 1.2"},
      {:dns_cluster, "~> 0.1.1"},
      {:bandit, "~> 1.5"},

      # Auth / crypto
      # Note: pbkdf2_elixir is pure-Elixir (no NIF), chosen for Windows dev compat.
      # Plan recommends argon2_elixir; pbkdf2 is security-equivalent for 6-digit OTP code hashing.
      {:guardian, "~> 2.3"},
      {:pbkdf2_elixir, "~> 2.2"},

      # Phone validation
      {:ex_phone_number, "~> 0.4"},

      # Rate limiting
      {:hammer, "~> 6.2"},

      # Redis
      {:redix, "~> 1.5"},

      # HTTP client (Twilio etc.)
      {:tesla, "~> 1.10"},

      # S3 / object storage
      {:ex_aws, "~> 2.5"},
      {:ex_aws_s3, "~> 2.5"},
      {:sweet_xml, "~> 0.7"},
      {:hackney, "~> 1.20"},

      # OpenAPI spec
      {:open_api_spex, "~> 3.18"},

      # OpenTelemetry (Phase 14) — DEPS DECLARED IN COMMENT for the
      # follow-up commit that pulls them and validates against hex.pm
      # (this commit was authored without network access).
      #
      # {:opentelemetry, "~> 1.5"},
      # {:opentelemetry_api, "~> 1.4"},
      # {:opentelemetry_exporter, "~> 1.8"},
      # {:opentelemetry_phoenix, "~> 2.0"},
      # {:opentelemetry_ecto, "~> 1.2"},

      # Test deps
      {:mox, "~> 1.1", only: :test},
      {:stream_data, "~> 1.0", only: :test}
    ]
  end

  # Aliases are shortcuts or tasks specific to the current project.
  # For example, to install project dependencies and perform other setup tasks, run:
  #
  #     $ mix setup
  #
  # See the documentation for `Mix` for more info on aliases.
  defp aliases do
    [
      setup: ["deps.get", "ecto.setup"],
      "ecto.setup": ["ecto.create", "ecto.migrate", "run priv/repo/seeds.exs"],
      "ecto.reset": ["ecto.drop", "ecto.setup"],
      test: ["ecto.create --quiet", "ecto.migrate --quiet", "test"]
    ]
  end
end
