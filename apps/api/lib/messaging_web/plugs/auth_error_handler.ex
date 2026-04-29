defmodule MessagingWeb.Plugs.AuthErrorHandler do
  @moduledoc false
  import Plug.Conn

  @behaviour Guardian.Plug.ErrorHandler

  @impl true
  def auth_error(conn, {type, _reason}, _opts) do
    body = Jason.encode!(%{error: %{code: to_string(type), message: "unauthorized"}})

    conn
    |> put_resp_content_type("application/json")
    |> send_resp(401, body)
  end
end
