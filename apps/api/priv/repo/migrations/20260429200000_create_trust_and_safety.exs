defmodule Messaging.Repo.Migrations.CreateTrustAndSafety do
  use Ecto.Migration

  def change do
    # Per-user `is_admin` flag — set out-of-band (release shell or seed).
    # Used to gate the admin moderation endpoints.
    alter table(:users) do
      add :is_admin, :boolean, null: false, default: false
      add :suspended_at, :utc_datetime_usec
      add :suspension_reason, :string
    end

    # User-blocks-user. Symmetric in effect: B never sees A's messages
    # in inboxes after A blocks B (and vice versa — checked at fan-out).
    create table(:user_blocks, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :blocker_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :blocked_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :reason, :string

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:user_blocks, [:blocker_id, :blocked_id])
    create index(:user_blocks, [:blocked_id])

    execute(
      "CREATE TYPE report_status AS ENUM ('open', 'reviewing', 'actioned', 'dismissed')",
      "DROP TYPE report_status"
    )

    execute(
      "CREATE TYPE report_target AS ENUM ('message', 'user', 'conversation')",
      "DROP TYPE report_target"
    )

    create table(:reports, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :reporter_id, references(:users, type: :binary_id, on_delete: :nilify_all), null: false

      add :target, :report_target, null: false
      # The `target_*_id` columns are nullable mutually — only one is set
      # per row, matching `target`. Server enforces this in the changeset.
      add :target_user_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :target_message_id, references(:messages, type: :binary_id, on_delete: :nilify_all)

      add :target_conversation_id,
          references(:conversations, type: :binary_id, on_delete: :nilify_all)

      add :reason, :string, null: false
      add :description, :text

      add :status, :report_status, null: false, default: "open"
      add :reviewer_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :reviewed_at, :utc_datetime_usec
      add :resolution_note, :text

      timestamps(type: :utc_datetime_usec)
    end

    create index(:reports, [:status, :inserted_at])
    create index(:reports, [:reporter_id])
  end
end
