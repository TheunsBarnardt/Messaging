defmodule MessagingWeb.GroupControllerTest do
  use MessagingWeb.ConnCase, async: false

  alias Messaging.Accounts.User
  alias Messaging.Auth
  alias Messaging.Conversations
  alias Messaging.Repo

  setup %{conn: conn} do
    Redix.command!(Messaging.Redix, ["FLUSHDB"])
    alice = create_user("+14155552671")
    bob = create_user("+14155552672")
    carol = create_user("+14155552673")

    {:ok, %{access_token: a_tok}} = Auth.issue_tokens(alice)
    {:ok, %{access_token: b_tok}} = Auth.issue_tokens(bob)
    {:ok, %{access_token: c_tok}} = Auth.issue_tokens(carol)

    {:ok,
     conn: conn, alice: alice, bob: bob, carol: carol, a_tok: a_tok, b_tok: b_tok, c_tok: c_tok}
  end

  defp create_user(phone) do
    {:ok, user} =
      %User{}
      |> User.registration_changeset(%{phone_e164: phone})
      |> Repo.insert()

    user
  end

  defp authed(conn, tok), do: put_req_header(conn, "authorization", "Bearer #{tok}")

  test "POST /api/v1/groups creates a group with the creator as owner", %{
    a_tok: a_tok,
    bob: bob,
    carol: carol
  } do
    body =
      build_conn()
      |> authed(a_tok)
      |> post(~p"/api/v1/groups", %{name: "Trip", member_ids: [bob.id, carol.id]})
      |> json_response(200)

    assert body["group"]["name"] == "Trip"
    assert body["group"]["type"] == "group"
  end

  test "GET /api/v1/groups/:id returns the group + members for a member", %{
    alice: a,
    bob: b,
    a_tok: _a_tok,
    b_tok: b_tok,
    c_tok: c_tok
  } do
    {:ok, conv} = Conversations.create_group(a, %{name: "G", member_ids: [b.id]})

    body =
      build_conn()
      |> authed(b_tok)
      |> get(~p"/api/v1/groups/#{conv.id}")
      |> json_response(200)

    assert body["group"]["id"] == conv.id
    assert length(body["members"]) == 2

    # Non-member: 403
    build_conn()
    |> authed(c_tok)
    |> get(~p"/api/v1/groups/#{conv.id}")
    |> json_response(403)
  end

  test "PATCH /api/v1/groups/:id requires admin or owner", %{
    alice: a,
    bob: b,
    a_tok: a_tok,
    b_tok: b_tok
  } do
    {:ok, conv} = Conversations.create_group(a, %{name: "G", member_ids: [b.id]})

    # owner can update
    body =
      build_conn()
      |> authed(a_tok)
      |> patch(~p"/api/v1/groups/#{conv.id}", %{name: "G2"})
      |> json_response(200)

    assert body["group"]["name"] == "G2"

    # plain member cannot
    build_conn()
    |> authed(b_tok)
    |> patch(~p"/api/v1/groups/#{conv.id}", %{name: "G3"})
    |> json_response(403)
  end

  test "POST /api/v1/groups/:id/members respects who_can_add_members=admins", %{
    alice: a,
    bob: b,
    carol: c,
    a_tok: a_tok,
    b_tok: b_tok
  } do
    {:ok, conv} =
      Conversations.create_group(a, %{
        name: "G",
        member_ids: [b.id],
        settings: %{"who_can_add_members" => "admins"}
      })

    # member b is not admin → 403
    build_conn()
    |> authed(b_tok)
    |> post(~p"/api/v1/groups/#{conv.id}/members", %{user_id: c.id})
    |> response(403)

    # owner a → 204
    build_conn()
    |> authed(a_tok)
    |> post(~p"/api/v1/groups/#{conv.id}/members", %{user_id: c.id})
    |> response(204)

    assert Conversations.member?(conv.id, c.id)
  end

  test "DELETE /api/v1/groups/:id/members/:user_id allows self-removal and admin-removal", %{
    alice: a,
    bob: b,
    carol: c,
    a_tok: a_tok,
    b_tok: b_tok,
    c_tok: c_tok
  } do
    {:ok, conv} = Conversations.create_group(a, %{name: "G", member_ids: [b.id, c.id]})

    # bob removes himself
    build_conn()
    |> authed(b_tok)
    |> delete(~p"/api/v1/groups/#{conv.id}/members/#{b.id}")
    |> response(204)

    refute Conversations.member?(conv.id, b.id)

    # carol cannot remove alice (carol isn't admin)
    build_conn()
    |> authed(c_tok)
    |> delete(~p"/api/v1/groups/#{conv.id}/members/#{a.id}")
    |> response(403)

    # alice can remove carol
    build_conn()
    |> authed(a_tok)
    |> delete(~p"/api/v1/groups/#{conv.id}/members/#{c.id}")
    |> response(204)
  end

  test "PATCH /api/v1/groups/:id/members/:user_id changes role", %{
    alice: a,
    bob: b,
    a_tok: a_tok
  } do
    {:ok, conv} = Conversations.create_group(a, %{name: "G", member_ids: [b.id]})

    build_conn()
    |> authed(a_tok)
    |> patch(~p"/api/v1/groups/#{conv.id}/members/#{b.id}", %{role: "admin"})
    |> response(204)

    assert Conversations.member_role(conv.id, b.id) == :admin
  end

  test "POST /api/v1/groups/:id/invites returns a token; redeem adds the user", %{
    alice: a,
    bob: b,
    carol: c,
    a_tok: a_tok,
    c_tok: c_tok
  } do
    {:ok, conv} = Conversations.create_group(a, %{name: "G", member_ids: [b.id]})

    %{"invite" => %{"token" => token}} =
      build_conn()
      |> authed(a_tok)
      |> post(~p"/api/v1/groups/#{conv.id}/invites", %{})
      |> json_response(200)

    body =
      build_conn()
      |> authed(c_tok)
      |> post(~p"/api/v1/invites/#{token}/redeem", %{})
      |> json_response(200)

    assert body["group"]["id"] == conv.id
    assert Conversations.member?(conv.id, c.id)
  end

  test "redeem of unknown token returns 404", %{c_tok: c_tok} do
    build_conn()
    |> authed(c_tok)
    |> post(~p"/api/v1/invites/garbage/redeem", %{})
    |> json_response(404)
  end
end
