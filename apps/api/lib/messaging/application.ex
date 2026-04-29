defmodule Messaging.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      MessagingWeb.Telemetry,
      Messaging.Repo,
      {DNSCluster, query: Application.get_env(:messaging, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Messaging.PubSub},
      {Finch, name: Messaging.Finch},
      {Redix,
       host: Application.get_env(:messaging, :redis)[:host] || "localhost",
       port: Application.get_env(:messaging, :redis)[:port] || 6379,
       name: Messaging.Redix},
      {Registry, keys: :unique, name: Messaging.Conversations.Registry},
      {DynamicSupervisor,
       strategy: :one_for_one, name: Messaging.Conversations.ConversationSupervisor},
      {Task.Supervisor, name: Messaging.TaskSupervisor},
      MessagingWeb.Endpoint
    ]

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Messaging.Supervisor]
    result = Supervisor.start_link(children, opts)

    # Wire OTel after everything else is up — no-op when deps aren't loaded.
    Messaging.Telemetry.Otel.setup()

    result
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    MessagingWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
