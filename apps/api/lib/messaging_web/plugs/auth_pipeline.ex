defmodule MessagingWeb.Plugs.AuthPipeline do
  @moduledoc """
  Guardian pipeline that requires a valid `access` token in the
  `Authorization: Bearer <token>` header. Sets `current_user` on the conn.
  """
  use Guardian.Plug.Pipeline,
    otp_app: :messaging,
    module: Messaging.Auth.Guardian,
    error_handler: MessagingWeb.Plugs.AuthErrorHandler

  plug Guardian.Plug.VerifyHeader, scheme: "Bearer", claims: %{"typ" => "access"}
  plug Guardian.Plug.EnsureAuthenticated
  plug Guardian.Plug.LoadResource
  plug :assign_current_user

  defp assign_current_user(conn, _opts) do
    Plug.Conn.assign(conn, :current_user, Guardian.Plug.current_resource(conn))
  end
end
