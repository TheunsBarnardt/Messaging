defmodule Messaging.Conversations.Conversation do
  use Ecto.Schema
  import Ecto.Changeset

  alias Messaging.Conversations.{ConversationMember, Message}

  @primary_key {:id, :binary_id, autogenerate: false}
  @foreign_key_type :binary_id
  @timestamps_opts [type: :utc_datetime_usec]

  schema "conversations" do
    field :type, Ecto.Enum, values: [:direct, :group]
    field :last_message_seq, :integer, default: 0
    field :last_message_at, :utc_datetime_usec

    has_many :members, ConversationMember
    has_many :messages, Message

    timestamps()
  end

  def create_changeset(conv, attrs) do
    conv
    |> cast(attrs, [:id, :type])
    |> validate_required([:id, :type])
  end
end
