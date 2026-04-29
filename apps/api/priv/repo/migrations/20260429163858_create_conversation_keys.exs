defmodule Messaging.Repo.Migrations.CreateConversationKeys do
  use Ecto.Migration

  def change do
    # `recipient_id` is the user the wrapped key is *for*: only that user's
    # private identity key can unwrap it. `wrapped_key` is opaque to the
    # server (typically a sealed-box / `crypto_box`).
    create table(:conversation_keys, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :conversation_id,
          references(:conversations, type: :binary_id, on_delete: :delete_all),
          null: false

      add :recipient_id,
          references(:users, type: :binary_id, on_delete: :delete_all),
          null: false

      add :sender_id,
          references(:users, type: :binary_id, on_delete: :nilify_all)

      add :key_version, :integer, null: false, default: 1
      add :wrapped_key, :binary, null: false

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:conversation_keys, [:conversation_id, :recipient_id, :key_version])
    create index(:conversation_keys, [:recipient_id])
  end
end
