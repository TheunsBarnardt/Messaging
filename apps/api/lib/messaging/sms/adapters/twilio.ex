defmodule Messaging.SMS.Adapters.Twilio do
  @moduledoc """
  Twilio SMS adapter. Reads credentials from `:messaging, :twilio` config:

      config :messaging, :twilio,
        account_sid: System.fetch_env!("TWILIO_ACCOUNT_SID"),
        auth_token: System.fetch_env!("TWILIO_AUTH_TOKEN"),
        from: System.fetch_env!("TWILIO_FROM_NUMBER")

  The Tesla client is overridable via `:twilio_tesla_client` for testing
  (see `Tesla.Mock`).
  """
  @behaviour Messaging.SMS.Adapter

  require Logger

  @impl true
  def send_sms(phone_e164, body) do
    config = Application.fetch_env!(:messaging, :twilio)
    account_sid = Keyword.fetch!(config, :account_sid)
    auth_token = Keyword.fetch!(config, :auth_token)
    from = Keyword.fetch!(config, :from)

    url = "https://api.twilio.com/2010-04-01/Accounts/#{account_sid}/Messages.json"
    form = [{"To", phone_e164}, {"From", from}, {"Body", body}]

    request =
      Tesla.post(client(account_sid, auth_token), url, URI.encode_query(form),
        headers: [{"content-type", "application/x-www-form-urlencoded"}]
      )

    case request do
      {:ok, %Tesla.Env{status: status}} when status in 200..299 ->
        :ok

      {:ok, %Tesla.Env{status: 429}} ->
        {:error, :rate_limited}

      {:ok, %Tesla.Env{status: status, body: body}} ->
        Logger.warning("[SMS:twilio] non-success status=#{status} body=#{inspect(body)}")
        {:error, {:http_status, status}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp client(account_sid, auth_token) do
    middleware = [
      {Tesla.Middleware.BasicAuth, username: account_sid, password: auth_token},
      {Tesla.Middleware.Headers, [{"accept", "application/json"}]}
    ]

    case Application.get_env(:messaging, :twilio_tesla_client) do
      nil -> Tesla.client(middleware)
      override -> override
    end
  end
end
