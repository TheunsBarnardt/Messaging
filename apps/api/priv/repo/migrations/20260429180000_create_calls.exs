defmodule Messaging.Repo.Migrations.CreateCalls do
  use Ecto.Migration

  def change do
    execute(
      "CREATE TYPE call_status AS ENUM ('ringing', 'active', 'ended', 'missed', 'declined')",
      "DROP TYPE call_status"
    )

    execute(
      "CREATE TYPE call_kind AS ENUM ('audio', 'video')",
      "DROP TYPE call_kind"
    )

    create table(:calls, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :conversation_id,
          references(:conversations, type: :binary_id, on_delete: :delete_all),
          null: false

      add :initiator_id,
          references(:users, type: :binary_id, on_delete: :nilify_all),
          null: false

      # The LiveKit room name we generated for this call. Doubles as the JWT
      # `room` claim — clients only ever see this, never our internal IDs.
      add :room_name, :string, null: false

      add :kind, :call_kind, null: false
      add :status, :call_status, null: false, default: "ringing"

      add :started_at, :utc_datetime_usec
      add :ended_at, :utc_datetime_usec

      timestamps(type: :utc_datetime_usec)
    end

    create index(:calls, [:conversation_id, :inserted_at])
    create unique_index(:calls, [:room_name])
  end
end
