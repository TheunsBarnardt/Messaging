defmodule MessagingWeb.Integration.AuthFlowTest do
  use MessagingWeb.ConnCase, async: false

  import Mox

  alias Messaging.Accounts.OtpChallenge
  alias Messaging.SMS.MockAdapter
  alias Messaging.Repo

  @phone "+14155552671"

  setup :verify_on_exit!

  setup do
    Redix.command!(Messaging.Redix, ["FLUSHDB"])
    Hammer.delete_buckets("otp:request:#{@phone}")
    Hammer.delete_buckets("otp:verify:#{@phone}")
    :ok
  end

  test "full happy path: request_otp → verify_otp → /me → refresh → logout", %{conn: conn} do
    # Capture the code so we can verify it
    test_pid = self()

    expect(MockAdapter, :send_sms, fn @phone, body ->
      [code] = Regex.run(~r/\d{6}/, body)
      send(test_pid, {:code, code})
      :ok
    end)

    # 1. request_otp
    resp =
      conn
      |> post(~p"/api/v1/auth/request_otp", %{phone: @phone})
      |> json_response(200)

    assert is_binary(resp["challenge_id"])
    assert_receive {:code, code}

    # 2. verify_otp
    resp2 =
      build_conn()
      |> post(~p"/api/v1/auth/verify_otp", %{phone: @phone, code: code})
      |> json_response(200)

    access = resp2["access_token"]
    refresh = resp2["refresh_token"]
    assert is_binary(access)
    assert is_binary(refresh)
    assert resp2["user"]["phone_e164"] == @phone

    # 3. GET /me with access token
    resp3 =
      build_conn()
      |> put_req_header("authorization", "Bearer #{access}")
      |> get(~p"/api/v1/me")
      |> json_response(200)

    assert resp3["user"]["phone_e164"] == @phone

    # 4. PATCH /me
    resp4 =
      build_conn()
      |> put_req_header("authorization", "Bearer #{access}")
      |> patch(~p"/api/v1/me", %{display_name: "Alice"})
      |> json_response(200)

    assert resp4["user"]["display_name"] == "Alice"

    # 5. Refresh
    resp5 =
      build_conn()
      |> post(~p"/api/v1/auth/refresh", %{refresh_token: refresh})
      |> json_response(200)

    new_access = resp5["access_token"]
    assert is_binary(new_access)
    assert new_access != access

    # 6. Logout (revokes refresh)
    build_conn()
    |> put_req_header("authorization", "Bearer #{new_access}")
    |> post(~p"/api/v1/auth/logout", %{refresh_token: refresh})
    |> response(204)

    # 7. Refresh after logout fails
    build_conn()
    |> post(~p"/api/v1/auth/refresh", %{refresh_token: refresh})
    |> json_response(401)
  end

  test "request_otp rejects invalid phone", %{conn: conn} do
    body =
      conn
      |> post(~p"/api/v1/auth/request_otp", %{phone: "garbage"})
      |> json_response(422)

    assert body["error"]["message"] == "invalid_phone"
  end

  test "verify_otp with wrong code returns 401", %{conn: conn} do
    expect(MockAdapter, :send_sms, fn _, _ -> :ok end)
    conn |> post(~p"/api/v1/auth/request_otp", %{phone: @phone}) |> json_response(200)

    body =
      build_conn()
      |> post(~p"/api/v1/auth/verify_otp", %{phone: @phone, code: "000000"})
      |> json_response(401)

    assert body["error"]["message"] == "invalid"
  end

  test "GET /me without token returns 401", %{conn: conn} do
    conn |> get(~p"/api/v1/me") |> json_response(401)
  end

  test "request_otp rate-limits after 5 hits", %{conn: _conn} do
    expect(MockAdapter, :send_sms, 5, fn _, _ -> :ok end)

    for _ <- 1..5 do
      build_conn()
      |> post(~p"/api/v1/auth/request_otp", %{phone: @phone})
      |> json_response(200)
    end

    build_conn()
    |> post(~p"/api/v1/auth/request_otp", %{phone: @phone})
    |> json_response(429)

    # Cleanup: remove unconsumed challenges so other tests aren't affected
    Repo.delete_all(OtpChallenge)
  end
end
