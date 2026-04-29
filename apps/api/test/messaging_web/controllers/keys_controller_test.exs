defmodule MessagingWeb.KeysControllerTest do
  use MessagingWeb.ConnCase, async: false

  alias Messaging.Accounts.User
  alias Messaging.Auth
  alias Messaging.Conversations
  alias Messaging.Repo

  defp create_user(phone) do
    {:ok, user} = %User{} |> User.registration_changeset(%{phone_e164: phone}) |> Repo.insert()
    user
  end

  defp authed(conn, tok), do: put_req_header(conn, "authorization", "Bearer #{tok}")

  setup %{conn: conn} do
    Redix.command!(Messaging.Redix, ["FLUSHDB"])
    alice = create_user("+14155552671")
    bob = create_user("+14155552672")
    {:ok, %{access_token: a_tok}} = Auth.issue_tokens(alice)
    {:ok, %{access_token: b_tok}} = Auth.issue_tokens(bob)
    {:ok, conn: conn, alice: alice, bob: bob, a_tok: a_tok, b_tok: b_tok}
  end

  test "POST /me/keys then GET /users/:id/keys round-trips", %{
    conn: conn,
    alice: alice,
    a_tok: a_tok,
    b_tok: b_tok
  } do
    pk_b64 =
      :crypto.strong_rand_bytes(32) |> Base.encode64(padding: false)

    body =
      conn
      |> authed(a_tok)
      |> post(~p"/api/v1/me/keys", %{identity_public_key: pk_b64})
      |> json_response(200)

    assert body["key"]["identity_public_key"] == pk_b64

    fetched =
      build_conn()
      |> authed(b_tok)
      |> get(~p"/api/v1/users/#{alice.id}/keys")
      |> json_response(200)

    assert fetched["key"]["identity_public_key"] == pk_b64
  end

  test "POST /users/lookup_keys returns only registered users", %{
    conn: conn,
    alice: alice,
    bob: bob,
    a_tok: a_tok
  } do
    apk = :crypto.strong_rand_bytes(32) |> Base.encode64(padding: false)

    conn
    |> authed(a_tok)
    |> post(~p"/api/v1/me/keys", %{identity_public_key: apk})
    |> response(200)

    body =
      build_conn()
      |> authed(a_tok)
      |> post(~p"/api/v1/users/lookup_keys", %{user_ids: [alice.id, bob.id]})
      |> json_response(200)

    assert body["keys"][alice.id] == apk
    refute Map.has_key?(body["keys"], bob.id)
  end

  test "POST /conversations/:id/keys + GET round-trip", %{
    conn: conn,
    alice: alice,
    bob: bob,
    a_tok: a_tok,
    b_tok: b_tok
  } do
    {:ok, conv} = Conversations.get_or_create_direct(alice.id, bob.id)

    wrap_a_b64 = :crypto.strong_rand_bytes(80) |> Base.encode64(padding: false)
    wrap_b_b64 = :crypto.strong_rand_bytes(80) |> Base.encode64(padding: false)

    conn
    |> authed(a_tok)
    |> post(~p"/api/v1/conversations/#{conv.id}/keys", %{
      key_version: 1,
      entries: [
        %{recipient_id: alice.id, wrapped_key: wrap_a_b64},
        %{recipient_id: bob.id, wrapped_key: wrap_b_b64}
      ]
    })
    |> json_response(200)

    bobs_keys =
      build_conn()
      |> authed(b_tok)
      |> get(~p"/api/v1/conversations/#{conv.id}/keys")
      |> json_response(200)

    assert [%{"wrapped_key" => bob_wrap, "key_version" => 1}] = bobs_keys["keys"]
    assert bob_wrap == wrap_b_b64
  end

  test "GET /conversations/:id/keys/missing flags members without a wrapped key", %{
    conn: conn,
    alice: alice,
    bob: bob,
    a_tok: a_tok
  } do
    {:ok, conv} = Conversations.get_or_create_direct(alice.id, bob.id)

    body =
      conn
      |> authed(a_tok)
      |> get(~p"/api/v1/conversations/#{conv.id}/keys/missing")
      |> json_response(200)

    assert body["key_version"] == 1
    assert Enum.sort(body["missing"]) == Enum.sort([alice.id, bob.id])
  end

  test "non-member can't post wrapped keys", %{
    a_tok: a_tok,
    b_tok: _b_tok
  } do
    other = create_user("+14155552677")
    {:ok, conv} = Conversations.get_or_create_direct(other.id, create_user("+14155552676").id)

    build_conn()
    |> authed(a_tok)
    |> post(~p"/api/v1/conversations/#{conv.id}/keys", %{
      entries: [%{recipient_id: other.id, wrapped_key: Base.encode64("xx")}]
    })
    |> response(403)
  end
end
