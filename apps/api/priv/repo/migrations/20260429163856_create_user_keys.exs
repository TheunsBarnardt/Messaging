defmodule Messaging.Repo.Migrations.CreateUserKeys do
  use Ecto.Migration

  def change do
    create table(:user_keys, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :user_id,
          references(:users, type: :binary_id, on_delete: :delete_all),
          null: false

      # X25519 public key, 32 raw bytes. Server treats it as opaque.
      add :identity_public_key, :binary, null: false

      # Bumped if/when the user rotates keys. Phase 8 MVP doesn't rotate.
      add :version, :integer, null: false, default: 1

      timestamps(type: :utc_datetime_usec)
    end

    # One active identity key per user for now. Multi-device + rotation in
    # later phases will relax this.
    create unique_index(:user_keys, [:user_id])
  end
end
