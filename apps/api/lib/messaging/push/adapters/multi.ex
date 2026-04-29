defmodule Messaging.Push.Adapters.Multi do
  @moduledoc """
  Routes by `device.platform`:

    - `:ios` → `Messaging.Push.Adapters.APNS`
    - `:android` → `Messaging.Push.Adapters.FCM`
    - `:web` → falls back to Console (Web Push lands later)

  Use this in prod once both APNs and FCM are wired up.
  """
  @behaviour Messaging.Push.Adapter

  alias Messaging.Push.Adapters.{APNS, Console, FCM}
  alias Messaging.Push.Device

  @impl true
  def send(%Device{platform: :ios} = d, n), do: APNS.send(d, n)
  def send(%Device{platform: :android} = d, n), do: FCM.send(d, n)
  def send(%Device{platform: :web} = d, n), do: Console.send(d, n)
end
