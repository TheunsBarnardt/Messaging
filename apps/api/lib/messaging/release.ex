defmodule Messaging.Release do
  @moduledoc """
  Release helpers — invoked from the production container.

  In a release artifact the `mix` command isn't available. ECS runs:

      bin/messaging eval 'Messaging.Release.migrate()'

  Idempotent — `Ecto.Migrator.run/4` skips already-applied migrations.
  """

  @app :messaging

  def migrate do
    load_app()

    for repo <- repos() do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end
  end

  def rollback(repo, version) do
    load_app()
    {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :down, to: version))
  end

  defp repos do
    Application.fetch_env!(@app, :ecto_repos)
  end

  defp load_app do
    Application.load(@app)
  end
end
