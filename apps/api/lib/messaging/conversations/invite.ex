defmodule Messaging.Conversations.Invite do
  use Ecto.Schema
  import Ecto.Changeset

  alias Messaging.Conversations.Conversation
  alias Messaging.Accounts.User

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @timestamps_opts [type: :utc_datetime_usec]

  schema "conversation_invites" do
    belongs_to :conversation, Conversation
    field :token, :string
    belongs_to :creator, User, foreign_key: :created_by
    field :expires_at, :utc_datetime_usec
    field :max_uses, :integer
    field :use_count, :integer, default: 0
    field :revoked_at, :utc_datetime_usec

    timestamps()
  end

  def create_changeset(invite, attrs) do
    invite
    |> cast(attrs, [:conversation_id, :token, :created_by, :expires_at, :max_uses])
    |> validate_required([:conversation_id, :token])
    |> unique_constraint(:token)
  end

  @doc "Returns true if this invite is currently usable."
  def active?(%__MODULE__{} = invite, now \\ DateTime.utc_now()) do
    cond do
      invite.revoked_at != nil -> false
      invite.expires_at && DateTime.compare(invite.expires_at, now) != :gt -> false
      invite.max_uses && invite.use_count >= invite.max_uses -> false
      true -> true
    end
  end
end
