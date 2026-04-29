defmodule Messaging.SMS.Adapters.TwilioTest do
  use ExUnit.Case, async: false

  alias Messaging.SMS.Adapters.Twilio

  setup do
    Application.put_env(:messaging, :twilio,
      account_sid: "ACtest",
      auth_token: "tok",
      from: "+15555550000"
    )

    on_exit(fn -> Application.delete_env(:messaging, :twilio_tesla_client) end)
    :ok
  end

  test "POSTs to the Twilio Messages endpoint and returns :ok on 201" do
    Application.put_env(
      :messaging,
      :twilio_tesla_client,
      Tesla.client([], Tesla.Mock)
    )

    Tesla.Mock.mock(fn
      %{method: :post, url: url, body: body} ->
        assert url == "https://api.twilio.com/2010-04-01/Accounts/ACtest/Messages.json"
        assert body =~ "To=%2B14155552671"
        assert body =~ "From=%2B15555550000"
        assert body =~ "Body=hello"
        %Tesla.Env{status: 201, body: ~s({"sid":"SMxxx"})}
    end)

    assert :ok = Twilio.send_sms("+14155552671", "hello")
  end

  test "returns {:error, :rate_limited} on 429" do
    Application.put_env(
      :messaging,
      :twilio_tesla_client,
      Tesla.client([], Tesla.Mock)
    )

    Tesla.Mock.mock(fn _ -> %Tesla.Env{status: 429, body: ""} end)

    assert {:error, :rate_limited} = Twilio.send_sms("+14155552671", "hi")
  end

  test "returns {:error, {:http_status, ...}} on other 4xx/5xx" do
    Application.put_env(
      :messaging,
      :twilio_tesla_client,
      Tesla.client([], Tesla.Mock)
    )

    Tesla.Mock.mock(fn _ -> %Tesla.Env{status: 500, body: ""} end)

    assert {:error, {:http_status, 500}} = Twilio.send_sms("+14155552671", "hi")
  end
end
