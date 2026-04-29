defmodule MessagingWeb.AdminController do
  @moduledoc """
  Admin-gated moderation endpoints. Plug `RequireAdmin` rejects
  non-admins before the action ever runs.
  """
  use MessagingWeb, :controller

  alias Messaging.Moderation

  plug MessagingWeb.Plugs.RequireAdmin

  action_fallback MessagingWeb.FallbackController

  # GET /api/v1/admin/reports?status=open
  def list_reports(conn, params) do
    status = parse_status(params["status"])
    reports = Moderation.list_reports_for_admin(status: status, limit: 200)
    json(conn, %{reports: Enum.map(reports, &render_report/1)})
  end

  # PATCH /api/v1/admin/reports/:id  body: { status, resolution_note? }
  def review_report(conn, %{"id" => id} = params) do
    attrs = %{
      status: parse_status(params["status"]),
      resolution_note: params["resolution_note"]
    }

    case Moderation.review_report(conn.assigns.current_user, id, attrs) do
      {:ok, r} -> json(conn, %{report: render_report(r)})
      {:error, :not_found} -> {:error, :not_found, "report_not_found"}
      {:error, :forbidden} -> {:error, :forbidden, "forbidden"}
      {:error, %Ecto.Changeset{}} -> {:error, :unprocessable_entity, "invalid"}
    end
  end

  # POST /api/v1/admin/users/:id/suspend  body: { reason? }
  def suspend(conn, %{"id" => id} = params) do
    case Moderation.suspend(conn.assigns.current_user, id, params["reason"]) do
      {:ok, u} -> json(conn, %{user: %{id: u.id, suspended_at: u.suspended_at}})
      {:error, :not_found} -> {:error, :not_found, "user_not_found"}
      {:error, _} -> {:error, :forbidden, "forbidden"}
    end
  end

  # POST /api/v1/admin/users/:id/unsuspend
  def unsuspend(conn, %{"id" => id}) do
    case Moderation.unsuspend(conn.assigns.current_user, id) do
      {:ok, u} -> json(conn, %{user: %{id: u.id, suspended_at: u.suspended_at}})
      {:error, :not_found} -> {:error, :not_found, "user_not_found"}
      {:error, _} -> {:error, :forbidden, "forbidden"}
    end
  end

  defp parse_status(nil), do: nil
  defp parse_status("open"), do: :open
  defp parse_status("reviewing"), do: :reviewing
  defp parse_status("actioned"), do: :actioned
  defp parse_status("dismissed"), do: :dismissed
  defp parse_status(_), do: nil

  defp render_report(r) do
    %{
      id: r.id,
      reporter_id: r.reporter_id,
      target: r.target,
      target_user_id: r.target_user_id,
      target_message_id: r.target_message_id,
      target_conversation_id: r.target_conversation_id,
      reason: r.reason,
      description: r.description,
      status: r.status,
      reviewer_id: r.reviewer_id,
      reviewed_at: r.reviewed_at,
      resolution_note: r.resolution_note,
      created_at: r.inserted_at
    }
  end
end
