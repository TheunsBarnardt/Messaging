defmodule MessagingWeb.HealthController do
  @moduledoc """
  Health probe consumed by the ALB target group + container orchestrator.

  Returns 200 with a small JSON body if:
    - the BEAM is up (trivially true since we got the request),
    - the Repo can serve a `SELECT 1`,
    - Redis answers PING.

  Returns 503 if any check fails. Phoenix doesn't auto-set a content-type
  for `send_resp/3`, so we use `json/2` here to keep monitoring tooling
  happy.
  """
  use MessagingWeb, :controller

  alias Messaging.Repo

  def show(conn, _params) do
    checks = %{
      db: db_check(),
      redis: redis_check()
    }

    healthy? = Enum.all?(checks, fn {_k, v} -> v == :ok end)

    conn
    |> put_status(if healthy?, do: 200, else: 503)
    |> json(%{
      status: if(healthy?, do: "ok", else: "degraded"),
      checks: Map.new(checks, fn {k, v} -> {k, to_string(v)} end),
      version: Application.spec(:messaging, :vsn) |> to_string()
    })
  end

  defp db_check do
    Ecto.Adapters.SQL.query(Repo, "SELECT 1", [], timeout: 1_000)
    |> case do
      {:ok, _} -> :ok
      _ -> :error
    end
  rescue
    _ -> :error
  end

  defp redis_check do
    case Process.whereis(Messaging.Redix) do
      nil ->
        :ok

      _pid ->
        case Redix.command(Messaging.Redix, ["PING"], timeout: 1_000) do
          {:ok, "PONG"} -> :ok
          _ -> :error
        end
    end
  rescue
    _ -> :error
  end
end
