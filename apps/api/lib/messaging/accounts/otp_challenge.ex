defmodule Messaging.Accounts.OtpChallenge do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @timestamps_opts [type: :utc_datetime_usec]

  schema "otp_challenges" do
    field :phone_e164, :string
    field :code_hash, :string
    field :expires_at, :utc_datetime_usec
    field :attempts, :integer, default: 0
    field :consumed_at, :utc_datetime_usec

    timestamps()
  end

  def create_changeset(challenge, attrs) do
    challenge
    |> cast(attrs, [:phone_e164, :code_hash, :expires_at])
    |> validate_required([:phone_e164, :code_hash, :expires_at])
  end
end
