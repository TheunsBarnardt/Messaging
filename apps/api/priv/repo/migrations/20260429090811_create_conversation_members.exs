defmodule Messaging.Repo.Migrations.CreateConversationMembers do
  use Ecto.Migration

  def change do
    execute(
      "CREATE TYPE conversation_role AS ENUM ('owner', 'admin', 'member')",
      "DROP TYPE conversation_role"
    )

    create table(:conversation_members, primary_key: false) do
      add :conversation_id,
          references(:conversations, type: :binary_id, on_delete: :delete_all),
          primary_key: true,
          null: false

      add :user_id,
          references(:users, type: :binary_id, on_delete: :delete_all),
          primary_key: true,
          null: false

      add :role, :conversation_role, null: false, default: "member"
      add :joined_at, :utc_datetime_usec, null: false
      add :last_read_seq, :bigint, null: false, default: 0
      add :muted_until, :utc_datetime_usec
    end

    create index(:conversation_members, [:user_id])
  end
end
