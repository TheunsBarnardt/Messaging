defmodule Messaging.Repo.Migrations.AddGroupFieldsToConversations do
  use Ecto.Migration

  def change do
    alter table(:conversations) do
      add :name, :string
      add :avatar_url, :string
      add :settings, :map, null: false, default: %{}
      add :created_by, references(:users, type: :binary_id, on_delete: :nilify_all)
    end
  end
end
