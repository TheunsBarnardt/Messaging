defmodule Messaging.Repo.Migrations.CreateDevices do
  use Ecto.Migration

  def change do
    create table(:devices, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :user_id,
          references(:users, type: :binary_id, on_delete: :delete_all),
          null: false

      # Free-form display name ("Theun's iPhone", "Chrome on Windows").
      # Client sets it; server doesn't enforce a format.
      add :name, :string

      # Best-effort metadata captured at issuance time.
      add :platform, :string
      add :user_agent, :string
      add :ip_address, :string

      # The `jti` of the currently-issued refresh token bound to this device.
      # Updated on refresh; cleared on revocation.
      add :refresh_jti, :string

      add :last_seen_at, :utc_datetime_usec, null: false

      timestamps(type: :utc_datetime_usec)
    end

    create index(:devices, [:user_id])
    create index(:devices, [:refresh_jti])
  end
end
