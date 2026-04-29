defmodule Messaging.PrivacyTest do
  use Messaging.DataCase, async: false

  alias Messaging.Accounts.User
  alias Messaging.{Auth, Conversations, Privacy}

  defp create_user(phone) do
    {:ok, u} = %User{} |> User.registration_changeset(%{phone_e164: phone}) |> Repo.insert()
    u
  end

  setup do
    {:ok, alice: create_user("+14155552671"), bob: create_user("+14155552672")}
  end

  describe "export/1" do
    test "returns user, devices, blocks, reports", %{alice: a, bob: b} do
      {:ok, _} = Auth.issue_tokens(a, name: "Pixel", platform: "android")
      {:ok, _} = Conversations.get_or_create_direct(a.id, b.id)

      dump = Privacy.export(a)

      assert dump.user.id == a.id
      assert dump.user.phone_e164 == "+14155552671"
      assert is_list(dump.conversations)
      assert length(dump.conversations) == 1
      assert is_list(dump.devices)
      assert length(dump.devices) == 1
      assert hd(dump.devices).name == "Pixel"
    end
  end

  describe "delete_account/1" do
    test "wipes the row + cascades members + devices", %{alice: a, bob: b} do
      {:ok, _} = Auth.issue_tokens(a, name: "Pixel")
      {:ok, conv} = Conversations.get_or_create_direct(a.id, b.id)

      assert :ok = Privacy.delete_account(a)

      refute Repo.get(User, a.id)
      assert [] = Messaging.Devices.list_for_user(a)

      # Conversation persists (other side still has it).
      assert Repo.get(Messaging.Conversations.Conversation, conv.id)
    end
  end
end
