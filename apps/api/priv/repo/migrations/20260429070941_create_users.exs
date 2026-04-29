defmodule Messaging.Repo.Migrations.CreateUsers do
  use Ecto.Migration

  def change do
    create table(:users, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :phone_e164, :string, null: false
      add :display_name, :string
      add :avatar_url, :string

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:users, [:phone_e164])
  end
end
