defmodule Messaging.SMS do
  @moduledoc """
  Public entry point for sending SMS. Delegates to the adapter configured
  under `:messaging, :sms_adapter`.
  """

  @spec send_sms(String.t(), String.t()) :: :ok | {:error, term()}
  def send_sms(phone_e164, body) do
    adapter().send_sms(phone_e164, body)
  end

  defp adapter do
    Application.fetch_env!(:messaging, :sms_adapter)
  end
end
