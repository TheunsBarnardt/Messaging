defmodule Messaging.Calls do
  @moduledoc """
  Public API for voice/video calls (Phase 11).

  Architecture:

    - LiveKit SFU handles media. We never proxy media bytes.
    - The backend is a *signaling and authorization* layer:
      1. `start/3` mints a LiveKit JWT, persists a `Call` row, broadcasts
         `call:invite` to every other member of the conversation.
      2. `join/2` mints a JWT for a specific participant.
      3. `decline/2`, `end_call/2` flip status and broadcast `call:ended`.
    - The client opens a WebSocket directly to LiveKit (`config :messaging,
      :livekit, :ws_url`) using the JWT.

  E2E media encryption (insertable streams / SFrame) is deferred — see
  PHASE_11_SUMMARY.md. The MVP relies on TLS for transport security and
  LiveKit's own room-level isolation.
  """

  import Ecto.Query, warn: false

  alias Messaging.Accounts.User
  alias Messaging.Calls.{Call, Token}
  alias Messaging.Conversations
  alias Messaging.Conversations.{Conversation, ConversationMember}
  alias Messaging.Repo

  @doc """
  Start a call in `conversation_id`. Returns the Call record + a JWT for
  the initiator, plus the LiveKit WebSocket URL.

  Broadcasts `call:invite` on each other member's `user:<id>` topic so
  their client can ring.
  """
  @spec start(Conversation.t() | binary(), User.t(), %{kind: :audio | :video}) ::
          {:ok, %{call: Call.t(), token: String.t(), ws_url: String.t()}}
          | {:error, term()}
  def start(%Conversation{} = conv, %User{} = user, %{kind: kind})
      when kind in [:audio, :video] do
    with :ok <- assert_member(conv.id, user.id) do
      room_name = "conv-#{conv.id}-#{System.system_time(:millisecond)}"

      case %Call{}
           |> Call.create_changeset(%{
             conversation_id: conv.id,
             initiator_id: user.id,
             room_name: room_name,
             kind: kind,
             status: :ringing
           })
           |> Repo.insert() do
        {:ok, call} ->
          token = Token.mint!(user, room_name, can_publish: true, can_subscribe: true)
          broadcast_invite(call, conv, user)
          {:ok, %{call: call, token: token, ws_url: ws_url()}}

        {:error, cs} ->
          {:error, cs}
      end
    end
  end

  def start(conversation_id, %User{} = user, attrs) when is_binary(conversation_id) do
    case Conversations.get(conversation_id) do
      nil -> {:error, :not_found}
      conv -> start(conv, user, attrs)
    end
  end

  @doc """
  Mint a fresh token for an existing ringing/active call. Used on the
  recipient side after they accept.
  """
  @spec join(Call.t() | binary(), User.t()) ::
          {:ok, %{call: Call.t(), token: String.t(), ws_url: String.t()}}
          | {:error, term()}
  def join(%Call{} = call, %User{} = user) do
    with :ok <- assert_member(call.conversation_id, user.id),
         :ok <- assert_joinable(call) do
      call =
        case call.status do
          :ringing ->
            {:ok, c} =
              call
              |> Call.status_changeset(%{
                status: :active,
                started_at: DateTime.utc_now()
              })
              |> Repo.update()

            broadcast_to_members(call.conversation_id, "call:active", %{
              call_id: c.id,
              room_name: c.room_name
            })

            c

          _ ->
            call
        end

      token = Token.mint!(user, call.room_name, can_publish: true, can_subscribe: true)
      {:ok, %{call: call, token: token, ws_url: ws_url()}}
    end
  end

  def join(call_id, %User{} = user) when is_binary(call_id) do
    case Repo.get(Call, call_id) do
      nil -> {:error, :not_found}
      call -> join(call, user)
    end
  end

  @doc """
  Recipient declines a ringing call. No-op if already ended/declined.
  """
  @spec decline(Call.t() | binary(), User.t()) :: {:ok, Call.t()} | {:error, term()}
  def decline(call_or_id, user), do: end_with_status(call_or_id, user, :declined)

  @doc """
  End an active call (or mark a ringing one as missed when the timer fires).
  Idempotent — calling on an ended call is a no-op.
  """
  @spec end_call(Call.t() | binary(), User.t(), :ended | :missed) ::
          {:ok, Call.t()} | {:error, term()}
  def end_call(call_or_id, user, status \\ :ended) do
    end_with_status(call_or_id, user, status)
  end

  @doc "List recent calls visible to this user (member of the conversation)."
  @spec list_for_user(User.t(), keyword()) :: [Call.t()]
  def list_for_user(%User{id: uid}, opts \\ []) do
    limit = opts[:limit] || 100

    Repo.all(
      from c in Call,
        join: m in ConversationMember,
        on: m.conversation_id == c.conversation_id and m.user_id == ^uid,
        order_by: [desc: c.inserted_at],
        limit: ^limit
    )
  end

  @doc "Look up by id, with member check."
  @spec get_for_user(binary(), User.t()) :: {:ok, Call.t()} | {:error, :not_found}
  def get_for_user(id, %User{} = user) do
    case Repo.get(Call, id) do
      nil ->
        {:error, :not_found}

      call ->
        case assert_member(call.conversation_id, user.id) do
          :ok -> {:ok, call}
          err -> err
        end
    end
  end

  # ---------------------------------------------------------------------------

  defp end_with_status(%Call{} = call, %User{} = user, status) do
    with :ok <- assert_member(call.conversation_id, user.id) do
      cond do
        call.status in [:ended, :missed, :declined] ->
          {:ok, call}

        true ->
          {:ok, updated} =
            call
            |> Call.status_changeset(%{status: status, ended_at: DateTime.utc_now()})
            |> Repo.update()

          broadcast_to_members(call.conversation_id, "call:ended", %{
            call_id: updated.id,
            status: Atom.to_string(status)
          })

          {:ok, updated}
      end
    end
  end

  defp end_with_status(call_id, user, status) when is_binary(call_id) do
    case Repo.get(Call, call_id) do
      nil -> {:error, :not_found}
      call -> end_with_status(call, user, status)
    end
  end

  defp assert_member(conversation_id, user_id) do
    q =
      from m in ConversationMember,
        where: m.conversation_id == ^conversation_id and m.user_id == ^user_id,
        select: 1

    case Repo.one(q) do
      nil -> {:error, :forbidden}
      _ -> :ok
    end
  end

  defp assert_joinable(%Call{status: s}) when s in [:ringing, :active], do: :ok
  defp assert_joinable(_), do: {:error, :not_joinable}

  defp broadcast_invite(%Call{} = call, %Conversation{} = conv, %User{} = initiator) do
    members =
      from(m in ConversationMember, where: m.conversation_id == ^conv.id, select: m.user_id)
      |> Repo.all()

    payload = %{
      call_id: call.id,
      conversation_id: conv.id,
      room_name: call.room_name,
      kind: Atom.to_string(call.kind),
      initiator_id: initiator.id,
      initiator_name: initiator.display_name,
      initiated_at: DateTime.to_iso8601(call.inserted_at)
    }

    for uid <- members, uid != initiator.id do
      MessagingWeb.Endpoint.broadcast("user:#{uid}", "call:invite", payload)
    end

    :ok
  end

  defp broadcast_to_members(conversation_id, event, payload) do
    members =
      from(m in ConversationMember,
        where: m.conversation_id == ^conversation_id,
        select: m.user_id
      )
      |> Repo.all()

    payload = Map.put(payload, :conversation_id, conversation_id)

    for uid <- members do
      MessagingWeb.Endpoint.broadcast("user:#{uid}", event, payload)
    end

    :ok
  end

  defp ws_url, do: Application.fetch_env!(:messaging, :livekit) |> Keyword.fetch!(:ws_url)
end
