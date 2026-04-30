defmodule MessagingWeb.CallsController do
  use MessagingWeb, :controller

  alias Messaging.Calls

  action_fallback MessagingWeb.FallbackController

  # POST /api/v1/conversations/:id/calls
  # body: %{kind: "audio" | "video"}
  def start(conn, %{"id" => conversation_id} = params) do
    user = conn.assigns.current_user
    kind = parse_kind(params["kind"])

    cond do
      kind == :invalid ->
        {:error, :unprocessable_entity, "kind must be audio|video"}

      true ->
        case Calls.start(conversation_id, user, %{kind: kind}) do
          {:ok, %{call: call, token: token, ws_url: ws_url}} ->
            json(conn, render_session(call, token, ws_url))

          {:error, :not_found} ->
            {:error, :not_found, "conversation_not_found"}

          {:error, :forbidden} ->
            {:error, :forbidden, "not_a_member"}

          {:error, %Ecto.Changeset{}} ->
            {:error, :unprocessable_entity, "invalid_call"}
        end
    end
  end

  # POST /api/v1/calls/:id/join
  def join(conn, %{"id" => call_id}) do
    case Calls.join(call_id, conn.assigns.current_user) do
      {:ok, %{call: call, token: token, ws_url: ws_url}} ->
        json(conn, render_session(call, token, ws_url))

      {:error, :not_found} ->
        {:error, :not_found, "call_not_found"}

      {:error, :forbidden} ->
        {:error, :forbidden, "not_a_member"}

      {:error, :not_joinable} ->
        {:error, :unprocessable_entity, "call_not_joinable"}
    end
  end

  # POST /api/v1/calls/:id/decline
  def decline(conn, %{"id" => call_id}) do
    case Calls.decline(call_id, conn.assigns.current_user) do
      {:ok, call} -> json(conn, %{call: render_call(call)})
      {:error, :not_found} -> {:error, :not_found, "call_not_found"}
      {:error, :forbidden} -> {:error, :forbidden, "not_a_member"}
    end
  end

  # POST /api/v1/calls/:id/end
  def end_call(conn, %{"id" => call_id}) do
    case Calls.end_call(call_id, conn.assigns.current_user) do
      {:ok, call} -> json(conn, %{call: render_call(call)})
      {:error, :not_found} -> {:error, :not_found, "call_not_found"}
      {:error, :forbidden} -> {:error, :forbidden, "not_a_member"}
    end
  end

  # GET /api/v1/me/calls
  def index(conn, _params) do
    calls = Calls.list_for_user(conn.assigns.current_user, limit: 100)
    json(conn, %{calls: Enum.map(calls, &render_call/1)})
  end

  # GET /api/v1/calls/:id
  def show(conn, %{"id" => call_id}) do
    case Calls.get_for_user(call_id, conn.assigns.current_user) do
      {:ok, call} -> json(conn, %{call: render_call(call)})
      {:error, :forbidden} -> {:error, :forbidden, "not_a_member"}
      {:error, :not_found} -> {:error, :not_found, "call_not_found"}
    end
  end

  defp parse_kind("audio"), do: :audio
  defp parse_kind("video"), do: :video
  defp parse_kind(_), do: :invalid

  defp render_call(c) do
    %{
      id: c.id,
      conversation_id: c.conversation_id,
      initiator_id: c.initiator_id,
      room_name: c.room_name,
      kind: Atom.to_string(c.kind),
      status: Atom.to_string(c.status),
      started_at: c.started_at,
      ended_at: c.ended_at,
      inserted_at: c.inserted_at
    }
  end

  defp render_session(call, token, ws_url) do
    %{call: render_call(call), token: token, ws_url: ws_url}
  end
end
