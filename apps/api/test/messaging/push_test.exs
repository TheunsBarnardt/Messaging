defmodule Messaging.PushTest do
  use Messaging.DataCase, async: false

  import ExUnit.CaptureLog

  alias Messaging.Accounts.User
  alias Messaging.Push
  alias Messaging.Push.Device

  defp create_user(phone) do
    {:ok, user} =
      %User{} |> User.registration_changeset(%{phone_e164: phone}) |> Repo.insert()

    user
  end

  setup do
    alice = create_user("+14155552671")
    bob = create_user("+14155552672")
    {:ok, alice: alice, bob: bob}
  end

  describe "register/2" do
    test "stores a new device row", %{alice: a} do
      assert {:ok, d} =
               Push.register(a, %{platform: :android, push_token: "fcm-token-aaa"})

      assert d.user_id == a.id
      assert d.platform == :android
      assert d.failure_count == 0
      assert d.last_seen_at != nil
    end

    test "re-registering the same token bumps last_seen_at + clears failure", %{alice: a} do
      {:ok, d1} = Push.register(a, %{platform: :ios, push_token: "tok-1"})
      Push.record_failure(d1, :rate_limited)

      reloaded = Repo.get!(Device, d1.id)
      assert reloaded.failure_count == 1

      {:ok, d2} = Push.register(a, %{platform: :ios, push_token: "tok-1"})
      assert d2.id == d1.id
      assert d2.failure_count == 0
      assert d2.last_failure_at == nil
    end

    test "re-registering token that belongs to another user reassigns it", %{alice: a, bob: b} do
      {:ok, _} = Push.register(a, %{platform: :android, push_token: "shared"})
      {:ok, d} = Push.register(b, %{platform: :android, push_token: "shared"})
      assert d.user_id == b.id
      # And alice has no devices anymore
      assert Push.active_devices_for(a.id) == []
    end
  end

  describe "active_devices_for/1" do
    test "filters out stale rows", %{alice: a} do
      {:ok, fresh} = Push.register(a, %{platform: :android, push_token: "fresh"})

      old_at = DateTime.utc_now() |> DateTime.add(-90 * 86_400, :second)

      {:ok, _stale} =
        Repo.insert(%Device{
          user_id: a.id,
          platform: :android,
          push_token: "stale",
          last_seen_at: old_at,
          failure_count: 0
        })

      ids = Push.active_devices_for(a.id) |> Enum.map(& &1.id)
      assert ids == [fresh.id]
    end

    test "filters out high-failure rows", %{alice: a} do
      {:ok, _} = Push.register(a, %{platform: :android, push_token: "broken"})

      Repo.update_all(Device,
        set: [failure_count: 99]
      )

      assert Push.active_devices_for(a.id) == []
    end
  end

  describe "record_failure/2" do
    test "deletes the row for fatal reasons", %{alice: a} do
      {:ok, d} = Push.register(a, %{platform: :android, push_token: "dead"})
      :ok = Push.record_failure(d, :unregistered)
      assert Repo.get(Device, d.id) == nil
    end

    test "bumps the counter for transient reasons", %{alice: a} do
      {:ok, d} = Push.register(a, %{platform: :android, push_token: "limp"})
      :ok = Push.record_failure(d, :rate_limited)
      d2 = Repo.get!(Device, d.id)
      :ok = Push.record_failure(d2, :rate_limited)
      assert Repo.get!(Device, d.id).failure_count == 2
    end
  end

  describe "dispatch/2" do
    setup do
      prev = Logger.level()
      Logger.configure(level: :info)
      on_exit(fn -> Logger.configure(level: prev) end)
      :ok
    end

    test "calls the configured adapter for each active device", %{alice: a} do
      {:ok, _} = Push.register(a, %{platform: :android, push_token: "abcd1234"})

      log =
        capture_log(fn ->
          :ok =
            Push.dispatch(a.id, %{
              conversation_id: Ecto.UUID.generate(),
              message_id: Ecto.UUID.generate(),
              seq: 1,
              sender_id: a.id
            })
        end)

      assert log =~ "[push:console]"
      assert log =~ "platform=android"
    end

    test "no-ops when the user has no devices", %{alice: a} do
      :ok =
        Push.dispatch(a.id, %{
          conversation_id: Ecto.UUID.generate(),
          message_id: Ecto.UUID.generate(),
          seq: 1,
          sender_id: nil
        })
    end
  end
end
