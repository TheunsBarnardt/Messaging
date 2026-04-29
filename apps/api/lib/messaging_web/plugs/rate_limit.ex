defmodule MessagingWeb.Plugs.RateLimit do
  @moduledoc """
  Generic rate-limit plug backed by Hammer.

  Usage:

      plug MessagingWeb.Plugs.RateLimit,
        bucket: "otp:request",
        scale_ms: 15 * 60 * 1000,
        limit: 5,
        key: {:json, "phone"}

  `:key` may be:
    - `:remote_ip`  — uses `conn.remote_ip`
    - `{:json, field}` — pulls a field out of the parsed JSON body
    - `{:fun, fun}` — `fun.(conn) :: String.t()`
  """
  import Plug.Conn

  def init(opts), do: opts

  def call(conn, opts) do
    bucket = Keyword.fetch!(opts, :bucket)
    scale_ms = Keyword.fetch!(opts, :scale_ms)
    limit = Keyword.fetch!(opts, :limit)
    key = build_key(conn, Keyword.fetch!(opts, :key))

    full = "#{bucket}:#{key}"

    case Hammer.check_rate(full, scale_ms, limit) do
      {:allow, _count} ->
        conn

      {:deny, _limit} ->
        body = Jason.encode!(%{error: %{code: "rate_limited", message: "Too many requests"}})

        conn
        |> put_resp_content_type("application/json")
        |> send_resp(429, body)
        |> halt()
    end
  end

  defp build_key(conn, :remote_ip) do
    conn.remote_ip |> :inet.ntoa() |> to_string()
  end

  defp build_key(conn, {:json, field}) do
    case conn.body_params do
      %{} = params -> to_string(Map.get(params, field) || "anonymous")
      _ -> "anonymous"
    end
  end

  defp build_key(conn, {:fun, fun}) when is_function(fun, 1), do: fun.(conn)
end
