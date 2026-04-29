defmodule Messaging.Crypto.ConversationKey do
  @moduledoc """
  A symmetric conversation key wrapped under one recipient's identity public
  key. There is one row per (conversation, recipient, version): the same
  conversation key is wrapped once per member.

  Server treats `wrapped_key` as opaque.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Messaging.Accounts.User
  alias Messaging.Conversations.Conversation

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @timestamps_opts [type: :utc_datetime_usec]

  @max_wrapped_size 256

  schema "conversation_keys" do
    belongs_to :conversation, Conversation
    belongs_to :recipient, User, foreign_key: :recipient_id
    belongs_to :sender, User, foreign_key: :sender_id
    field :key_version, :integer, default: 1
    field :wrapped_key, :binary

    timestamps()
  end

  def upsert_changeset(ck, attrs) do
    ck
    |> cast(attrs, [:conversation_id, :recipient_id, :sender_id, :key_version, :wrapped_key])
    |> validate_required([:conversation_id, :recipient_id, :wrapped_key])
    |> validate_change(:wrapped_key, fn _, v ->
      cond do
        not is_binary(v) -> [{:wrapped_key, "must be binary"}]
        byte_size(v) == 0 -> [{:wrapped_key, "must not be empty"}]
        byte_size(v) > @max_wrapped_size -> [{:wrapped_key, "too large"}]
        true -> []
      end
    end)
    |> unique_constraint(:wrapped_key,
      name: :conversation_keys_conversation_id_recipient_id_key_version_inde
    )
  end
end
