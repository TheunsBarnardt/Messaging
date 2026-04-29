defmodule Messaging.Media.Asset do
  @moduledoc """
  Server-side record of a media object stored in S3-compatible storage.

  Lifecycle:
    - `:pending` — row created, presigned PUT issued, bytes not yet uploaded
    - `:uploaded` — client called `complete`, server has verified `HEAD` returns 200
    - `:failed` — completion call rejected (size mismatch, missing object, etc.)

  Phase 8 will introduce client-side encryption — `body_ciphertext` columns on
  `messages` will reference an `Asset` whose bytes are already E2E-encrypted.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Messaging.Accounts.User
  alias Messaging.Conversations.Conversation

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @timestamps_opts [type: :utc_datetime_usec]

  @kinds ~w(image video audio file)a
  @statuses ~w(pending uploaded failed)a

  schema "media" do
    belongs_to :owner, User, foreign_key: :owner_id
    belongs_to :conversation, Conversation
    field :kind, Ecto.Enum, values: @kinds
    field :status, Ecto.Enum, values: @statuses, default: :pending
    field :content_type, :string
    field :s3_key, :string
    field :byte_size, :integer
    field :sha256, :string
    field :width, :integer
    field :height, :integer
    field :duration_ms, :integer

    timestamps()
  end

  def create_changeset(asset, attrs) do
    asset
    |> cast(attrs, [
      :owner_id,
      :conversation_id,
      :kind,
      :content_type,
      :s3_key,
      :byte_size,
      :sha256,
      :width,
      :height,
      :duration_ms
    ])
    |> validate_required([:owner_id, :kind, :content_type, :s3_key])
    |> validate_length(:content_type, max: 100)
    |> unique_constraint(:s3_key)
  end

  def complete_changeset(asset, attrs) do
    asset
    |> cast(attrs, [:byte_size, :sha256, :width, :height, :duration_ms])
    |> put_change(:status, :uploaded)
  end

  def fail_changeset(asset) do
    change(asset, %{status: :failed})
  end
end
