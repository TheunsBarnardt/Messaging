defmodule Messaging.CryptoTest do
  use Messaging.DataCase, async: false

  alias Messaging.Accounts.User
  alias Messaging.Conversations
  alias Messaging.Crypto

  defp create_user(phone) do
    {:ok, user} =
      %User{} |> User.registration_changeset(%{phone_e164: phone}) |> Repo.insert()

    user
  end

  setup do
    alice = create_user("+14155552671")
    bob = create_user("+14155552672")
    carol = create_user("+14155552673")
    {:ok, alice: alice, bob: bob, carol: carol}
  end

  describe "register_identity_key/2" do
    test "stores a new 32-byte X25519 public key", %{alice: a} do
      pk = :crypto.strong_rand_bytes(32)
      assert {:ok, key} = Crypto.register_identity_key(a, pk)
      assert key.identity_public_key == pk
      assert key.version == 1
    end

    test "rejects keys that are not 32 bytes", %{alice: a} do
      pk = :crypto.strong_rand_bytes(16)
      assert {:error, cs} = Crypto.register_identity_key(a, pk)
      assert cs.errors[:identity_public_key]
    end

    test "replacing an existing key bumps the version", %{alice: a} do
      pk1 = :crypto.strong_rand_bytes(32)
      pk2 = :crypto.strong_rand_bytes(32)
      {:ok, k1} = Crypto.register_identity_key(a, pk1)
      assert k1.version == 1
      {:ok, k2} = Crypto.register_identity_key(a, pk2)
      assert k2.version == 2
      assert k2.identity_public_key == pk2
    end
  end

  describe "lookup_identity_keys/1" do
    test "returns a map of registered users only", %{alice: a, bob: b, carol: c} do
      apk = :crypto.strong_rand_bytes(32)
      bpk = :crypto.strong_rand_bytes(32)
      {:ok, _} = Crypto.register_identity_key(a, apk)
      {:ok, _} = Crypto.register_identity_key(b, bpk)
      # carol intentionally not registered

      result = Crypto.lookup_identity_keys([a.id, b.id, c.id])
      assert result == %{a.id => apk, b.id => bpk}
    end
  end

  describe "post_wrapped_keys/3 + my_wrapped_keys/2" do
    setup %{alice: a, bob: b} do
      {:ok, conv} = Conversations.get_or_create_direct(a.id, b.id)
      {:ok, conv: conv}
    end

    test "the conversation creator wraps a key for each member", %{
      alice: a,
      bob: b,
      conv: conv
    } do
      wrap_a = :crypto.strong_rand_bytes(80)
      wrap_b = :crypto.strong_rand_bytes(80)

      assert {:ok, 2} =
               Crypto.post_wrapped_keys(a, conv.id, [
                 %{recipient_id: a.id, wrapped_key: wrap_a},
                 %{recipient_id: b.id, wrapped_key: wrap_b}
               ])

      assert [%{wrapped_key: ^wrap_a}] = Crypto.my_wrapped_keys(a, conv.id)
      assert [%{wrapped_key: ^wrap_b}] = Crypto.my_wrapped_keys(b, conv.id)
    end

    test "non-members cannot post keys", %{alice: a, conv: conv, carol: c} do
      assert {:error, :forbidden} =
               Crypto.post_wrapped_keys(c, conv.id, [
                 %{recipient_id: a.id, wrapped_key: :crypto.strong_rand_bytes(80)}
               ])
    end

    test "rejects entries with empty wrapped_key", %{alice: a, conv: conv, bob: b} do
      assert {:error, _cs} =
               Crypto.post_wrapped_keys(a, conv.id, [
                 %{recipient_id: b.id, wrapped_key: ""}
               ])
    end

    test "duplicate post replaces the existing wrapped key", %{alice: a, conv: conv, bob: b} do
      wrap1 = :crypto.strong_rand_bytes(80)
      wrap2 = :crypto.strong_rand_bytes(80)

      {:ok, _} = Crypto.post_wrapped_keys(a, conv.id, [%{recipient_id: b.id, wrapped_key: wrap1}])
      {:ok, _} = Crypto.post_wrapped_keys(a, conv.id, [%{recipient_id: b.id, wrapped_key: wrap2}])

      assert [%{wrapped_key: ^wrap2}] = Crypto.my_wrapped_keys(b, conv.id)
    end
  end

  describe "missing_recipients/3" do
    test "returns members without a wrapped key for the version", %{
      alice: a,
      bob: b,
      carol: c
    } do
      {:ok, conv} =
        Conversations.create_group(a, %{name: "G", member_ids: [b.id, c.id]})

      # alice posts a key for herself + bob, but not carol
      {:ok, _} =
        Crypto.post_wrapped_keys(a, conv.id, [
          %{recipient_id: a.id, wrapped_key: :crypto.strong_rand_bytes(80)},
          %{recipient_id: b.id, wrapped_key: :crypto.strong_rand_bytes(80)}
        ])

      assert {:ok, [missing]} = Crypto.missing_recipients(a, conv.id, 1)
      assert missing == c.id
    end

    test "rejects non-members", %{alice: a, bob: b, carol: c} do
      {:ok, conv} = Conversations.get_or_create_direct(a.id, b.id)
      assert {:error, :forbidden} = Crypto.missing_recipients(c, conv.id, 1)
    end
  end
end
