defmodule Messaging.Conversations.ConversationMember do
  use Ecto.Schema
  import Ecto.Changeset

  alias Messaging.Accounts.User
  alias Messaging.Conversations.Conversation

  @primary_key false
  @foreign_key_type :binary_id

  schema "conversation_members" do
    belongs_to :conversation, Conversation, primary_key: true
    belongs_to :user, User, primary_key: true
    field :role, Ecto.Enum, values: [:owner, :admin, :member], default: :member
    field :joined_at, :utc_datetime_usec
    field :last_read_seq, :integer, default: 0
    field :muted_until, :utc_datetime_usec
  end

  def create_changeset(member, attrs) do
    member
    |> cast(attrs, [:conversation_id, :user_id, :role, :joined_at])
    |> validate_required([:conversation_id, :user_id, :joined_at])
  end
end
