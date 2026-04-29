defmodule Messaging.Moderation.Block do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "user_blocks" do
    field :reason, :string
    belongs_to :blocker, Messaging.Accounts.User
    belongs_to :blocked, Messaging.Accounts.User
    timestamps(type: :utc_datetime_usec)
  end

  def changeset(block, attrs) do
    block
    |> cast(attrs, [:blocker_id, :blocked_id, :reason])
    |> validate_required([:blocker_id, :blocked_id])
    |> validate_length(:reason, max: 200)
    |> unique_constraint([:blocker_id, :blocked_id])
  end
end
