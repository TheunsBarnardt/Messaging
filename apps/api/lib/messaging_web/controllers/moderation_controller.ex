defmodule MessagingWeb.ModerationController do
  use MessagingWeb, :controller

  alias Messaging.Moderation

  action_fallback MessagingWeb.FallbackController

  # POST /api/v1/me/blocks   body: { user_id, reason? }
  def block(conn, %{"user_id" => target_id} = params) do
    case Moderation.block(conn.assigns.current_user, target_id, reason: params["reason"]) do
      {:ok, _block} -> send_resp(conn, 204, "")
      {:error, :self} -> {:error, :unprocessable_entity, "cannot_block_self"}
      {:error, %Ecto.Changeset{}} -> {:error, :unprocessable_entity, "invalid"}
    end
  end

  def block(_conn, _), do: {:error, :bad_request, "user_id is required"}

  # DELETE /api/v1/me/blocks/:user_id
  def unblock(conn, %{"user_id" => target_id}) do
    Moderation.unblock(conn.assigns.current_user, target_id)
    send_resp(conn, 204, "")
  end

  # GET /api/v1/me/blocks
  def list_blocks(conn, _params) do
    blocks =
      conn.assigns.current_user
      |> Moderation.list_blocks()
      |> Enum.map(&render_block/1)

    json(conn, %{blocks: blocks})
  end

  # POST /api/v1/reports  body: { target, target_user_id?/target_message_id?/target_conversation_id?, reason, description? }
  def create_report(conn, params) do
    attrs =
      %{
        target: parse_target(params["target"]),
        target_user_id: params["target_user_id"],
        target_message_id: params["target_message_id"],
        target_conversation_id: params["target_conversation_id"],
        reason: params["reason"],
        description: params["description"]
      }

    case Moderation.create_report(conn.assigns.current_user, attrs) do
      {:ok, report} -> json(conn, %{report: render_report(report)})
      {:error, %Ecto.Changeset{} = cs} -> {:error, :unprocessable_entity, format_changeset(cs)}
    end
  end

  defp parse_target("message"), do: :message
  defp parse_target("user"), do: :user
  defp parse_target("conversation"), do: :conversation
  defp parse_target(_), do: nil

  defp render_block(b) do
    %{id: b.id, blocked_id: b.blocked_id, reason: b.reason, created_at: b.inserted_at}
  end

  defp render_report(r) do
    %{
      id: r.id,
      target: r.target,
      reason: r.reason,
      status: r.status,
      created_at: r.inserted_at
    }
  end

  defp format_changeset(cs) do
    Ecto.Changeset.traverse_errors(cs, fn {msg, opts} ->
      Regex.replace(~r"%{(\w+)}", msg, fn _, k ->
        opts |> Keyword.get(String.to_existing_atom(k), k) |> to_string()
      end)
    end)
  end
end
