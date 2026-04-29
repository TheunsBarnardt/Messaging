defmodule Messaging.Conversations.Message do
  use Ecto.Schema
  import Ecto.Changeset

  alias Messaging.Accounts.User
  alias Messaging.Conversations.Conversation

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @timestamps_opts [type: :utc_datetime_usec, updated_at: false]

  schema "messages" do
    belongs_to :conversation, Conversation
    belongs_to :sender, User
    belongs_to :media, Messaging.Media.Asset
    field :seq, :integer
    field :content_type, Ecto.Enum, values: [:text, :image, :video, :audio, :file, :system]
    field :body_ciphertext, :binary
    field :body_plaintext, :string
    field :client_msg_id, :string
    field :edited_at, :utc_datetime_usec
    field :deleted_at, :utc_datetime_usec

    timestamps()
  end

  def create_changeset(message, attrs) do
    message
    |> cast(attrs, [
      :conversation_id,
      :sender_id,
      :seq,
      :content_type,
      :body_ciphertext,
      :body_plaintext,
      :client_msg_id,
      :media_id
    ])
    |> validate_required([:conversation_id, :sender_id, :seq, :content_type])
    |> unique_constraint([:conversation_id, :seq])
    |> unique_constraint([:conversation_id, :sender_id, :client_msg_id],
      name: :messages_client_msg_id_unique
    )
  end
end
