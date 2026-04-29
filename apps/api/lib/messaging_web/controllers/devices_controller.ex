defmodule MessagingWeb.DevicesController do
  use MessagingWeb, :controller

  alias Messaging.Devices

  action_fallback MessagingWeb.FallbackController

  # GET /api/v1/me/devices
  def index(conn, _params) do
    devices = Devices.list_for_user(conn.assigns.current_user)
    json(conn, %{devices: Enum.map(devices, &render_device/1)})
  end

  # DELETE /api/v1/me/devices/:id
  def delete(conn, %{"id" => id}) do
    case Devices.revoke(conn.assigns.current_user, id) do
      :ok -> send_resp(conn, 204, "")
      {:error, :not_found} -> {:error, :not_found, "device_not_found"}
      {:error, :forbidden} -> {:error, :forbidden, "not_owner"}
    end
  end

  # POST /api/v1/me/device_links
  def create_link(conn, _params) do
    {:ok, code, expires_at} = Devices.create_link_code(conn.assigns.current_user)
    json(conn, %{code: code, expires_at: expires_at})
  end

  defp render_device(d) do
    %{
      id: d.id,
      name: d.name,
      platform: d.platform,
      user_agent: d.user_agent,
      ip_address: d.ip_address,
      last_seen_at: d.last_seen_at,
      created_at: d.inserted_at
    }
  end
end
