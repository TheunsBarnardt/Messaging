defmodule Messaging.SMS.Adapter do
  @moduledoc """
  Behaviour for SMS sending. Implementations live under `Messaging.SMS.Adapters.*`.

  Concrete adapters are wired up via application config:

      config :messaging, :sms_adapter, Messaging.SMS.Adapters.Console

  Use `Messaging.SMS.send_sms/2` rather than calling adapters directly so
  the configured implementation can be swapped per environment.
  """

  @type phone_e164 :: String.t()
  @type body :: String.t()
  @type reason :: :rate_limited | :invalid_number | :unknown | term()

  @callback send_sms(phone_e164(), body()) :: :ok | {:error, reason()}
end
