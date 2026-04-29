defmodule Messaging.Crypto.UserKey do
  @moduledoc """
  Long-term identity public key for a user. The server treats the key as
  opaque (just bytes) — clients are responsible for the actual cryptography.
  Phase 8 MVP uses X25519 (32 bytes); the schema accommodates other curves
  later by carrying `version`.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Messaging.Accounts.User

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @timestamps_opts [type: :utc_datetime_usec]

  @public_key_size 32

  schema "user_keys" do
    belongs_to :user, User
    field :identity_public_key, :binary
    field :version, :integer, default: 1

    timestamps()
  end

  def upsert_changeset(key, attrs) do
    key
    |> cast(attrs, [:user_id, :identity_public_key, :version])
    |> validate_required([:user_id, :identity_public_key])
    |> validate_pubkey_size()
    |> unique_constraint(:user_id)
  end

  defp validate_pubkey_size(cs) do
    case get_change(cs, :identity_public_key) do
      bytes when is_binary(bytes) and byte_size(bytes) == @public_key_size ->
        cs

      bytes when is_binary(bytes) ->
        add_error(
          cs,
          :identity_public_key,
          "must be #{@public_key_size} bytes, got #{byte_size(bytes)}"
        )

      _ ->
        cs
    end
  end
end
