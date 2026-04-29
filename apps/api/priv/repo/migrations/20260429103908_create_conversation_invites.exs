defmodule Messaging.Repo.Migrations.CreateConversationInvites do
  use Ecto.Migration

  def change do
    create table(:conversation_invites, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :conversation_id,
          references(:conversations, type: :binary_id, on_delete: :delete_all),
          null: false

      add :token, :string, null: false
      add :created_by, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :expires_at, :utc_datetime_usec
      add :max_uses, :integer
      add :use_count, :integer, null: false, default: 0
      add :revoked_at, :utc_datetime_usec

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:conversation_invites, [:token])
    create index(:conversation_invites, [:conversation_id])
  end
end
