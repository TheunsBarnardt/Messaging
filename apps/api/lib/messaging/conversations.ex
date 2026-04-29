defmodule Messaging.Conversations do
  @moduledoc """
  Public API for the Conversations bounded context.

  ## Conversation IDs

  For 1:1 (`:direct`) conversations the id is deterministic:

      sha256(min(user_a, user_b) || max(user_a, user_b))[:16]

  This means looking up "the conversation between A and B" is O(1) without a
  database query.

  ## Single-writer guarantee

  All write paths route through `Messaging.Conversations.ConversationServer`
  (a per-conversation GenServer). This module exposes read paths and helpers
  used by the GenServer; do not call `insert_message/4` directly from
  application code unless you are inside the conversation actor.
  """

  import Ecto.Query, warn: false

  alias Ecto.Multi
  alias Messaging.Repo
  alias Messaging.Accounts.User

  alias Messaging.Conversations.{
    Conversation,
    ConversationMember,
    Message,
    MessageInbox
  }

  # ---------------------------------------------------------------------------
  # IDs
  # ---------------------------------------------------------------------------

  @doc """
  Deterministic 1:1 conversation id derived from the two participating user
  ids. Returns a 16-byte UUID-like binary id (as a UUID string).
  """
  @spec direct_id(Ecto.UUID.t(), Ecto.UUID.t()) :: Ecto.UUID.t()
  def direct_id(user_a, user_b) when is_binary(user_a) and is_binary(user_b) do
    [low, high] = Enum.sort([user_a, user_b])

    :crypto.hash(:sha256, low <> high)
    |> binary_part(0, 16)
    # Force UUID v4 / variant bits so the result is a valid UUID
    |> set_uuid_v4_bits()
    |> Ecto.UUID.cast!()
  end

  defp set_uuid_v4_bits(<<a::6-bytes, _b::4, c::12-bits, _d::2, e::62-bits>>) do
    <<a::binary, 0b0100::4, c::bitstring, 0b10::2, e::bitstring>>
  end

  # ---------------------------------------------------------------------------
  # Lookups
  # ---------------------------------------------------------------------------

  @spec get(Ecto.UUID.t()) :: Conversation.t() | nil
  def get(id), do: Repo.get(Conversation, id)

  @spec list_for_user(Ecto.UUID.t(), keyword()) :: [Conversation.t()]
  def list_for_user(user_id, opts \\ []) do
    limit = Keyword.get(opts, :limit, 50)
    before = Keyword.get(opts, :before)

    base =
      from c in Conversation,
        join: m in ConversationMember,
        on: m.conversation_id == c.id,
        where: m.user_id == ^user_id,
        order_by: [desc_nulls_last: c.last_message_at],
        limit: ^limit

    base =
      if before do
        from c in base, where: c.last_message_at < ^before
      else
        base
      end

    Repo.all(base)
  end

  @spec member?(Ecto.UUID.t(), Ecto.UUID.t()) :: boolean()
  def member?(conversation_id, user_id) do
    Repo.exists?(
      from m in ConversationMember,
        where: m.conversation_id == ^conversation_id and m.user_id == ^user_id
    )
  end

  @spec list_members(Ecto.UUID.t()) :: [ConversationMember.t()]
  def list_members(conversation_id) do
    Repo.all(from m in ConversationMember, where: m.conversation_id == ^conversation_id)
  end

  # ---------------------------------------------------------------------------
  # Direct conversation creation
  # ---------------------------------------------------------------------------

  @doc """
  Idempotently returns the 1:1 conversation between two users, creating it
  (and its two members) on first call.
  """
  @spec get_or_create_direct(Ecto.UUID.t(), Ecto.UUID.t()) ::
          {:ok, Conversation.t()} | {:error, term()}
  def get_or_create_direct(user_a, user_b) when user_a != user_b do
    conv_id = direct_id(user_a, user_b)

    case get(conv_id) do
      %Conversation{} = c ->
        {:ok, c}

      nil ->
        now = DateTime.utc_now()

        Multi.new()
        |> Multi.insert(
          :conversation,
          Conversation.create_changeset(%Conversation{}, %{id: conv_id, type: :direct}),
          on_conflict: :nothing,
          conflict_target: :id
        )
        |> Multi.insert(
          :member_a,
          ConversationMember.create_changeset(%ConversationMember{}, %{
            conversation_id: conv_id,
            user_id: user_a,
            joined_at: now
          }),
          on_conflict: :nothing,
          conflict_target: [:conversation_id, :user_id]
        )
        |> Multi.insert(
          :member_b,
          ConversationMember.create_changeset(%ConversationMember{}, %{
            conversation_id: conv_id,
            user_id: user_b,
            joined_at: now
          }),
          on_conflict: :nothing,
          conflict_target: [:conversation_id, :user_id]
        )
        |> Repo.transaction()
        |> case do
          {:ok, _} -> {:ok, get(conv_id)}
          {:error, _step, reason, _} -> {:error, reason}
        end
    end
  end

  def get_or_create_direct(_, _), do: {:error, :same_user}

  # ---------------------------------------------------------------------------
  # Read cursors
  # ---------------------------------------------------------------------------

  @doc """
  Update the user's `last_read_seq` for a conversation, and stamp `read_at`
  on every inbox row at or below that seq.
  """
  @spec mark_read(Ecto.UUID.t(), Ecto.UUID.t(), non_neg_integer()) :: :ok | {:error, term()}
  def mark_read(user_id, conversation_id, seq) when is_integer(seq) and seq >= 0 do
    now = DateTime.utc_now()

    Multi.new()
    |> Multi.update_all(
      :member,
      from(m in ConversationMember,
        where:
          m.conversation_id == ^conversation_id and
            m.user_id == ^user_id and
            m.last_read_seq < ^seq
      ),
      set: [last_read_seq: seq]
    )
    |> Multi.update_all(
      :inbox,
      from(i in MessageInbox,
        where:
          i.conversation_id == ^conversation_id and
            i.user_id == ^user_id and
            i.seq <= ^seq and
            is_nil(i.read_at)
      ),
      set: [read_at: now]
    )
    |> Repo.transaction()
    |> case do
      {:ok, _} -> :ok
      {:error, _step, reason, _} -> {:error, reason}
    end
  end

  # ---------------------------------------------------------------------------
  # Sync — used by ConversationServer & Channel
  # ---------------------------------------------------------------------------

  @doc """
  Returns up to `limit` messages in `conversation_id` whose seq is greater than
  `since_seq`, ordered ascending by seq.
  """
  @spec messages_since(Ecto.UUID.t(), non_neg_integer(), keyword()) :: [Message.t()]
  def messages_since(conversation_id, since_seq, opts \\ []) do
    limit = Keyword.get(opts, :limit, 200)

    Repo.all(
      from m in Message,
        where: m.conversation_id == ^conversation_id and m.seq > ^since_seq,
        order_by: [asc: m.seq],
        limit: ^limit
    )
  end

  @doc """
  For a user, returns a `%{conv_id => unread_count}` map used to populate
  the initial sync payload.
  """
  @spec unread_counts(Ecto.UUID.t()) :: %{Ecto.UUID.t() => non_neg_integer()}
  def unread_counts(user_id) do
    rows =
      Repo.all(
        from i in MessageInbox,
          where: i.user_id == ^user_id and is_nil(i.read_at),
          group_by: i.conversation_id,
          select: {i.conversation_id, count(i.message_id)}
      )

    Map.new(rows)
  end

  # ---------------------------------------------------------------------------
  # Internal — write paths used by ConversationServer
  # ---------------------------------------------------------------------------

  @doc false
  @spec next_seq(Ecto.UUID.t()) :: non_neg_integer()
  def next_seq(conversation_id) do
    {1, [seq]} =
      Repo.update_all(
        from(c in Conversation,
          where: c.id == ^conversation_id,
          select: c.last_message_seq
        ),
        inc: [last_message_seq: 1]
      )

    seq
  end

  @doc false
  def insert_message(conversation_id, sender_id, seq, attrs) do
    now = DateTime.utc_now()
    members = list_members(conversation_id)

    base_attrs =
      Map.merge(
        %{
          conversation_id: conversation_id,
          sender_id: sender_id,
          seq: seq,
          content_type: :text
        },
        Map.take(attrs, [
          :body_ciphertext,
          :body_plaintext,
          :content_type,
          :client_msg_id
        ])
      )

    cs = Message.create_changeset(%Message{}, base_attrs)

    Multi.new()
    |> Multi.insert(:message, cs)
    |> Multi.insert_all(:inbox, MessageInbox, fn %{message: msg} ->
      Enum.map(members, fn m ->
        %{
          user_id: m.user_id,
          conversation_id: msg.conversation_id,
          seq: msg.seq,
          message_id: msg.id,
          delivered_at: nil,
          read_at: nil
        }
      end)
    end)
    |> Multi.update_all(
      :conversation,
      fn _ -> from(c in Conversation, where: c.id == ^conversation_id) end,
      set: [last_message_at: now]
    )
    |> Repo.transaction()
    |> case do
      {:ok, %{message: msg}} -> {:ok, msg}
      {:error, _step, reason, _} -> {:error, reason}
    end
  end

  @doc false
  @spec find_existing_by_client_id(Ecto.UUID.t(), Ecto.UUID.t(), String.t()) ::
          Message.t() | nil
  def find_existing_by_client_id(_conv_id, _sender_id, nil), do: nil

  def find_existing_by_client_id(conv_id, sender_id, client_msg_id)
      when is_binary(client_msg_id) do
    Repo.one(
      from m in Message,
        where:
          m.conversation_id == ^conv_id and
            m.sender_id == ^sender_id and
            m.client_msg_id == ^client_msg_id
    )
  end

  # convenience for tests
  @doc false
  def __reset_seq__(conversation_id) do
    Repo.update_all(from(c in Conversation, where: c.id == ^conversation_id),
      set: [last_message_seq: 0, last_message_at: nil]
    )
  end

  @doc false
  def assert_user_exists(%User{}), do: :ok
end
