defmodule Messaging.Repo.Migrations.CreateOtpChallenges do
  use Ecto.Migration

  def change do
    create table(:otp_challenges, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :phone_e164, :string, null: false
      add :code_hash, :string, null: false
      add :expires_at, :utc_datetime_usec, null: false
      add :attempts, :integer, null: false, default: 0
      add :consumed_at, :utc_datetime_usec

      timestamps(type: :utc_datetime_usec)
    end

    create index(:otp_challenges, [:phone_e164])
    create index(:otp_challenges, [:expires_at])
  end
end
