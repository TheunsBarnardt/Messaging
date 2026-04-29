defmodule Messaging.Push.Adapters.APNS do
  @moduledoc """
  Apple Push Notification service over HTTP/2 with token-based auth (p8).

  Configured via `:messaging, :apns`:

      config :messaging, :apns,
        team_id: System.fetch_env!("APNS_TEAM_ID"),
        key_id: System.fetch_env!("APNS_KEY_ID"),
        bundle_id: System.fetch_env!("APNS_BUNDLE_ID"),
        p8_key: System.fetch_env!("APNS_P8_KEY"),
        environment: :production    # or :sandbox

  Sends `content-available: 1` background notifications so the client's
  Notification Service Extension can decrypt locally and render the visible
  alert. (NSE is iOS-side work — see Phase 9 summary "Deferred".)

  This adapter currently STUBS the actual HTTP/2 dispatch — real APNs
  requires `chatterbox` or the like, plus a JWT signed under the p8 key
  using ES256 (which `joken` supports). Documented as a follow-up.
  """
  @behaviour Messaging.Push.Adapter

  alias Messaging.Push.Device

  @impl true
  def send(%Device{platform: :ios}, _notif) do
    {:error, :apns_credentials_not_configured}
  end

  def send(%Device{platform: other}, _notif) do
    {:error, {:unsupported_platform, other}}
  end
end
