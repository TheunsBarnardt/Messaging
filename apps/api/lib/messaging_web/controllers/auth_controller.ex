defmodule MessagingWeb.AuthController do
  use MessagingWeb, :controller

  alias Messaging.{Accounts, Auth, Devices}
  alias Messaging.Auth.Guardian

  action_fallback MessagingWeb.FallbackController

  plug MessagingWeb.Plugs.RateLimit,
       [bucket: "otp:request", scale_ms: 15 * 60 * 1000, limit: 5, key: {:json, "phone"}]
       when action == :request_otp

  plug MessagingWeb.Plugs.RateLimit,
       [bucket: "otp:verify", scale_ms: 15 * 60 * 1000, limit: 5, key: {:json, "phone"}]
       when action == :verify_otp

  def request_otp(conn, %{"phone" => phone}) when is_binary(phone) do
    case Accounts.request_otp(phone) do
      {:ok, challenge_id} -> json(conn, %{challenge_id: challenge_id})
      {:error, :invalid_phone} -> {:error, :unprocessable_entity, "invalid_phone"}
      {:error, _other} -> {:error, :bad_gateway, "sms_send_failed"}
    end
  end

  def request_otp(_conn, _params), do: {:error, :bad_request, "phone is required"}

  def verify_otp(conn, %{"phone" => phone, "code" => code} = params)
      when is_binary(phone) and is_binary(code) do
    case Accounts.verify_otp(phone, code) do
      {:ok, user} ->
        {:ok, tokens} = Auth.issue_tokens(user, device_opts(conn, params))
        json(conn, render_session(user, tokens))

      {:error, :invalid_phone} ->
        {:error, :unprocessable_entity, "invalid_phone"}

      {:error, reason} when reason in [:invalid, :expired, :too_many_attempts] ->
        {:error, :unauthorized, to_string(reason)}
    end
  end

  def verify_otp(_conn, _params), do: {:error, :bad_request, "phone and code are required"}

  def refresh(conn, %{"refresh_token" => refresh_jwt}) when is_binary(refresh_jwt) do
    case Auth.refresh(refresh_jwt) do
      {:ok, %{access_token: access, access_expires_at: expires_at}} ->
        json(conn, %{access_token: access, access_expires_at: expires_at})

      {:error, _} ->
        {:error, :unauthorized, "invalid_refresh_token"}
    end
  end

  def refresh(_conn, _params), do: {:error, :bad_request, "refresh_token is required"}

  @doc """
  Redeem a device-link code minted by an already-signed-in primary device.
  Returns a fresh session bound to a brand-new Device row — no OTP needed.
  """
  def redeem_device_link(conn, %{"code" => code} = params) when is_binary(code) do
    case Devices.consume_link_code(code) do
      {:ok, user} ->
        {:ok, tokens} = Auth.issue_tokens(user, device_opts(conn, params))
        json(conn, render_session(user, tokens))

      {:error, :invalid_code} ->
        {:error, :unauthorized, "invalid_or_expired_code"}
    end
  end

  def redeem_device_link(_conn, _params),
    do: {:error, :bad_request, "code is required"}

  def logout(conn, _params) do
    case Guardian.Plug.current_token(conn) do
      nil ->
        send_resp(conn, 204, "")

      _access_jwt ->
        # `logout` is called from the authed pipeline (access token), but the plan
        # asks for it to revoke the *refresh* token. The client passes the refresh
        # token in the body for revocation.
        case conn.body_params["refresh_token"] do
          rt when is_binary(rt) -> Auth.revoke_refresh_jwt(rt)
          _ -> :ok
        end

        send_resp(conn, 204, "")
    end
  end

  defp render_session(user, tokens) do
    %{
      access_token: tokens.access_token,
      refresh_token: tokens.refresh_token,
      access_expires_at: tokens.access_expires_at,
      refresh_expires_at: tokens.refresh_expires_at,
      user: render_user(user)
    }
  end

  # Captured at login / link-redeem time and persisted on the Device row.
  defp device_opts(conn, params) do
    [
      name: trim(params["device_name"]),
      platform: trim(params["platform"]),
      user_agent: get_req_header(conn, "user-agent") |> List.first() |> trim(),
      ip_address: format_ip(conn.remote_ip)
    ]
    |> Enum.reject(fn {_, v} -> v in [nil, ""] end)
  end

  defp trim(nil), do: nil
  defp trim(s) when is_binary(s), do: s |> String.trim() |> nil_if_empty()
  defp nil_if_empty(""), do: nil
  defp nil_if_empty(s), do: s

  defp format_ip(nil), do: nil

  defp format_ip(ip) when is_tuple(ip) do
    ip |> :inet.ntoa() |> to_string()
  end

  defp render_user(user) do
    %{
      id: user.id,
      phone_e164: user.phone_e164,
      display_name: user.display_name,
      avatar_url: user.avatar_url
    }
  end
end
