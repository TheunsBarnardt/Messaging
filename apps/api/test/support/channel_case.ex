defmodule MessagingWeb.ChannelCase do
  @moduledoc """
  Test case for Phoenix Channels. Sets up a SQL sandbox per test.
  """
  use ExUnit.CaseTemplate

  using do
    quote do
      import Phoenix.ChannelTest
      import MessagingWeb.ChannelCase

      @endpoint MessagingWeb.Endpoint
    end
  end

  setup tags do
    Messaging.DataCase.setup_sandbox(tags)
    Messaging.DataCase.kill_conversation_servers()
    :ok
  end
end
