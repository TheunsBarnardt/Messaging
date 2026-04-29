defmodule Messaging.Conversations.MessageInbox do
  use Ecto.Schema

  alias Messaging.Accounts.User
  alias Messaging.Conversations.{Conversation, Message}

  @primary_key false
  @foreign_key_type :binary_id

  schema "message_inbox" do
    belongs_to :user, User, primary_key: true
    belongs_to :conversation, Conversation, primary_key: true
    field :seq, :integer, primary_key: true
    belongs_to :message, Message
    field :delivered_at, :utc_datetime_usec
    field :read_at, :utc_datetime_usec
  end
end
