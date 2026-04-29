defmodule Messaging.Devices.Device do
  @moduledoc """
  Schema for one logged-in device per user (Phase 12).

  A device is created on every successful login (`verify_otp`) or
  `redeem_device_link`. Listing and revoking devices is the user-facing
  "linked devices" feature.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "devices" do
    field :name, :string
    field :platform, :string
    field :user_agent, :string
    field :ip_address, :string
    field :refresh_jti, :string
    field :last_seen_at, :utc_datetime_usec

    belongs_to :user, Messaging.Accounts.User

    timestamps(type: :utc_datetime_usec)
  end

  @cast_fields ~w(user_id name platform user_agent ip_address refresh_jti last_seen_at)a

  def create_changeset(device, attrs) do
    device
    |> cast(attrs, @cast_fields)
    |> validate_required([:user_id, :last_seen_at])
    |> validate_length(:name, max: 100)
    |> validate_length(:platform, max: 32)
    |> validate_length(:user_agent, max: 500)
  end

  def touch_changeset(device, attrs) do
    device
    |> cast(attrs, [:refresh_jti, :last_seen_at])
    |> validate_required([:last_seen_at])
  end
end
