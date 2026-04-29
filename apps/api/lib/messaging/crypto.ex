defmodule Messaging.Crypto do
  @moduledoc """
  Server-side custodian of the long-term identity-key directory and per-
  conversation wrapped symmetric keys.

  The server **never sees plaintext message bodies** in this design — clients
  encrypt before send and decrypt after receive. The server only stores:

    1. Each user's X25519 identity *public* key (registered on first sign-in).
    2. Per-(conversation, member) `wrapped_key`s — the conversation's
       symmetric key encrypted under the member's identity public key.

  Phase 8 is an MVP using libsodium primitives instead of MLS — see
  `docs/adr/0003-e2e-encryption-mvp.md` for the deviation rationale and the
  MLS migration plan. Limitations carried forward:

    - No forward secrecy (one symmetric key per conversation, no ratchet).
    - No post-compromise security (no automatic key rotation on member change).
    - No multi-device support (one key per *user*; multi-device in Phase 12).
  """

  import Ecto.Query, warn: false

  alias Messaging.Accounts.User
  alias Messaging.Conversations
  alias Messaging.Crypto.{ConversationKey, UserKey}
  alias Messaging.Repo

  # ---------------------------------------------------------------------------
  # Identity keys
  # ---------------------------------------------------------------------------

  @doc """
  Register or replace a user's identity public key.

  Replacement is only allowed by the user themselves (the API surface enforces
  this; the context trusts its caller). The new public key bumps `version`.
  """
  @spec register_identity_key(User.t(), binary()) ::
          {:ok, UserKey.t()} | {:error, Ecto.Changeset.t()}
  def register_identity_key(%User{} = user, public_key) when is_binary(public_key) do
    case Repo.get_by(UserKey, user_id: user.id) do
      nil ->
        %UserKey{}
        |> UserKey.upsert_changeset(%{user_id: user.id, identity_public_key: public_key})
        |> Repo.insert()

      %UserKey{} = existing ->
        existing
        |> UserKey.upsert_changeset(%{
          user_id: user.id,
          identity_public_key: public_key,
          version: existing.version + 1
        })
        |> Repo.update()
    end
  end

  @spec get_identity_key(Ecto.UUID.t()) :: UserKey.t() | nil
  def get_identity_key(user_id) when is_binary(user_id) do
    Repo.get_by(UserKey, user_id: user_id)
  end

  @doc """
  Bulk lookup — returns `%{user_id => identity_public_key_bytes}` for the
  given user ids that have a key registered.
  """
  @spec lookup_identity_keys([Ecto.UUID.t()]) :: %{Ecto.UUID.t() => binary()}
  def lookup_identity_keys(user_ids) when is_list(user_ids) do
    Repo.all(
      from k in UserKey,
        where: k.user_id in ^user_ids,
        select: {k.user_id, k.identity_public_key}
    )
    |> Map.new()
  end

  # ---------------------------------------------------------------------------
  # Conversation keys
  # ---------------------------------------------------------------------------

  @doc """
  Persist a wrapped conversation key for a single recipient.

  Used by the conversation creator (or any admin posting keys for new
  members). The caller must already be a member of the conversation.
  """
  @spec post_wrapped_keys(User.t(), Ecto.UUID.t(), [
          %{
            recipient_id: Ecto.UUID.t(),
            wrapped_key: binary(),
            key_version: pos_integer() | nil
          }
        ]) :: {:ok, [ConversationKey.t()]} | {:error, term()}
  def post_wrapped_keys(%User{} = sender, conversation_id, entries) when is_list(entries) do
    if not Conversations.member?(conversation_id, sender.id) do
      {:error, :forbidden}
    else
      now = DateTime.utc_now()

      rows =
        Enum.map(entries, fn entry ->
          %{
            id: Ecto.UUID.generate(),
            conversation_id: conversation_id,
            recipient_id: Map.fetch!(entry, :recipient_id),
            sender_id: sender.id,
            key_version: Map.get(entry, :key_version, 1),
            wrapped_key: Map.fetch!(entry, :wrapped_key),
            inserted_at: now,
            updated_at: now
          }
        end)

      # Validate every entry up-front (size + presence). We don't run it
      # through Ecto.Multi because insert_all is much more efficient.
      Enum.find_value(rows, :ok, fn row ->
        cs =
          ConversationKey.upsert_changeset(
            %ConversationKey{},
            Map.drop(row, [:id, :inserted_at, :updated_at])
          )

        if cs.valid?, do: nil, else: {:error, cs}
      end)
      |> case do
        :ok ->
          {n, _} =
            Repo.insert_all(ConversationKey, rows,
              on_conflict: {:replace, [:wrapped_key, :sender_id, :updated_at]},
              conflict_target: [:conversation_id, :recipient_id, :key_version]
            )

          {:ok, n}

        {:error, _cs} = err ->
          err
      end
    end
  end

  @doc """
  Returns every wrapped key the calling user holds for the given conversation.
  Multiple rows are possible if the conversation has been re-keyed.
  """
  @spec my_wrapped_keys(User.t(), Ecto.UUID.t()) :: [ConversationKey.t()]
  def my_wrapped_keys(%User{} = user, conversation_id) do
    Repo.all(
      from k in ConversationKey,
        where: k.conversation_id == ^conversation_id and k.recipient_id == ^user.id,
        order_by: [desc: k.key_version]
    )
  end

  @doc """
  Returns every member of a conversation that does NOT yet have a wrapped
  key for the given key_version. Used by clients on join to know who they
  need to wrap a fresh key for.
  """
  @spec missing_recipients(User.t(), Ecto.UUID.t(), pos_integer()) ::
          {:ok, [Ecto.UUID.t()]} | {:error, :forbidden}
  def missing_recipients(%User{} = user, conversation_id, key_version) do
    if Conversations.member?(conversation_id, user.id) do
      members =
        Conversations.list_members(conversation_id)
        |> Enum.map(& &1.user_id)
        |> MapSet.new()

      have_keys =
        Repo.all(
          from k in ConversationKey,
            where:
              k.conversation_id == ^conversation_id and
                k.key_version == ^key_version,
            select: k.recipient_id
        )
        |> MapSet.new()

      {:ok, MapSet.difference(members, have_keys) |> MapSet.to_list()}
    else
      {:error, :forbidden}
    end
  end
end
