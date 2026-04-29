defmodule Messaging.Push.Adapters.Multi do
  @moduledoc """
  Routes by `device.platform`:

    - `:ios` → `Messaging.Push.Adapters.APNS`
    - `:android` → `Messaging.Push.Adapters.FCM`
    - `:web` → `Messaging.Push.Adapters.WebPush` (currently a stub returning
      `{:error, :web_push_not_configured}`; fill in when VAPID creds are wired)

  Use this in prod once APNs / FCM / Web Push are wired up.
  """
  @behaviour Messaging.Push.Adapter

  alias Messaging.Push.Adapters.{APNS, FCM, WebPush}
  alias Messaging.Push.Device

  @impl true
  def send(%Device{platform: :ios} = d, n), do: APNS.send(d, n)
  def send(%Device{platform: :android} = d, n), do: FCM.send(d, n)
  def send(%Device{platform: :web} = d, n), do: WebPush.send(d, n)
end
