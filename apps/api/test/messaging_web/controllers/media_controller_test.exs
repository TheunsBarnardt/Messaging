defmodule MessagingWeb.MediaControllerTest do
  use MessagingWeb.ConnCase, async: false
  @moduletag :integration

  alias Messaging.Accounts.User
  alias Messaging.Auth
  alias Messaging.Media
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

  test "POST /api/v1/media/uploads returns a presigned PUT URL", %{conn: conn, a_tok: a_tok} do
    body =
      conn
      |> authed(a_tok)
      |> post(~p"/api/v1/media/uploads", %{kind: "image", content_type: "image/jpeg"})
      |> json_response(200)

    assert is_binary(body["upload"]["id"])
    assert body["upload"]["kind"] == "image"
    assert is_binary(body["upload"]["upload_url"])
    assert String.contains?(body["upload"]["upload_url"], "X-Amz-Signature")
  end

  test "rejects unknown kinds", %{conn: conn, a_tok: a_tok} do
    body =
      conn
      |> authed(a_tok)
      |> post(~p"/api/v1/media/uploads", %{kind: "ufo", content_type: "image/jpeg"})
      |> json_response(422)

    assert body["error"]["message"] =~ "kind"
  end

  test "complete + download flow returns a usable GET URL", %{
    conn: conn,
    alice: alice,
    a_tok: a_tok
  } do
    payload = "fake-bytes-#{System.system_time()}"

    {:ok, %{asset: asset, upload_url: put_url}} =
      Media.request_upload(alice, %{kind: :image, content_type: "image/jpeg"})

    {:ok, status, _h, _b} =
      :hackney.request(:put, put_url, [{"content-type", "image/jpeg"}], payload, [:with_body])

    assert status in 200..299

    completed =
      build_conn()
      |> authed(a_tok)
      |> post(~p"/api/v1/media/uploads/#{asset.id}/complete", %{byte_size: byte_size(payload)})
      |> json_response(200)

    assert completed["asset"]["status"] == "uploaded"

    res =
      build_conn()
      |> authed(a_tok)
      |> get(~p"/api/v1/media/#{asset.id}/url")
      |> json_response(200)

    assert is_binary(res["url"])
    {:ok, 200, _h, body} = :hackney.request(:get, res["url"], [], "", [:with_body])
    assert body == payload
  end
end
