defmodule Messaging.Repo.Migrations.CreateConversations do
  use Ecto.Migration

  def change do
    # Conversation type — execute_with as raw SQL so we can name the type
    # consistently across environments.
    execute(
      "CREATE TYPE conversation_type AS ENUM ('direct', 'group')",
      "DROP TYPE conversation_type"
    )

    create table(:conversations, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :type, :conversation_type, null: false
      add :last_message_seq, :bigint, null: false, default: 0
      add :last_message_at, :utc_datetime_usec

      timestamps(type: :utc_datetime_usec)
    end

    create index(:conversations, [:last_message_at])
  end
end
