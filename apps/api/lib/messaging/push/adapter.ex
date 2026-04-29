defmodule Messaging.Push.Adapter do
  @moduledoc """
  Behaviour for push-notification adapters. The dispatcher routes per-device
  via this callback. The adapter chooses what to do based on `device.platform`.
  """

  alias Messaging.Push.Device

  @type reason ::
          :unregistered
          | :bad_device_token
          | :rate_limited
          | :network
          | term()

  @callback send(Device.t(), Messaging.Push.notification()) :: :ok | {:error, reason()}
end
