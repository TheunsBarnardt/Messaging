defmodule MessagingWeb.UserController do
  use MessagingWeb, :controller

  alias Messaging.Accounts

  action_fallback MessagingWeb.FallbackController

  def me(conn, _params) do
    json(conn, %{user: render_user(conn.assigns.current_user)})
  end

  def update_me(conn, params) do
    attrs = Map.take(params, ["display_name", "avatar_url"])

    case Accounts.update_profile(conn.assigns.current_user, attrs) do
      {:ok, user} -> json(conn, %{user: render_user(user)})
      {:error, %Ecto.Changeset{} = cs} -> {:error, :unprocessable_entity, format_changeset(cs)}
    end
  end

  defp render_user(user) do
    %{
      id: user.id,
      phone_e164: user.phone_e164,
      display_name: user.display_name,
      avatar_url: user.avatar_url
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
