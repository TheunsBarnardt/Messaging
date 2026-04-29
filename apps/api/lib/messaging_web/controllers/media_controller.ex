defmodule MessagingWeb.MediaController do
  use MessagingWeb, :controller

  alias Messaging.Media

  action_fallback MessagingWeb.FallbackController

  # POST /api/v1/media/uploads
  # body: %{kind, content_type, conversation_id?}
  def create_upload(conn, params) do
    user = conn.assigns.current_user

    attrs = %{
      kind: parse_kind(params["kind"]),
      content_type: params["content_type"]
    }

    attrs =
      case params["conversation_id"] do
        id when is_binary(id) -> Map.put(attrs, :conversation_id, id)
        _ -> attrs
      end

    cond do
      attrs.kind == :invalid ->
        {:error, :unprocessable_entity, "kind must be image|video|audio|file"}

      not is_binary(attrs.content_type) ->
        {:error, :unprocessable_entity, "content_type required"}

      true ->
        case Media.request_upload(user, attrs) do
          {:ok, %{asset: asset, upload_url: url, expires_at: exp}} ->
            json(conn, %{
              upload: %{
                id: asset.id,
                kind: asset.kind,
                content_type: asset.content_type,
                upload_url: url,
                expires_at: exp
              }
            })

          {:error, :forbidden} ->
            {:error, :forbidden, "not_a_member"}

          {:error, :invalid_kind} ->
            {:error, :unprocessable_entity, "invalid_kind"}

          {:error, %Ecto.Changeset{}} ->
            {:error, :unprocessable_entity, "validation_failed"}

          {:error, _} ->
            {:error, :internal_server_error, "upload_init_failed"}
        end
    end
  end

  # POST /api/v1/media/uploads/:id/complete
  # body: %{byte_size?, sha256?, width?, height?, duration_ms?}
  def complete_upload(conn, %{"id" => id} = params) do
    user = conn.assigns.current_user

    attrs =
      params
      |> Map.take(["byte_size", "sha256", "width", "height", "duration_ms"])
      |> Map.new(fn {k, v} -> {String.to_existing_atom(k), v} end)

    case Media.complete_upload(user, id, attrs) do
      {:ok, asset} -> json(conn, %{asset: render_asset(asset)})
      {:error, :not_found} -> {:error, :not_found, "asset_not_found"}
      {:error, :forbidden} -> {:error, :forbidden, "not_owner"}
      {:error, _} -> {:error, :unprocessable_entity, "completion_failed"}
    end
  end

  # GET /api/v1/media/:id/url
  def download_url(conn, %{"id" => id}) do
    user = conn.assigns.current_user

    case Media.download_url(user, id) do
      {:ok, payload} -> json(conn, payload)
      {:error, :not_found} -> {:error, :not_found, "asset_not_found"}
      {:error, :forbidden} -> {:error, :forbidden, "not_authorised"}
      {:error, :not_uploaded} -> {:error, :conflict, "not_yet_uploaded"}
    end
  end

  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------

  defp parse_kind("image"), do: :image
  defp parse_kind("video"), do: :video
  defp parse_kind("audio"), do: :audio
  defp parse_kind("file"), do: :file
  defp parse_kind(_), do: :invalid

  defp render_asset(asset) do
    %{
      id: asset.id,
      kind: asset.kind,
      status: asset.status,
      content_type: asset.content_type,
      byte_size: asset.byte_size,
      width: asset.width,
      height: asset.height,
      duration_ms: asset.duration_ms
    }
  end
end
