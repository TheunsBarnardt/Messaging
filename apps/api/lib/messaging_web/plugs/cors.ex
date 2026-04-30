defmodule MessagingWeb.Plugs.CORS do
  @moduledoc """
  Minimal CORS plug — no extra hex dep.

  - Reads allowed origins from `:messaging, :cors_origins` (list of strings).
    `"*"` is a valid wildcard for dev.
  - Handles OPTIONS preflight directly (returns 204 with the right headers).
  - Adds `Access-Control-Allow-*` headers to non-OPTIONS responses too.

  Production should set the list explicitly via runtime.exs:

      config :messaging, :cors_origins, ["https://app.example.com"]
  """
  import Plug.Conn

  @allow_methods "GET, POST, PUT, PATCH, DELETE, OPTIONS"
  @allow_headers "authorization, content-type, accept, x-requested-with"
  @max_age "600"

  def init(opts), do: opts

  def call(conn, _opts) do
    case origin(conn) do
      nil ->
        conn

      origin ->
        if allowed?(origin) do
          conn = put_cors_headers(conn, origin)

          if conn.method == "OPTIONS" do
            conn |> send_resp(204, "") |> halt()
          else
            conn
          end
        else
          conn
        end
    end
  end

  defp origin(conn) do
    case get_req_header(conn, "origin") do
      [o | _] -> o
      _ -> nil
    end
  end

  defp allowed?(origin) do
    case Application.get_env(:messaging, :cors_origins, ["*"]) do
      ["*"] -> true
      list when is_list(list) -> origin in list
      _ -> false
    end
  end

  defp put_cors_headers(conn, origin) do
    conn
    |> put_resp_header("access-control-allow-origin", origin)
    |> put_resp_header("access-control-allow-methods", @allow_methods)
    |> put_resp_header("access-control-allow-headers", @allow_headers)
    |> put_resp_header("access-control-max-age", @max_age)
    |> put_resp_header("vary", "Origin")
  end
end
