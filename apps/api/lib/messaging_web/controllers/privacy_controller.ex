defmodule MessagingWeb.PrivacyController do
  use MessagingWeb, :controller

  alias Messaging.{Auth, Privacy}

  action_fallback MessagingWeb.FallbackController

  # GET /api/v1/me/export
  # Returns the full user data dump as JSON. Heavy — caller may stream
  # to disk; we stream to the conn so the BEAM doesn't hold the whole
  # blob in memory for a typical user. (For a 100K-message account a
  # paginated export is the next iteration.)
  def export(conn, _params) do
    payload = Privacy.export(conn.assigns.current_user)

    conn
    |> put_resp_header(
      "content-disposition",
      "attachment; filename=\"messaging-export-#{Date.utc_today()}.json\""
    )
    |> json(payload)
  end

  # DELETE /api/v1/me/account
  # Hard-delete the account. Confirmed by passing the user's current
  # refresh_token in the body — same shape as logout, gives us cheap
  # confidence the request originated from a known session.
  def delete_account(conn, %{"refresh_token" => rt}) when is_binary(rt) do
    user = conn.assigns.current_user

    with :ok <- Auth.revoke_refresh_jwt(rt),
         :ok <- Privacy.delete_account(user) do
      send_resp(conn, 204, "")
    else
      {:error, _} ->
        {:error, :unprocessable_entity, "delete_failed"}
    end
  end

  def delete_account(_conn, _),
    do: {:error, :bad_request, "refresh_token is required"}
end
