defmodule Messaging.SMS.Adapters.ConsoleTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Messaging.SMS.Adapters.Console

  setup do
    prev = Logger.level()
    Logger.configure(level: :info)
    on_exit(fn -> Logger.configure(level: prev) end)
    :ok
  end

  test "returns :ok and logs the redacted phone" do
    log =
      capture_log(fn ->
        assert :ok = Console.send_sms("+14155552671", "hello")
      end)

    assert log =~ "[SMS:console]"
    assert log =~ "***2671"
    refute log =~ "+14155552671"
    assert log =~ "hello"
  end
end
