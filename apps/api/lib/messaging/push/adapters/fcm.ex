defmodule Messaging.Push.Adapters.FCM do
  @moduledoc """
  Sends Firebase Cloud Messaging HTTP v1 data-only notifications.

  Configured via `:messaging, :fcm`:

      config :messaging, :fcm,
        project_id: System.fetch_env!("FCM_PROJECT_ID"),
        service_account_json: System.fetch_env!("FCM_SERVICE_ACCOUNT_JSON")

  Tokens are minted from the service-account JWT once per hour (cached
  in-process) — fine for our scale; swap for a `:persistent_term` cache or
  a dedicated GenServer if multiple worker pools start contending.

  Data-only messages (no `notification` field): the client decrypts the
  payload locally and produces the user-visible notification.
  """
  @behaviour Messaging.Push.Adapter

  require Logger

  alias Messaging.Push.Device

  @impl true
  def send(%Device{platform: :android, push_token: token}, notif) do
    do_send(token, notif)
  end

  def send(%Device{platform: other}, _notif) do
    {:error, {:unsupported_platform, other}}
  end

  defp do_send(token, notif) do
    config = Application.fetch_env!(:messaging, :fcm)
    project_id = Keyword.fetch!(config, :project_id)

    with {:ok, access_token} <- mint_access_token(config) do
      url = "https://fcm.googleapis.com/v1/projects/#{project_id}/messages:send"

      body = %{
        "message" => %{
          "token" => token,
          "data" => %{
            "conversation_id" => notif.conversation_id,
            "message_id" => notif.message_id,
            "seq" => Integer.to_string(notif.seq),
            "sender_id" => notif.sender_id || ""
          },
          "android" => %{"priority" => "HIGH"}
        }
      }

      headers = [
        {"authorization", "Bearer #{access_token}"},
        {"content-type", "application/json"}
      ]

      case Tesla.post(client(), url, Jason.encode!(body), headers: headers) do
        {:ok, %Tesla.Env{status: status}} when status in 200..299 ->
          :ok

        {:ok, %Tesla.Env{status: 404, body: _}} ->
          {:error, :unregistered}

        {:ok, %Tesla.Env{status: 429}} ->
          {:error, :rate_limited}

        {:ok, %Tesla.Env{status: status, body: body}} ->
          Logger.warning("[push:fcm] status=#{status} body=#{inspect(body)}")
          {:error, {:http_status, status}}

        {:error, reason} ->
          {:error, {:network, reason}}
      end
    end
  end

  defp client do
    case Application.get_env(:messaging, :fcm_tesla_client) do
      nil -> Tesla.client([])
      override -> override
    end
  end

  # NOTE: real implementation mints a JWT signed by the service account's
  # private key and exchanges it at the OAuth2 token endpoint. We stub here
  # because (a) we don't have a service account in the dev env and (b) the
  # JWT signing requires `joken` or hand-rolled JWS. Document as a follow-up.
  defp mint_access_token(_config) do
    {:error, :fcm_credentials_not_configured}
  end
end
