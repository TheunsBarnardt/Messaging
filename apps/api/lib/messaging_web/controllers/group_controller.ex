defmodule MessagingWeb.GroupController do
  use MessagingWeb, :controller

  alias Messaging.Conversations
  alias Messaging.Conversations.Conversation

  action_fallback MessagingWeb.FallbackController

  # POST /api/v1/groups
  def create(conn, params) do
    user = conn.assigns.current_user

    attrs = %{
      name: params["name"] || "",
      avatar_url: params["avatar_url"],
      settings: params["settings"] || %{},
      member_ids: params["member_ids"] || []
    }

    case Conversations.create_group(user, attrs) do
      {:ok, conv} -> json(conn, %{group: render_group(conv)})
      {:error, %Ecto.Changeset{} = cs} -> {:error, :unprocessable_entity, format_changeset(cs)}
      {:error, reason} -> {:error, :unprocessable_entity, to_string(reason)}
    end
  end

  # GET /api/v1/groups/:id
  def show(conn, %{"id" => id}) do
    with {:ok, conv} <- fetch_group(id),
         :ok <- assert_member(conv, conn.assigns.current_user) do
      json(conn, %{
        group: render_group(conv),
        members: render_members(Conversations.list_members(id))
      })
    end
  end

  # PATCH /api/v1/groups/:id
  def update(conn, %{"id" => id} = params) do
    with {:ok, conv} <- fetch_group(id),
         :ok <- assert_admin_or_owner(conv, conn.assigns.current_user),
         attrs <- Map.take(params, ["name", "avatar_url", "settings"]),
         {:ok, updated} <-
           Conversations.update_group(conv, conn.assigns.current_user, atomize(attrs)) do
      json(conn, %{group: render_group(updated)})
    else
      {:error, %Ecto.Changeset{} = cs} -> {:error, :unprocessable_entity, format_changeset(cs)}
      err -> err
    end
  end

  # POST /api/v1/groups/:id/members  body: %{user_id}
  def add_member(conn, %{"id" => id, "user_id" => user_id}) when is_binary(user_id) do
    actor = conn.assigns.current_user

    with {:ok, conv} <- fetch_group(id),
         :ok <- assert_can_add(conv, actor),
         {:ok, _m} <- Conversations.add_member(conv, actor, user_id) do
      send_resp(conn, 204, "")
    end
  end

  def add_member(_conn, _), do: {:error, :bad_request, "user_id required"}

  # DELETE /api/v1/groups/:id/members/:user_id
  def remove_member(conn, %{"id" => id, "user_id" => user_id}) do
    actor = conn.assigns.current_user

    with {:ok, conv} <- fetch_group(id),
         :ok <- assert_can_remove(conv, actor, user_id),
         :ok <- Conversations.remove_member(conv, actor, user_id) do
      send_resp(conn, 204, "")
    end
  end

  # PATCH /api/v1/groups/:id/members/:user_id  body: %{role}
  def change_role(conn, %{"id" => id, "user_id" => user_id, "role" => role_str}) do
    role = parse_role(role_str)
    actor = conn.assigns.current_user

    with true <- role != :invalid || {:error, :bad_request, "invalid_role"},
         {:ok, conv} <- fetch_group(id),
         :ok <- assert_admin_or_owner(conv, actor),
         {:ok, _m} <- Conversations.change_role(conv, actor, user_id, role) do
      send_resp(conn, 204, "")
    end
  end

  def change_role(_conn, _), do: {:error, :bad_request, "role required"}

  # POST /api/v1/groups/:id/invites  body: %{expires_at?, max_uses?}
  def create_invite(conn, %{"id" => id} = params) do
    actor = conn.assigns.current_user

    with {:ok, conv} <- fetch_group(id),
         :ok <- assert_admin_or_owner(conv, actor),
         {:ok, invite} <-
           Conversations.create_invite(conv, actor,
             expires_at: parse_iso(params["expires_at"]),
             max_uses: parse_int(params["max_uses"])
           ) do
      json(conn, %{invite: render_invite(invite)})
    end
  end

  # POST /api/v1/invites/:token/redeem
  def redeem_invite(conn, %{"token" => token}) do
    case Conversations.redeem_invite(token, conn.assigns.current_user) do
      {:ok, conv} -> json(conn, %{group: render_group(conv)})
      {:error, :invalid} -> {:error, :not_found, "invite_not_found"}
      {:error, :inactive} -> {:error, :gone, "invite_inactive"}
      {:error, reason} -> {:error, :unprocessable_entity, to_string(reason)}
    end
  end

  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------

  defp fetch_group(id) do
    case Conversations.get(id) do
      %Conversation{type: :group} = c -> {:ok, c}
      %Conversation{} -> {:error, :not_found, "not_a_group"}
      nil -> {:error, :not_found, "group_not_found"}
    end
  end

  defp assert_member(%Conversation{} = conv, user) do
    if Conversations.member?(conv.id, user.id),
      do: :ok,
      else: {:error, :forbidden, "not_a_member"}
  end

  defp assert_admin_or_owner(%Conversation{} = conv, user) do
    case Conversations.member_role(conv.id, user.id) do
      role when role in [:owner, :admin] -> :ok
      _ -> {:error, :forbidden, "requires_admin"}
    end
  end

  defp assert_can_add(%Conversation{} = conv, user) do
    if Conversations.can_add_members?(conv, user.id),
      do: :ok,
      else: {:error, :forbidden, "cannot_add_members"}
  end

  # Removing yourself is always allowed; removing someone else requires admin/owner.
  defp assert_can_remove(_conv, %{id: actor_id}, target_id) when actor_id == target_id, do: :ok
  defp assert_can_remove(conv, actor, _target_id), do: assert_admin_or_owner(conv, actor)

  defp parse_role("owner"), do: :owner
  defp parse_role("admin"), do: :admin
  defp parse_role("member"), do: :member
  defp parse_role(_), do: :invalid

  defp parse_iso(nil), do: nil

  defp parse_iso(s) when is_binary(s) do
    case DateTime.from_iso8601(s) do
      {:ok, dt, _} -> dt
      _ -> nil
    end
  end

  defp parse_int(nil), do: nil
  defp parse_int(n) when is_integer(n), do: n

  defp parse_int(s) when is_binary(s) do
    case Integer.parse(s) do
      {n, _} -> n
      _ -> nil
    end
  end

  defp atomize(map) do
    for {k, v} <- map, into: %{}, do: {String.to_existing_atom(k), v}
  end

  defp render_group(c) do
    %{
      id: c.id,
      type: c.type,
      name: c.name,
      avatar_url: c.avatar_url,
      settings: c.settings,
      created_by: c.created_by,
      last_message_at: c.last_message_at
    }
  end

  defp render_members(members) do
    Enum.map(members, fn m ->
      %{user_id: m.user_id, role: m.role, joined_at: m.joined_at, last_read_seq: m.last_read_seq}
    end)
  end

  defp render_invite(i) do
    %{
      id: i.id,
      token: i.token,
      expires_at: i.expires_at,
      max_uses: i.max_uses,
      use_count: i.use_count,
      revoked_at: i.revoked_at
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
