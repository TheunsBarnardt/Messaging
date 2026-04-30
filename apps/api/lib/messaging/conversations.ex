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
    Event,
    Invite,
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
          {:ok, _} ->
            conv = get(conv_id)
            broadcast_conversation_new(conv, [user_a, user_b])
            {:ok, conv}

          {:error, _step, reason, _} ->
            {:error, reason}
        end
    end
  end

  def get_or_create_direct(_, _), do: {:error, :same_user}

  # When a conversation is freshly created, push the summary to every
  # member's `user:<id>` topic so their sidebar updates without waiting
  # for a re-join. The user channel forwards this event verbatim.
  defp broadcast_conversation_new(%Conversation{} = c, member_ids) do
    payload = %{
      id: c.id,
      type: c.type,
      name: c.name,
      last_message_seq: c.last_message_seq,
      last_message_at: c.last_message_at
    }

    for uid <- member_ids do
      MessagingWeb.Endpoint.broadcast("user:#{uid}", "conversation:new", payload)
    end

    :ok
  end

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
          :client_msg_id,
          :media_id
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

  # ---------------------------------------------------------------------------
  # Groups — CRUD
  # ---------------------------------------------------------------------------

  @doc """
  Creates a group conversation. The creator is automatically the `owner`. Other
  members are added with role `:member`. Idempotency on the conversation row
  is the caller's job (use a deterministic id if needed).
  """
  @spec create_group(User.t(), %{
          required(:name) => String.t(),
          optional(:avatar_url) => String.t() | nil,
          optional(:settings) => map(),
          optional(:member_ids) => [Ecto.UUID.t()]
        }) ::
          {:ok, Conversation.t()} | {:error, Ecto.Changeset.t() | term()}
  def create_group(%User{} = creator, attrs) do
    name = Map.fetch!(attrs, :name)
    avatar_url = Map.get(attrs, :avatar_url)
    settings = Map.merge(Conversation.default_settings(), Map.get(attrs, :settings, %{}))
    member_ids = Map.get(attrs, :member_ids, []) |> Enum.uniq()
    extra_member_ids = Enum.reject(member_ids, &(&1 == creator.id))

    conv_id = Ecto.UUID.generate()
    now = DateTime.utc_now()

    multi =
      Multi.new()
      |> Multi.insert(
        :conversation,
        Conversation.create_changeset(%Conversation{}, %{
          id: conv_id,
          type: :group,
          name: name,
          avatar_url: avatar_url,
          settings: settings,
          created_by: creator.id
        })
      )
      |> Multi.insert(
        :owner_member,
        ConversationMember.create_changeset(%ConversationMember{}, %{
          conversation_id: conv_id,
          user_id: creator.id,
          role: :owner,
          joined_at: now
        })
      )
      |> Multi.insert(
        :created_event,
        Event.create_changeset(%Event{}, %{
          conversation_id: conv_id,
          type: :created,
          actor_id: creator.id,
          payload: %{"name" => name, "settings" => settings}
        })
      )

    multi =
      Enum.reduce(extra_member_ids, multi, fn user_id, m ->
        m
        |> Multi.insert(
          {:member, user_id},
          ConversationMember.create_changeset(%ConversationMember{}, %{
            conversation_id: conv_id,
            user_id: user_id,
            role: :member,
            joined_at: now
          })
        )
        |> Multi.insert(
          {:event_added, user_id},
          Event.create_changeset(%Event{}, %{
            conversation_id: conv_id,
            type: :member_added,
            actor_id: creator.id,
            payload: %{"user_id" => user_id}
          })
        )
      end)

    case Repo.transaction(multi) do
      {:ok, _} -> {:ok, get(conv_id)}
      {:error, _step, reason, _} -> {:error, reason}
    end
  end

  @doc "Updates `name`, `avatar_url`, or `settings` on a group conversation."
  @spec update_group(Conversation.t(), User.t(), map()) ::
          {:ok, Conversation.t()} | {:error, Ecto.Changeset.t() | term()}
  def update_group(%Conversation{type: :group} = conv, %User{} = actor, attrs) do
    cs = Conversation.settings_changeset(conv, attrs)

    if cs.valid? do
      Multi.new()
      |> Multi.update(:conversation, cs)
      |> Multi.run(:events, fn _repo, _ ->
        events =
          for {field, type} <- [
                {:name, :name_changed},
                {:avatar_url, :avatar_changed},
                {:settings, :settings_changed}
              ],
              Map.has_key?(cs.changes, field) do
            %{
              id: Ecto.UUID.generate(),
              conversation_id: conv.id,
              type: type,
              actor_id: actor.id,
              payload: %{Atom.to_string(field) => Map.get(cs.changes, field)},
              inserted_at: DateTime.utc_now()
            }
          end

        case Repo.insert_all(Event, events) do
          {n, _} -> {:ok, n}
        end
      end)
      |> Repo.transaction()
      |> case do
        {:ok, %{conversation: c}} -> {:ok, c}
        {:error, _step, reason, _} -> {:error, reason}
      end
    else
      {:error, %{cs | action: :update}}
    end
  end

  def update_group(_, _, _), do: {:error, :not_a_group}

  # ---------------------------------------------------------------------------
  # Groups — membership
  # ---------------------------------------------------------------------------

  @doc "Adds a user to a conversation as a `:member`. Idempotent."
  @spec add_member(Conversation.t(), User.t(), Ecto.UUID.t()) ::
          {:ok, ConversationMember.t()} | {:error, term()}
  def add_member(%Conversation{} = conv, %User{} = actor, user_id) when is_binary(user_id) do
    now = DateTime.utc_now()

    case Repo.get_by(ConversationMember, conversation_id: conv.id, user_id: user_id) do
      %ConversationMember{} = m ->
        {:ok, m}

      nil ->
        Multi.new()
        |> Multi.insert(
          :member,
          ConversationMember.create_changeset(%ConversationMember{}, %{
            conversation_id: conv.id,
            user_id: user_id,
            role: :member,
            joined_at: now
          })
        )
        |> Multi.insert(
          :event,
          Event.create_changeset(%Event{}, %{
            conversation_id: conv.id,
            type: :member_added,
            actor_id: actor.id,
            payload: %{"user_id" => user_id}
          })
        )
        |> Repo.transaction()
        |> case do
          {:ok, %{member: m}} ->
            broadcast_member_event(conv.id, "member:added", %{
              user_id: user_id,
              actor_id: actor.id
            })

            {:ok, m}

          {:error, _, reason, _} ->
            {:error, reason}
        end
    end
  end

  @doc "Removes a user from a conversation. The owner cannot be removed."
  @spec remove_member(Conversation.t(), User.t(), Ecto.UUID.t()) :: :ok | {:error, term()}
  def remove_member(%Conversation{} = conv, %User{} = actor, user_id) do
    case Repo.get_by(ConversationMember, conversation_id: conv.id, user_id: user_id) do
      nil ->
        :ok

      %ConversationMember{role: :owner} ->
        {:error, :cannot_remove_owner}

      %ConversationMember{} = m ->
        type = if user_id == actor.id, do: :member_left, else: :member_removed

        Multi.new()
        |> Multi.delete(:member, m)
        |> Multi.insert(
          :event,
          Event.create_changeset(%Event{}, %{
            conversation_id: conv.id,
            type: type,
            actor_id: actor.id,
            payload: %{"user_id" => user_id}
          })
        )
        |> Repo.transaction()
        |> case do
          {:ok, _} ->
            event = if type == :member_left, do: "member:left", else: "member:removed"

            broadcast_member_event(conv.id, event, %{
              user_id: user_id,
              actor_id: actor.id
            })

            :ok

          {:error, _, reason, _} ->
            {:error, reason}
        end
    end
  end

  defp broadcast_member_event(conv_id, event, payload) do
    Phoenix.PubSub.broadcast(
      Messaging.PubSub,
      "conversation:" <> conv_id,
      %Phoenix.Socket.Broadcast{
        topic: "conversation:" <> conv_id,
        event: event,
        payload: payload
      }
    )

    :ok
  end

  @doc "Changes a member's role. Cannot demote the owner."
  @spec change_role(Conversation.t(), User.t(), Ecto.UUID.t(), :owner | :admin | :member) ::
          {:ok, ConversationMember.t()} | {:error, term()}
  def change_role(%Conversation{} = conv, %User{} = actor, user_id, new_role)
      when new_role in [:owner, :admin, :member] do
    case Repo.get_by(ConversationMember, conversation_id: conv.id, user_id: user_id) do
      nil ->
        {:error, :not_a_member}

      %ConversationMember{role: :owner} when new_role != :owner ->
        {:error, :cannot_demote_owner}

      %ConversationMember{} = m ->
        Multi.new()
        |> Multi.update(:member, Ecto.Changeset.change(m, %{role: new_role}))
        |> Multi.insert(
          :event,
          Event.create_changeset(%Event{}, %{
            conversation_id: conv.id,
            type: :role_changed,
            actor_id: actor.id,
            payload: %{
              "user_id" => user_id,
              "from" => Atom.to_string(m.role),
              "to" => Atom.to_string(new_role)
            }
          })
        )
        |> Repo.transaction()
        |> case do
          {:ok, %{member: m}} -> {:ok, m}
          {:error, _, reason, _} -> {:error, reason}
        end
    end
  end

  @spec member_role(Ecto.UUID.t(), Ecto.UUID.t()) :: :owner | :admin | :member | nil
  def member_role(conversation_id, user_id) do
    Repo.one(
      from m in ConversationMember,
        where: m.conversation_id == ^conversation_id and m.user_id == ^user_id,
        select: m.role
    )
  end

  @doc """
  Returns true if the given user is allowed to send messages in the
  conversation, based on the `who_can_send` setting.
  """
  @spec can_send?(Conversation.t(), Ecto.UUID.t()) :: boolean()
  def can_send?(%Conversation{type: :direct}, _user_id), do: true

  def can_send?(%Conversation{type: :group, settings: settings} = conv, user_id) do
    case member_role(conv.id, user_id) do
      nil ->
        false

      role ->
        case Map.get(settings || %{}, "who_can_send", "everyone") do
          "everyone" -> true
          "admins" -> role in [:owner, :admin]
          _ -> false
        end
    end
  end

  @doc "Same idea as `can_send?/2` but for adding new members."
  @spec can_add_members?(Conversation.t(), Ecto.UUID.t()) :: boolean()
  def can_add_members?(%Conversation{type: :group, settings: settings} = conv, user_id) do
    case member_role(conv.id, user_id) do
      nil ->
        false

      role ->
        case Map.get(settings || %{}, "who_can_add_members", "everyone") do
          "everyone" -> true
          "admins" -> role in [:owner, :admin]
          _ -> false
        end
    end
  end

  def can_add_members?(_, _), do: false

  # ---------------------------------------------------------------------------
  # Invites
  # ---------------------------------------------------------------------------

  @doc """
  Creates a new invite for a group. `expires_at` and `max_uses` are optional.
  Returns the persisted invite (with its random token).
  """
  @spec create_invite(Conversation.t(), User.t(), keyword()) ::
          {:ok, Invite.t()} | {:error, term()}
  def create_invite(conv, creator, opts \\ [])

  def create_invite(%Conversation{type: :group} = conv, %User{} = creator, opts) do
    token = generate_invite_token()

    attrs = %{
      conversation_id: conv.id,
      token: token,
      created_by: creator.id,
      expires_at: opts[:expires_at],
      max_uses: opts[:max_uses]
    }

    Multi.new()
    |> Multi.insert(:invite, Invite.create_changeset(%Invite{}, attrs))
    |> Multi.insert(
      :event,
      fn %{invite: i} ->
        Event.create_changeset(%Event{}, %{
          conversation_id: conv.id,
          type: :invite_created,
          actor_id: creator.id,
          payload: %{"invite_id" => i.id}
        })
      end
    )
    |> Repo.transaction()
    |> case do
      {:ok, %{invite: i}} -> {:ok, i}
      {:error, _, reason, _} -> {:error, reason}
    end
  end

  def create_invite(_, _, _), do: {:error, :not_a_group}

  @spec revoke_invite(Invite.t(), User.t()) :: {:ok, Invite.t()} | {:error, term()}
  def revoke_invite(%Invite{revoked_at: nil} = invite, %User{} = actor) do
    Multi.new()
    |> Multi.update(
      :invite,
      Ecto.Changeset.change(invite, %{revoked_at: DateTime.utc_now()})
    )
    |> Multi.insert(
      :event,
      Event.create_changeset(%Event{}, %{
        conversation_id: invite.conversation_id,
        type: :invite_revoked,
        actor_id: actor.id,
        payload: %{"invite_id" => invite.id}
      })
    )
    |> Repo.transaction()
    |> case do
      {:ok, %{invite: i}} -> {:ok, i}
      {:error, _, reason, _} -> {:error, reason}
    end
  end

  def revoke_invite(_, _), do: {:error, :already_revoked}

  @doc """
  Redeems an invite token, adding the user as a `:member`. Idempotent if the
  user is already a member; otherwise increments `use_count` and inserts the
  member + event rows.
  """
  @spec redeem_invite(String.t(), User.t()) ::
          {:ok, Conversation.t()} | {:error, :invalid | :inactive | term()}
  def redeem_invite(token, %User{} = user) when is_binary(token) do
    case Repo.get_by(Invite, token: token) do
      nil ->
        {:error, :invalid}

      %Invite{} = invite ->
        if Invite.active?(invite) do
          do_redeem_invite(invite, user)
        else
          {:error, :inactive}
        end
    end
  end

  defp do_redeem_invite(%Invite{} = invite, user) do
    case Repo.get_by(ConversationMember,
           conversation_id: invite.conversation_id,
           user_id: user.id
         ) do
      %ConversationMember{} ->
        {:ok, get(invite.conversation_id)}

      nil ->
        now = DateTime.utc_now()

        Multi.new()
        |> Multi.insert(
          :member,
          ConversationMember.create_changeset(%ConversationMember{}, %{
            conversation_id: invite.conversation_id,
            user_id: user.id,
            role: :member,
            joined_at: now
          })
        )
        |> Multi.update(
          :invite,
          Ecto.Changeset.change(invite, %{use_count: invite.use_count + 1})
        )
        |> Multi.insert(
          :event_redeem,
          Event.create_changeset(%Event{}, %{
            conversation_id: invite.conversation_id,
            type: :invite_redeemed,
            actor_id: user.id,
            payload: %{"invite_id" => invite.id}
          })
        )
        |> Multi.insert(
          :event_join,
          Event.create_changeset(%Event{}, %{
            conversation_id: invite.conversation_id,
            type: :member_joined,
            actor_id: user.id,
            payload: %{"user_id" => user.id, "via" => "invite"}
          })
        )
        |> Repo.transaction()
        |> case do
          {:ok, _} -> {:ok, get(invite.conversation_id)}
          {:error, _, reason, _} -> {:error, reason}
        end
    end
  end

  @doc "Lists invites for a group conversation, most-recent first."
  @spec list_invites(Conversation.t()) :: [Invite.t()]
  def list_invites(%Conversation{} = conv) do
    Repo.all(
      from i in Invite, where: i.conversation_id == ^conv.id, order_by: [desc: i.inserted_at]
    )
  end

  @doc "Reads the audit/event log for a conversation."
  @spec list_events(Conversation.t(), keyword()) :: [Event.t()]
  def list_events(%Conversation{} = conv, opts \\ []) do
    limit = Keyword.get(opts, :limit, 200)

    Repo.all(
      from e in Event,
        where: e.conversation_id == ^conv.id,
        order_by: [desc: e.inserted_at],
        limit: ^limit
    )
  end

  defp generate_invite_token do
    :crypto.strong_rand_bytes(16) |> Base.url_encode64(padding: false)
  end
end
