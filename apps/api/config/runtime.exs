import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/messaging start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :messaging, MessagingWeb.Endpoint, server: true
end

if config_env() == :prod do
  # JSON-structured logs for prod; pretty (default) in dev/test.
  config :logger, :default_formatter,
    format: {Jason, :encode_to_iodata!},
    metadata: [:request_id, :module, :function, :line]

  config :messaging, :sms_adapter, Messaging.SMS.Adapters.Twilio
  config :messaging, :push_adapter, Messaging.Push.Adapters.Multi

  # OpenTelemetry (Phase 14). Reads the standard OTLP env vars so the
  # collector endpoint can be supplied via ECS task env or AWS X-Ray
  # ADOT sidecar without code changes. No-op when the OTel deps aren't
  # in the build (see mix.exs commented block).
  if Code.ensure_loaded?(:opentelemetry) do
    config :opentelemetry,
      resource: %{
        "service.name" => "messaging-api",
        "service.version" => Application.spec(:messaging, :vsn) |> to_string(),
        "deployment.environment" => "prod"
      },
      span_processor: :batch,
      traces_exporter: :otlp

    if endpoint = System.get_env("OTEL_EXPORTER_OTLP_ENDPOINT") do
      config :opentelemetry_exporter,
        otlp_protocol: :http_protobuf,
        otlp_endpoint: endpoint
    end
  end

  config :messaging, :redis,
    host: System.fetch_env!("REDIS_HOST"),
    port: String.to_integer(System.fetch_env!("REDIS_PORT"))

  config :messaging, Messaging.Auth.Guardian,
    issuer: "messaging",
    ttl: {15, :minute},
    allowed_algos: ["HS512"],
    secret_key: System.fetch_env!("GUARDIAN_SECRET_KEY")

  config :messaging, :twilio,
    account_sid: System.fetch_env!("TWILIO_ACCOUNT_SID"),
    auth_token: System.fetch_env!("TWILIO_AUTH_TOKEN"),
    from: System.fetch_env!("TWILIO_FROM_NUMBER")

  # Phase 13: ECS passes DB_* component env vars (sourced from
  # Secrets Manager). Fall back to a single DATABASE_URL for
  # compatibility with simpler hosting (Fly, render).
  database_url =
    System.get_env("DATABASE_URL") ||
      case {System.get_env("DB_HOST"), System.get_env("DB_NAME"), System.get_env("DB_USER"),
            System.get_env("DB_PASSWORD")} do
        {host, name, user, pass}
        when is_binary(host) and is_binary(name) and is_binary(user) and is_binary(pass) ->
          port = System.get_env("DB_PORT") || "5432"
          "ecto://#{URI.encode(user)}:#{URI.encode(pass)}@#{host}:#{port}/#{name}"

        _ ->
          raise """
          environment variable DATABASE_URL is missing (or DB_HOST/DB_NAME/DB_USER/DB_PASSWORD).
          """
      end

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  config :messaging, Messaging.Repo,
    # ssl: true,
    url: database_url,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10"),
    socket_options: maybe_ipv6

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  # Phase 13: Allow SECRET_KEY_BASE to default to GUARDIAN_SECRET_KEY when
  # the deploy doesn't separately mint one. Phoenix uses it for cookie
  # signing only — we don't rely on cookies, but the value must exist.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      System.get_env("GUARDIAN_SECRET_KEY") ||
      raise """
      environment variable SECRET_KEY_BASE (or GUARDIAN_SECRET_KEY) is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host = System.get_env("PHX_HOST") || "example.com"
  port = String.to_integer(System.get_env("PORT") || "4000")

  config :messaging, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :messaging, MessagingWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://hexdocs.pm/bandit/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0},
      port: port
    ],
    secret_key_base: secret_key_base

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :messaging, MessagingWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://hexdocs.pm/plug/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :messaging, MessagingWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.

  # ## Configuring the mailer
  #
  # In production you need to configure the mailer to use a different adapter.
  # Also, you may need to configure the Swoosh API client of your choice if you
  # are not using SMTP. Here is an example of the configuration:
  #
  #     config :messaging, Messaging.Mailer,
  #       adapter: Swoosh.Adapters.Mailgun,
  #       api_key: System.get_env("MAILGUN_API_KEY"),
  #       domain: System.get_env("MAILGUN_DOMAIN")
  #
  # For this example you need include a HTTP client required by Swoosh API client.
  # Swoosh supports Hackney and Finch out of the box:
  #
  #     config :swoosh, :api_client, Swoosh.ApiClient.Hackney
  #
  # See https://hexdocs.pm/swoosh/Swoosh.html#module-installation for details.
end
