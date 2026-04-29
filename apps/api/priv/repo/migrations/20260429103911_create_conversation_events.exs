defmodule Messaging.Repo.Migrations.CreateConversationEvents do
  use Ecto.Migration

  def change do
    execute(
      """
      CREATE TYPE conversation_event_type AS ENUM (
        'created',
        'member_joined',
        'member_left',
        'member_added',
        'member_removed',
        'role_changed',
        'settings_changed',
        'name_changed',
        'avatar_changed',
        'invite_created',
        'invite_revoked',
        'invite_redeemed'
      )
      """,
      "DROP TYPE conversation_event_type"
    )

    create table(:conversation_events, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :conversation_id,
          references(:conversations, type: :binary_id, on_delete: :delete_all),
          null: false

      add :type, :conversation_event_type, null: false
      add :actor_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :payload, :map, null: false, default: %{}

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create index(:conversation_events, [:conversation_id, :inserted_at])
  end
end
