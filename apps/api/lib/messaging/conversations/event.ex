defmodule Messaging.Conversations.Event do
  @moduledoc """
  Append-only event log of group/conversation lifecycle changes. The
  `conversation_members` table is the projection of these events; this table
  is the audit trail.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Messaging.Conversations.Conversation
  alias Messaging.Accounts.User

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @timestamps_opts [type: :utc_datetime_usec, updated_at: false]

  @types ~w(
    created
    member_joined
    member_left
    member_added
    member_removed
    role_changed
    settings_changed
    name_changed
    avatar_changed
    invite_created
    invite_revoked
    invite_redeemed
  )a

  schema "conversation_events" do
    belongs_to :conversation, Conversation
    field :type, Ecto.Enum, values: @types
    belongs_to :actor, User, foreign_key: :actor_id
    field :payload, :map, default: %{}

    timestamps()
  end

  def create_changeset(event, attrs) do
    event
    |> cast(attrs, [:conversation_id, :type, :actor_id, :payload])
    |> validate_required([:conversation_id, :type])
  end
end
