# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :messaging,
  ecto_repos: [Messaging.Repo],
  generators: [timestamp_type: :utc_datetime, binary_id: true]

# Redis (for refresh-token revocation index, rate limiting in later phases)
config :messaging, :redis,
  host: System.get_env("REDIS_HOST") || "localhost",
  port: String.to_integer(System.get_env("REDIS_PORT") || "6379")

# Guardian — JWT issuance.
# secret_key is a placeholder; prod MUST override via runtime.exs.
# Phase 13 will switch to RS256 with a key file.
config :messaging, Messaging.Auth.Guardian,
  issuer: "messaging",
  ttl: {15, :minute},
  allowed_algos: ["HS512"],
  secret_key:
    System.get_env("GUARDIAN_SECRET_KEY") ||
      "dev_only_guardian_secret_key_change_me_change_me_change_me_change_me"

# Configures the endpoint
config :messaging, MessagingWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [json: MessagingWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Messaging.PubSub,
  live_view: [signing_salt: "zj2B5Cp6"]

# Configures the mailer
#
# By default it uses the "Local" adapter which stores the emails
# locally. You can see the emails in your browser, at "/dev/mailbox".
#
# For production it's recommended to configure a different adapter
# at the `config/runtime.exs`.
config :messaging, Messaging.Mailer, adapter: Swoosh.Adapters.Local

# Configures Elixir's Logger
config :logger, :console,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Rate limiter (Hammer) — ETS backend for dev/test; Redis-backed in prod (Phase 13)
config :hammer,
  backend:
    {Hammer.Backend.ETS,
     [
       expiry_ms: 60_000 * 60 * 4,
       cleanup_interval_ms: 60_000 * 10
     ]}

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
