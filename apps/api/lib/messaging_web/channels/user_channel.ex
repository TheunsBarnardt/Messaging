defmodule MessagingWeb.UserChannel do
  @moduledoc """
  Per-user inbox topic. Auth: socket's authenticated user must match the
  topic's user id. On join, the server pushes a `sync:initial` event with
  the user's conversation summaries and unread counts.

  Client → server events:

  - `sync:since` — payload `%{"conversation_id" => id, "since_seq" => n}`,
    replies with `%{messages: [...]}` (capped at 200).
  """
  use Phoenix.Channel

  alias Messaging.Conversations
  alias Messaging.Conversations.ConversationServer

  @impl true
  def join("user:" <> user_id, _params, socket) do
    if socket.assigns.current_user.id == user_id do
      send(self(), :after_join)
      {:ok, socket}
    else
      {:error, %{reason: "forbidden"}}
    end
  end

  @impl true
  def handle_info(:after_join, socket) do
    user_id = socket.assigns.current_user.id

    convs = Conversations.list_for_user(user_id, limit: 100)

    payload = %{
      conversations:
        Enum.map(convs, fn c ->
          %{
            id: c.id,
            type: c.type,
            last_message_seq: c.last_message_seq,
            last_message_at: c.last_message_at
          }
        end),
      unread_counts: Conversations.unread_counts(user_id)
    }

    push(socket, "sync:initial", payload)

    # Subscribe to inbox notifications for this user.
    Phoenix.PubSub.subscribe(Messaging.PubSub, "user:" <> user_id)
    {:noreply, socket}
  end

  def handle_info({:inbox_new, payload}, socket) do
    push(socket, "inbox:new", payload)
    {:noreply, socket}
  end

  # Cross-topic broadcasts via `Endpoint.broadcast/3` reach this process
  # because `:after_join` subscribed us to the PubSub topic. The channel
  # server forwards them through `handle_out/3`, so define a passthrough
  # that pushes every event to the socket. (Phoenix 1.7's default
  # implementation isn't being inherited here cleanly — explicit beats
  # implicit.)
  @impl true
  def handle_out(event, payload, socket) when is_binary(event) do
    push(socket, event, payload)
    {:noreply, socket}
  end

  @impl true
  def handle_in(
        "sync:since",
        %{"conversation_id" => conv_id, "since_seq" => since_seq},
        socket
      )
      when is_binary(conv_id) and is_integer(since_seq) do
    if Conversations.member?(conv_id, socket.assigns.current_user.id) do
      msgs =
        conv_id
        |> Conversations.messages_since(since_seq, limit: 200)
        |> Enum.map(&ConversationServer.render_message/1)

      {:reply, {:ok, %{messages: msgs}}, socket}
    else
      {:reply, {:error, %{reason: "forbidden"}}, socket}
    end
  end

  def handle_in("sync:since", _, socket) do
    {:reply, {:error, %{reason: "bad_request"}}, socket}
  end
end
