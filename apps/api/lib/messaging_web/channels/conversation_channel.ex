defmodule MessagingWeb.ConversationChannel do
  @moduledoc """
  Per-conversation real-time channel. Auth: caller must be a member.

  Inbound events (client → server):

  - `message:send` `%{"client_msg_id", "body", "content_type"}` →
    ack `%{server_msg_id, seq}` (or existing message on dedupe)
  - `typing:start` / `typing:stop` — ephemeral, not persisted, throttled
    server-side to 1/sec per user per conversation
  - `read:cursor` `%{"seq" => n}` — calls `Conversations.mark_read/3`

  Outbound events (server → client):

  - `message:new` — full message payload
  - `typing:start`, `typing:stop` — `%{user_id}`
  - `read:cursor` — `%{user_id, seq}`
  """
  use Phoenix.Channel

  alias Messaging.Conversations
  alias Messaging.Conversations.ConversationServer

  @typing_throttle_ms 1_000

  @impl true
  def join("conversation:" <> conv_id, _params, socket) do
    if Conversations.member?(conv_id, socket.assigns.current_user.id) do
      Phoenix.PubSub.subscribe(Messaging.PubSub, "conversation:" <> conv_id)

      socket =
        socket
        |> assign(:conversation_id, conv_id)
        |> assign(:last_typing_emit, nil)

      {:ok, socket}
    else
      {:error, %{reason: "forbidden"}}
    end
  end

  # ---------------------------------------------------------------------------
  # Inbound events
  # ---------------------------------------------------------------------------

  @impl true
  def handle_in("message:send", params, socket) do
    user_id = socket.assigns.current_user.id
    conv_id = socket.assigns.conversation_id

    with {:ok, attrs} <- validate_send(params),
         %_{} = conv <- Conversations.get(conv_id),
         true <- Conversations.can_send?(conv, user_id) || :forbidden,
         :ok <- validate_media(attrs[:media_id], user_id, conv_id),
         {:ok, msg} <- ConversationServer.send_message(conv_id, user_id, attrs) do
      {:reply, {:ok, %{server_msg_id: msg.id, seq: msg.seq}}, socket}
    else
      :forbidden ->
        {:reply, {:error, %{reason: "forbidden"}}, socket}

      {:error, reason} when is_binary(reason) ->
        {:reply, {:error, %{reason: reason}}, socket}

      {:error, _} ->
        {:reply, {:error, %{reason: "send_failed"}}, socket}

      _ ->
        {:reply, {:error, %{reason: "send_failed"}}, socket}
    end
  end

  def handle_in("typing:start", _params, socket) do
    handle_typing(socket, :start)
  end

  def handle_in("typing:stop", _params, socket) do
    handle_typing(socket, :stop)
  end

  def handle_in("read:cursor", %{"seq" => seq}, socket) when is_integer(seq) and seq >= 0 do
    user_id = socket.assigns.current_user.id
    conv_id = socket.assigns.conversation_id

    case Conversations.mark_read(user_id, conv_id, seq) do
      :ok ->
        broadcast_from!(socket, "read:cursor", %{user_id: user_id, seq: seq})
        {:reply, :ok, socket}

      {:error, _} ->
        {:reply, {:error, %{reason: "mark_read_failed"}}, socket}
    end
  end

  def handle_in(_, _, socket), do: {:reply, {:error, %{reason: "unknown_event"}}, socket}

  # ---------------------------------------------------------------------------
  # PubSub fan-in
  # ---------------------------------------------------------------------------

  intercept [
    "typing:start",
    "typing:stop",
    "read:cursor",
    "member:added",
    "member:removed",
    "member:left"
  ]

  @impl true
  def handle_info({:message_new, payload}, socket) do
    push(socket, "message:new", payload)
    {:noreply, socket}
  end

  @impl true
  def handle_out(event, payload, socket) do
    push(socket, event, payload)
    {:noreply, socket}
  end

  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------

  # Encrypted body — the canonical Phase 8+ path. `body_ciphertext` is base64
  # of an opaque blob produced by the client (typically nonce || ciphertext).
  defp validate_send(%{"body_ciphertext" => b64} = params) when is_binary(b64) do
    case decode_b64(b64) do
      {:ok, ct} ->
        {:ok,
         %{
           body_ciphertext: ct,
           body_plaintext: nil,
           content_type: parse_content_type(params["content_type"]),
           client_msg_id: stringify(params["client_msg_id"]),
           media_id: stringify(params["media_id"])
         }}

      :error ->
        {:error, "invalid_ciphertext"}
    end
  end

  # Plaintext body — kept for the dev path / pre-Phase 8 clients. New clients
  # should send body_ciphertext.
  defp validate_send(%{"body" => body} = params) when is_binary(body) do
    {:ok,
     %{
       body_plaintext: body,
       content_type: parse_content_type(params["content_type"]),
       client_msg_id: stringify(params["client_msg_id"]),
       media_id: stringify(params["media_id"])
     }}
  end

  # Media-only message (no body, no ciphertext).
  defp validate_send(%{"media_id" => media_id} = params) when is_binary(media_id) do
    {:ok,
     %{
       body_plaintext: stringify(params["body"]),
       content_type: parse_content_type(params["content_type"]),
       client_msg_id: stringify(params["client_msg_id"]),
       media_id: media_id
     }}
  end

  defp validate_send(_), do: {:error, "bad_request"}

  defp decode_b64(b64) do
    case Base.decode64(b64, padding: false) do
      {:ok, bytes} ->
        {:ok, bytes}

      :error ->
        case Base.decode64(b64) do
          {:ok, bytes} -> {:ok, bytes}
          :error -> :error
        end
    end
  end

  defp validate_media(nil, _user_id, _conv_id), do: :ok

  defp validate_media(media_id, user_id, conv_id) when is_binary(media_id) do
    case Messaging.Media.get(media_id) do
      nil ->
        {:error, "media_not_found"}

      %Messaging.Media.Asset{owner_id: owner_id} when owner_id != user_id ->
        {:error, "media_not_owner"}

      %Messaging.Media.Asset{status: status} when status != :uploaded ->
        {:error, "media_not_uploaded"}

      %Messaging.Media.Asset{conversation_id: nil} ->
        :ok

      %Messaging.Media.Asset{conversation_id: ^conv_id} ->
        :ok

      %Messaging.Media.Asset{} ->
        {:error, "media_wrong_conversation"}
    end
  end

  defp parse_content_type(nil), do: :text
  defp parse_content_type("text"), do: :text
  defp parse_content_type("image"), do: :image
  defp parse_content_type("video"), do: :video
  defp parse_content_type("audio"), do: :audio
  defp parse_content_type("file"), do: :file
  defp parse_content_type(_), do: :text

  defp stringify(nil), do: nil
  defp stringify(s) when is_binary(s), do: s
  defp stringify(_), do: nil

  defp handle_typing(socket, kind) do
    now = System.monotonic_time(:millisecond)
    prev = socket.assigns.last_typing_emit

    if is_nil(prev) or now - prev > @typing_throttle_ms do
      event = if kind == :start, do: "typing:start", else: "typing:stop"
      broadcast_from!(socket, event, %{user_id: socket.assigns.current_user.id})
      {:reply, {:ok, %{broadcast: true}}, assign(socket, :last_typing_emit, now)}
    else
      {:reply, {:ok, %{broadcast: false, throttled: true}}, socket}
    end
  end
end
