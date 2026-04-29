defmodule Messaging.Repo.Migrations.CreateMessageInbox do
  use Ecto.Migration

  def change do
    create table(:message_inbox, primary_key: false) do
      add :user_id,
          references(:users, type: :binary_id, on_delete: :delete_all),
          primary_key: true,
          null: false

      add :conversation_id,
          references(:conversations, type: :binary_id, on_delete: :delete_all),
          primary_key: true,
          null: false

      add :seq, :bigint, primary_key: true, null: false

      add :message_id,
          references(:messages, type: :binary_id, on_delete: :delete_all),
          null: false

      add :delivered_at, :utc_datetime_usec
      add :read_at, :utc_datetime_usec
    end

    create index(:message_inbox, [:user_id, :conversation_id, :seq])
    create index(:message_inbox, [:message_id])
  end
end
