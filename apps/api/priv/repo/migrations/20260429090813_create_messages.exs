defmodule Messaging.Repo.Migrations.CreateMessages do
  use Ecto.Migration

  def change do
    execute(
      "CREATE TYPE message_content_type AS ENUM ('text', 'image', 'video', 'audio', 'file', 'system')",
      "DROP TYPE message_content_type"
    )

    create table(:messages, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :conversation_id,
          references(:conversations, type: :binary_id, on_delete: :delete_all),
          null: false

      add :sender_id,
          references(:users, type: :binary_id, on_delete: :nilify_all),
          null: true

      add :seq, :bigint, null: false
      add :content_type, :message_content_type, null: false, default: "text"
      add :body_ciphertext, :bytea
      # body_plaintext is for development before E2E lands in Phase 8.
      # DEV ONLY, removed in Phase 8.
      add :body_plaintext, :text
      add :client_msg_id, :string
      add :edited_at, :utc_datetime_usec
      add :deleted_at, :utc_datetime_usec

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    # Single-writer-per-conversation invariant — strict monotonic seq.
    create unique_index(:messages, [:conversation_id, :seq])

    # Idempotency: a sender cannot accidentally double-insert the same client_msg_id
    # within a conversation. NULLs are allowed (legacy / synthetic messages).
    create unique_index(:messages, [:conversation_id, :sender_id, :client_msg_id],
             where: "client_msg_id IS NOT NULL",
             name: :messages_client_msg_id_unique
           )

    create index(:messages, [:conversation_id, :inserted_at])
  end
end
