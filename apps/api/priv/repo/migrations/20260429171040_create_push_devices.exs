defmodule Messaging.Repo.Migrations.CreatePushDevices do
  use Ecto.Migration

  def change do
    execute(
      "CREATE TYPE push_platform AS ENUM ('ios', 'android', 'web')",
      "DROP TYPE push_platform"
    )

    create table(:push_devices, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :user_id,
          references(:users, type: :binary_id, on_delete: :delete_all),
          null: false

      add :platform, :push_platform, null: false

      # APNs / FCM device token. Treated as opaque, stored as text.
      add :push_token, :text, null: false

      add :app_version, :string
      add :device_model, :string

      # When the client last touched this row (registration / re-registration).
      # Used to expire stale tokens.
      add :last_seen_at, :utc_datetime_usec, null: false

      # Bumped each time we get a `BadDeviceToken`/`Unregistered` callback;
      # rows past a threshold are pruned by a separate job.
      add :failure_count, :integer, null: false, default: 0
      add :last_failure_at, :utc_datetime_usec
      add :last_failure_reason, :string

      timestamps(type: :utc_datetime_usec)
    end

    # Per-user lookup is the hot path.
    create index(:push_devices, [:user_id])

    # A given push token only ever maps to one user — APNs/FCM mint per-app
    # tokens. Re-registering the same token bumps `last_seen_at`.
    create unique_index(:push_devices, [:push_token])
  end
end
