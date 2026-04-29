defmodule Messaging.Repo.Migrations.CreateMedia do
  use Ecto.Migration

  def change do
    execute(
      "CREATE TYPE media_status AS ENUM ('pending', 'uploaded', 'failed')",
      "DROP TYPE media_status"
    )

    execute(
      "CREATE TYPE media_kind AS ENUM ('image', 'video', 'audio', 'file')",
      "DROP TYPE media_kind"
    )

    create table(:media, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :owner_id, references(:users, type: :binary_id, on_delete: :nilify_all), null: false

      add :conversation_id,
          references(:conversations, type: :binary_id, on_delete: :delete_all)

      add :kind, :media_kind, null: false
      add :status, :media_status, null: false, default: "pending"
      add :content_type, :string, null: false
      add :s3_key, :string, null: false
      add :byte_size, :bigint
      add :sha256, :string
      add :width, :integer
      add :height, :integer
      add :duration_ms, :integer

      timestamps(type: :utc_datetime_usec)
    end

    create index(:media, [:owner_id])
    create index(:media, [:conversation_id])
    create unique_index(:media, [:s3_key])

    # Add media_id reference to messages
    alter table(:messages) do
      add :media_id, references(:media, type: :binary_id, on_delete: :nilify_all)
    end

    create index(:messages, [:media_id])
  end
end
