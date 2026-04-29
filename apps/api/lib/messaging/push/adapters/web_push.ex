defmodule Messaging.Push.Adapters.WebPush do
  @moduledoc """
  Stub adapter for the Web Push (VAPID) protocol.

  When fleshed out:

    - VAPID keypair (P-256) read from `:messaging, :web_push` config.
    - JWT signed (ES256) over `{aud: endpoint_origin, sub: "mailto:...", exp}`.
    - HTTP POST to `subscription.endpoint` with headers
      `TTL`, `Authorization: vapid t=<jwt>, k=<public_key_b64u>`,
      `Content-Encoding: aes128gcm`, body = the encrypted payload.
    - Payload encryption uses RFC 8291 (Web Push Message Encryption).

  For now we return `{:error, :web_push_not_configured}` so `Push.record_failure/2`
  treats it as a transient failure rather than killing the device.
  """
  @behaviour Messaging.Push.Adapter

  require Logger

  alias Messaging.Push.Device

  @impl true
  def send(%Device{} = device, _notif) do
    Logger.debug("[push:web] platform=web subscription=#{inspect_token(device.push_token)}")
    {:error, :web_push_not_configured}
  end

  defp inspect_token(token) when is_binary(token) and byte_size(token) > 32 do
    binary_part(token, 0, 32) <> "…"
  end

  defp inspect_token(token), do: token
end
