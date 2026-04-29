defmodule Messaging.Push.Adapters.Console do
  @moduledoc """
  Dev push adapter — logs the would-be notification instead of dispatching.
  """
  @behaviour Messaging.Push.Adapter

  require Logger

  alias Messaging.Push.Device

  @impl true
  def send(%Device{} = device, %{} = notif) do
    token = redact(device.push_token)

    Logger.info(
      "[push:console] platform=#{device.platform} token=#{token} " <>
        "conv=#{notif.conversation_id} seq=#{notif.seq} sender=#{notif.sender_id || "nil"}"
    )

    :ok
  end

  defp redact(token) when is_binary(token) and byte_size(token) >= 8 do
    "#{binary_part(token, 0, 4)}…#{binary_part(token, byte_size(token) - 4, 4)}"
  end

  defp redact(_), do: "***"
end
