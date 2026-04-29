defmodule MessagingWeb.Plugs.RequireAdmin do
  @moduledoc """
  Stacks after `AuthPipeline`. Halts with 403 unless the authenticated
  user has `is_admin = true`.
  """
  import Plug.Conn

  def init(opts), do: opts

  def call(conn, _opts) do
    case conn.assigns[:current_user] do
      %{is_admin: true} ->
        conn

      _ ->
        conn
        |> put_resp_content_type("application/json")
        |> send_resp(403, ~s({"error":{"code":"forbidden","message":"admin_required"}}))
        |> halt()
    end
  end
end
