defmodule Messaging.Conversations.ConversationServer do
  @moduledoc """
  Per-conversation actor. All writes for a given conversation go through this
  process so that `seq` is assigned by a single writer, eliminating gaps and
  duplicates without distributed locking.

  Started lazily by `Messaging.Conversations.ConversationSupervisor` on first
  message; idle for 5 minutes and then exits. State (current seq + a small
  recent-message buffer) is rebuilt from Postgres on the next message.

  Public API
  ----------

      send_message(conv_id, sender_id, attrs)

  - `attrs.client_msg_id` — optional, dedupes against `messages` unique index
  - `attrs.content_type`  — defaults to `:text`
  - `attrs.body_plaintext` / `attrs.body_ciphertext`

  Returns `{:ok, %Message{}}` on success.

  ## Broadcasts

  On every successful insert the server broadcasts on:
    - `conversation:<conv_id>` — event `"message:new"`, full payload
    - `user:<member_id>` — event `"inbox:new"`, lightweight notification
  """

  use GenServer

  require Logger

  alias Messaging.Conversations
  alias Messaging.Conversations.Message
  alias Phoenix.PubSub

  @registry Messaging.Conversations.Registry
  @supervisor Messaging.Conversations.ConversationSupervisor
  @idle_timeout :timer.minutes(5)
  @recent_buffer_size 50

  # ---------------------------------------------------------------------------
  # Client API
  # ---------------------------------------------------------------------------

  @spec send_message(Ecto.UUID.t(), Ecto.UUID.t(), map()) ::
          {:ok, Message.t()} | {:error, term()}
  def send_message(conversation_id, sender_id, attrs) when is_binary(conversation_id) do
    pid = ensure_started(conversation_id)
    GenServer.call(pid, {:send_message, sender_id, attrs}, 30_000)
  end

  @spec recent_messages(Ecto.UUID.t()) :: [Message.t()]
  def recent_messages(conversation_id) do
    case Registry.lookup(@registry, conversation_id) do
      [{pid, _}] -> GenServer.call(pid, :recent_messages)
      [] -> []
    end
  end

  @doc false
  def ensure_started(conversation_id) do
    case Registry.lookup(@registry, conversation_id) do
      [{pid, _}] ->
        pid

      [] ->
        case DynamicSupervisor.start_child(
               @supervisor,
               {__MODULE__, conversation_id}
             ) do
          {:ok, pid} -> pid
          {:error, {:already_started, pid}} -> pid
          {:error, reason} -> raise "ConversationServer failed to start: #{inspect(reason)}"
        end
    end
  end

  # ---------------------------------------------------------------------------
  # GenServer
  # ---------------------------------------------------------------------------

  def child_spec(conversation_id) do
    %{
      id: {__MODULE__, conversation_id},
      start: {__MODULE__, :start_link, [conversation_id]},
      restart: :transient
    }
  end

  def start_link(conversation_id) do
    GenServer.start_link(__MODULE__, conversation_id,
      name: {:via, Registry, {@registry, conversation_id}}
    )
  end

  @impl true
  def init(conversation_id) do
    state = %{
      conversation_id: conversation_id,
      recent: :queue.new()
    }

    {:ok, state, @idle_timeout}
  end

  @impl true
  def handle_call({:send_message, sender_id, attrs}, _from, state) do
    case maybe_dedupe(state.conversation_id, sender_id, attrs) do
      {:dedupe, msg} ->
        {:reply, {:ok, msg}, state, @idle_timeout}

      :insert ->
        seq = Conversations.next_seq(state.conversation_id)

        case Conversations.insert_message(state.conversation_id, sender_id, seq, attrs) do
          {:ok, msg} ->
            broadcast(state.conversation_id, msg)
            {:reply, {:ok, msg}, push_recent(state, msg), @idle_timeout}

          {:error, %Ecto.Changeset{} = cs} = err ->
            Logger.warning("ConversationServer insert failed: #{inspect(cs.errors)}")
            {:reply, err, state, @idle_timeout}

          {:error, _} = err ->
            {:reply, err, state, @idle_timeout}
        end
    end
  end

  @impl true
  def handle_call(:recent_messages, _from, state) do
    {:reply, :queue.to_list(state.recent), state, @idle_timeout}
  end

  @impl true
  def handle_info(:timeout, state) do
    {:stop, :normal, state}
  end

  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------

  defp maybe_dedupe(conv_id, sender_id, %{client_msg_id: cid}) when is_binary(cid) do
    case Conversations.find_existing_by_client_id(conv_id, sender_id, cid) do
      nil -> :insert
      msg -> {:dedupe, msg}
    end
  end

  defp maybe_dedupe(_, _, _), do: :insert

  defp push_recent(state, msg) do
    queue = :queue.in(msg, state.recent)

    queue =
      if :queue.len(queue) > @recent_buffer_size do
        {_, rest} = :queue.out(queue)
        rest
      else
        queue
      end

    %{state | recent: queue}
  end

  defp broadcast(conversation_id, %Message{} = msg) do
    payload = render_message(msg)

    PubSub.broadcast(
      Messaging.PubSub,
      "conversation:" <> conversation_id,
      {:message_new, payload}
    )

    notif = %{
      conversation_id: conversation_id,
      message_id: msg.id,
      seq: msg.seq,
      sender_id: msg.sender_id
    }

    for member <- Conversations.list_members(conversation_id) do
      PubSub.broadcast(
        Messaging.PubSub,
        "user:" <> member.user_id,
        {:inbox_new, %{conversation_id: conversation_id, seq: msg.seq, message_id: msg.id}}
      )

      # Fan out a push notification to every member except the sender. Async
      # (Task) so a slow APNs/FCM round-trip doesn't block the conversation
      # actor. Set `:push_enabled, false` to skip entirely in tests that
      # don't exercise pushes.
      if member.user_id != msg.sender_id and
           Application.get_env(:messaging, :push_enabled, true) do
        Task.Supervisor.start_child(Messaging.TaskSupervisor, fn ->
          Messaging.Push.dispatch(member.user_id, notif)
        end)
      end
    end

    :ok
  end

  @doc false
  def render_message(%Message{} = m) do
    %{
      id: m.id,
      conversation_id: m.conversation_id,
      sender_id: m.sender_id,
      seq: m.seq,
      content_type: m.content_type,
      body_plaintext: m.body_plaintext,
      body_ciphertext: encode_ciphertext(m.body_ciphertext),
      client_msg_id: m.client_msg_id,
      media_id: m.media_id,
      inserted_at: m.inserted_at,
      edited_at: m.edited_at,
      deleted_at: m.deleted_at
    }
  end

  defp encode_ciphertext(nil), do: nil
  defp encode_ciphertext(b) when is_binary(b), do: Base.encode64(b, padding: false)
end
