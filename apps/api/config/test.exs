import Config

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :messaging, Messaging.Repo,
  username: System.get_env("POSTGRES_USER") || "messaging_dev",
  password: System.get_env("POSTGRES_PASSWORD") || "messaging_dev",
  hostname: System.get_env("POSTGRES_HOST") || "localhost",
  database: "messaging_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :messaging, MessagingWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "TBPqSel+c3rKlgV6DBz7pKFWY0ehWl+AucNHlkh/YHc7u8d2VajRoSEmB/xU0OEY",
  server: false

# In test we don't send emails
config :messaging, Messaging.Mailer, adapter: Swoosh.Adapters.Test

# Disable swoosh api client as it is only required for production adapters
config :swoosh, :api_client, false

# Print only warnings and errors during test
config :logger, level: :warning

# Skip push dispatch by default; tests that exercise pushes opt-in via
# `Application.put_env(:messaging, :push_enabled, true)` in their setup.
config :messaging, :push_enabled, false

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime
