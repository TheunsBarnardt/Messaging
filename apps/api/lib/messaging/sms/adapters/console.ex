defmodule Messaging.SMS.Adapters.Console do
  @moduledoc """
  Dev adapter — logs SMS to the console instead of dispatching them.
  """
  @behaviour Messaging.SMS.Adapter

  require Logger

  @impl true
  def send_sms(phone_e164, body) do
    Logger.info("[SMS:console] to=#{redact(phone_e164)} body=#{inspect(body)}")
    :ok
  end

  defp redact(phone) when is_binary(phone) and byte_size(phone) >= 4 do
    last4 = binary_part(phone, byte_size(phone) - 4, 4)
    "***#{last4}"
  end

  defp redact(_), do: "***"
end
