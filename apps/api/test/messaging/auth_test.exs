defmodule Messaging.AuthTest do
  use Messaging.DataCase, async: false

  alias Messaging.Auth
  alias Messaging.Auth.Guardian
  alias Messaging.Accounts.User

  setup do
    {:ok, user} =
      %User{}
      |> User.registration_changeset(%{phone_e164: "+14155552671"})
      |> Repo.insert()

    # Clean any leftover refresh keys from previous runs
    Redix.command!(Messaging.Redix, ["FLUSHDB"])

    {:ok, user: user}
  end

  describe "issue_tokens/1" do
    test "returns access + refresh tokens with correct types", %{user: user} do
      assert {:ok, %{access_token: access, refresh_token: refresh}} = Auth.issue_tokens(user)

      {:ok, access_claims} = Guardian.decode_and_verify(access)
      assert access_claims["typ"] == "access"
      assert access_claims["sub"] == user.id

      {:ok, refresh_claims} = Guardian.decode_and_verify(refresh)
      assert refresh_claims["typ"] == "refresh"
      assert refresh_claims["sub"] == user.id
      assert is_binary(refresh_claims["jti"])
    end

    test "records the refresh jti in Redis", %{user: user} do
      {:ok, %{refresh_token: refresh}} = Auth.issue_tokens(user)
      {:ok, %{"jti" => jti}} = Guardian.decode_and_verify(refresh)
      assert {:ok, 1} = Redix.command(Messaging.Redix, ["EXISTS", "auth:refresh:" <> jti])
    end
  end

  describe "refresh/1" do
    test "issues a new access token for a valid refresh", %{user: user} do
      {:ok, %{refresh_token: refresh}} = Auth.issue_tokens(user)

      assert {:ok, %{access_token: new_access}} = Auth.refresh(refresh)
      {:ok, claims} = Guardian.decode_and_verify(new_access)
      assert claims["typ"] == "access"
      assert claims["sub"] == user.id
    end

    test "rejects an access token presented as a refresh", %{user: user} do
      {:ok, %{access_token: access}} = Auth.issue_tokens(user)
      assert {:error, :invalid_token} = Auth.refresh(access)
    end

    test "rejects a malformed token" do
      assert {:error, :invalid_token} = Auth.refresh("not.a.jwt")
    end

    test "rejects a revoked refresh", %{user: user} do
      {:ok, %{refresh_token: refresh}} = Auth.issue_tokens(user)
      :ok = Auth.revoke_refresh_jwt(refresh)
      assert {:error, :revoked} = Auth.refresh(refresh)
    end
  end

  describe "revoke_refresh/1" do
    test "removes the jti from Redis", %{user: user} do
      {:ok, %{refresh_token: refresh}} = Auth.issue_tokens(user)
      {:ok, %{"jti" => jti}} = Guardian.decode_and_verify(refresh)

      :ok = Auth.revoke_refresh(jti)
      assert {:ok, 0} = Redix.command(Messaging.Redix, ["EXISTS", "auth:refresh:" <> jti])
    end
  end
end
