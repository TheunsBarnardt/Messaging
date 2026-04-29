defmodule MessagingWeb.PushControllerTest do
  use MessagingWeb.ConnCase, async: false

  alias Messaging.Accounts.User
  alias Messaging.Auth
  alias Messaging.Push
  alias Messaging.Repo

  defp create_user(phone) do
    {:ok, user} = %User{} |> User.registration_changeset(%{phone_e164: phone}) |> Repo.insert()
    user
  end

  defp authed(conn, tok), do: put_req_header(conn, "authorization", "Bearer #{tok}")

  setup %{conn: conn} do
    Redix.command!(Messaging.Redix, ["FLUSHDB"])
    alice = create_user("+14155552671")
    {:ok, %{access_token: a_tok}} = Auth.issue_tokens(alice)
    {:ok, conn: conn, alice: alice, a_tok: a_tok}
  end

  test "POST /me/push_devices stores a token", %{conn: conn, alice: a, a_tok: a_tok} do
    body =
      conn
      |> authed(a_tok)
      |> post(~p"/api/v1/me/push_devices", %{
        platform: "android",
        push_token: "fcm-aaaaaaaaaa",
        app_version: "0.1.0",
        device_model: "Pixel 4"
      })
      |> json_response(200)

    assert body["device"]["platform"] == "android"
    assert is_binary(body["device"]["id"])
    assert Push.active_devices_for(a.id) |> length() == 1
  end

  test "rejects unknown platforms", %{conn: conn, a_tok: a_tok} do
    body =
      conn
      |> authed(a_tok)
      |> post(~p"/api/v1/me/push_devices", %{platform: "blackberry", push_token: "x"})
      |> json_response(422)

    assert body["error"]["message"] =~ "platform"
  end

  test "DELETE /me/push_devices/:token removes the row", %{conn: conn, alice: a, a_tok: a_tok} do
    {:ok, _} = Push.register(a, %{platform: :ios, push_token: "to-be-removed"})

    conn
    |> authed(a_tok)
    |> delete(~p"/api/v1/me/push_devices/to-be-removed")
    |> response(204)

    assert Push.active_devices_for(a.id) == []
  end

  test "DELETE rejects token belonging to another user", %{conn: conn, a_tok: a_tok} do
    other = create_user("+14155552672")
    {:ok, _} = Push.register(other, %{platform: :android, push_token: "not-mine"})

    conn
    |> authed(a_tok)
    |> delete(~p"/api/v1/me/push_devices/not-mine")
    |> response(403)
  end
end
