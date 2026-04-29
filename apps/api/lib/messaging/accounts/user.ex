defmodule Messaging.Accounts.User do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @timestamps_opts [type: :utc_datetime_usec]

  schema "users" do
    field :phone_e164, :string
    field :display_name, :string
    field :avatar_url, :string

    # Trust & Safety (Phase 14)
    field :is_admin, :boolean, default: false
    field :suspended_at, :utc_datetime_usec
    field :suspension_reason, :string

    timestamps()
  end

  @doc "Changeset used by admin moderation endpoints to suspend / unsuspend."
  def moderation_changeset(user, attrs) do
    user
    |> cast(attrs, [:suspended_at, :suspension_reason])
  end

  @doc "Changeset used when a user is first created from a verified OTP."
  def registration_changeset(user, attrs) do
    user
    |> cast(attrs, [:phone_e164, :display_name, :avatar_url])
    |> validate_required([:phone_e164])
    |> validate_length(:phone_e164, min: 8, max: 20)
    |> unique_constraint(:phone_e164)
  end

  @doc "Changeset for profile updates (PATCH /api/v1/me)."
  def profile_changeset(user, attrs) do
    user
    |> cast(attrs, [:display_name, :avatar_url])
    |> validate_length(:display_name, max: 100)
    |> validate_length(:avatar_url, max: 2048)
  end
end
