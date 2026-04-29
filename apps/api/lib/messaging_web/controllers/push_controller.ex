defmodule MessagingWeb.PushController do
  use MessagingWeb, :controller

  alias Messaging.Push

  action_fallback MessagingWeb.FallbackController

  # POST /api/v1/me/push_devices
  # body: %{platform, push_token, app_version?, device_model?}
  def register(conn, params) do
    user = conn.assigns.current_user
    platform = parse_platform(params["platform"])

    cond do
      platform == :invalid ->
        {:error, :unprocessable_entity, "platform must be ios|android|web"}

      not is_binary(params["push_token"]) or params["push_token"] == "" ->
        {:error, :unprocessable_entity, "push_token required"}

      true ->
        attrs = %{
          platform: platform,
          push_token: params["push_token"],
          app_version: params["app_version"],
          device_model: params["device_model"]
        }

        case Push.register(user, attrs) do
          {:ok, device} ->
            json(conn, %{
              device: %{
                id: device.id,
                platform: device.platform,
                last_seen_at: device.last_seen_at
              }
            })

          {:error, %Ecto.Changeset{} = cs} ->
            {:error, :unprocessable_entity, format_changeset(cs)}
        end
    end
  end

  # DELETE /api/v1/me/push_devices/:token
  def unregister(conn, %{"token" => token}) do
    case Push.unregister(conn.assigns.current_user, token) do
      :ok -> send_resp(conn, 204, "")
      {:error, :not_found} -> {:error, :not_found, "device_not_found"}
      {:error, :forbidden} -> {:error, :forbidden, "not_owner"}
    end
  end

  defp parse_platform("ios"), do: :ios
  defp parse_platform("android"), do: :android
  defp parse_platform("web"), do: :web
  defp parse_platform(_), do: :invalid

  defp format_changeset(cs) do
    Ecto.Changeset.traverse_errors(cs, fn {msg, opts} ->
      Regex.replace(~r"%{(\w+)}", msg, fn _, k ->
        opts |> Keyword.get(String.to_existing_atom(k), k) |> to_string()
      end)
    end)
  end
end
