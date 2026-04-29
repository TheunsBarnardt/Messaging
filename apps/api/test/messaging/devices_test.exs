defmodule Messaging.DevicesTest do
  use Messaging.DataCase, async: false

  alias Messaging.Accounts.User
  alias Messaging.Auth
  alias Messaging.Devices
  alias Messaging.Devices.Device

  defp create_user(phone) do
    {:ok, u} = %User{} |> User.registration_changeset(%{phone_e164: phone}) |> Repo.insert()
    u
  end

  setup do
    {:ok, alice: create_user("+14155552671"), bob: create_user("+14155552672")}
  end

  describe "create/2 + list_for_user/1" do
    test "stores a row and lists it", %{alice: a} do
      assert {:ok, %Device{} = d} =
               Devices.create(a, %{
                 name: "Pixel 8",
                 platform: "android",
                 last_seen_at: DateTime.utc_now()
               })

      assert d.user_id == a.id
      assert d.name == "Pixel 8"

      assert [%Device{id: id}] = Devices.list_for_user(a)
      assert id == d.id
    end

    test "doesn't return another user's devices", %{alice: a, bob: b} do
      {:ok, _} = Devices.create(a, %{name: "A's", last_seen_at: DateTime.utc_now()})
      {:ok, _} = Devices.create(b, %{name: "B's", last_seen_at: DateTime.utc_now()})

      assert [d] = Devices.list_for_user(a)
      assert d.name == "A's"
    end
  end

  describe "revoke/2" do
    test "deletes the row + revokes the bound refresh jti", %{alice: a} do
      {:ok, tokens} = Auth.issue_tokens(a, name: "iPhone", platform: "ios")

      assert [%Device{} = d] = Devices.list_for_user(a)
      assert d.refresh_jti != nil

      # Refresh works before revoke.
      assert {:ok, _} = Auth.refresh(tokens.refresh_token)

      assert :ok = Devices.revoke(a, d.id)
      assert [] = Devices.list_for_user(a)

      # Refresh fails after revoke.
      assert {:error, :revoked} = Auth.refresh(tokens.refresh_token)
    end

    test "rejects another user's device", %{alice: a, bob: b} do
      {:ok, _} = Auth.issue_tokens(a, name: "A")
      [d] = Devices.list_for_user(a)
      assert {:error, :forbidden} = Devices.revoke(b, d.id)
    end
  end

  describe "link code flow" do
    test "create + consume returns the original user", %{alice: a} do
      {:ok, code, expires_at} = Devices.create_link_code(a)
      assert byte_size(code) == 6
      assert DateTime.compare(expires_at, DateTime.utc_now()) == :gt

      assert {:ok, %User{id: id}} = Devices.consume_link_code(code)
      assert id == a.id
    end

    test "consume is single-use", %{alice: a} do
      {:ok, code, _} = Devices.create_link_code(a)
      assert {:ok, _} = Devices.consume_link_code(code)
      assert {:error, :invalid_code} = Devices.consume_link_code(code)
    end

    test "consume normalizes whitespace + case", %{alice: a} do
      {:ok, code, _} = Devices.create_link_code(a)
      assert {:ok, _} = Devices.consume_link_code(" " <> String.downcase(code) <> " ")
    end

    test "rejects unknown codes" do
      assert {:error, :invalid_code} = Devices.consume_link_code("ZZZZZZ")
    end
  end

  describe "Auth.issue_tokens/2 with device_opts" do
    test "creates a device row with refresh_jti recorded", %{alice: a} do
      assert {:ok, _tokens} =
               Auth.issue_tokens(a, name: "Chrome", platform: "web", user_agent: "Mozilla/5.0")

      assert [d] = Devices.list_for_user(a)
      assert d.name == "Chrome"
      assert d.platform == "web"
      assert d.user_agent == "Mozilla/5.0"
      assert d.refresh_jti != nil
    end

    test "without opts, doesn't create a device (back-compat)", %{alice: a} do
      assert {:ok, _} = Auth.issue_tokens(a)
      assert [] = Devices.list_for_user(a)
    end
  end
end
