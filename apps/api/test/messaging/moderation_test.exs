defmodule Messaging.ModerationTest do
  use Messaging.DataCase, async: false

  alias Messaging.Accounts.User
  alias Messaging.Moderation

  defp create_user(phone, opts \\ []) do
    {:ok, u} = %User{} |> User.registration_changeset(%{phone_e164: phone}) |> Repo.insert()
    if opts[:admin], do: Repo.update!(Ecto.Changeset.change(u, is_admin: true)), else: u
  end

  setup do
    {:ok,
     alice: create_user("+14155552671"),
     bob: create_user("+14155552672"),
     mod: create_user("+14155552699", admin: true)}
  end

  describe "block / unblock" do
    test "blocks both ways are detected by blocked?/2", %{alice: a, bob: b} do
      refute Moderation.blocked?(a, b)
      assert {:ok, _} = Moderation.block(a, b.id)
      assert Moderation.blocked?(a, b)
      assert Moderation.blocked?(b, a)
    end

    test "rejects blocking yourself", %{alice: a} do
      assert {:error, :self} = Moderation.block(a, a.id)
    end

    test "block is idempotent", %{alice: a, bob: b} do
      assert {:ok, b1} = Moderation.block(a, b.id)
      assert {:ok, b2} = Moderation.block(a, b.id)
      assert b1.id == b2.id
    end

    test "unblock removes the relationship", %{alice: a, bob: b} do
      Moderation.block(a, b.id)
      assert :ok = Moderation.unblock(a, b.id)
      refute Moderation.blocked?(a, b)
    end
  end

  describe "reports" do
    test "create_report stores a row", %{alice: a, bob: b} do
      assert {:ok, r} =
               Moderation.create_report(a, %{
                 target: :user,
                 target_user_id: b.id,
                 reason: "abuse",
                 description: "rude"
               })

      assert r.reporter_id == a.id
      assert r.status == :open
    end

    test "rejects report missing the target id", %{alice: a} do
      assert {:error, %Ecto.Changeset{}} =
               Moderation.create_report(a, %{target: :user, reason: "spam"})
    end

    test "non-admin cannot review", %{alice: a, bob: b} do
      {:ok, r} =
        Moderation.create_report(a, %{target: :user, target_user_id: b.id, reason: "abuse"})

      assert {:error, :forbidden} = Moderation.review_report(a, r.id, %{status: :dismissed})
    end

    test "admin can review", %{alice: a, bob: b, mod: m} do
      {:ok, r} =
        Moderation.create_report(a, %{target: :user, target_user_id: b.id, reason: "abuse"})

      assert {:ok, reviewed} =
               Moderation.review_report(m, r.id, %{
                 status: :dismissed,
                 resolution_note: "not abusive"
               })

      assert reviewed.status == :dismissed
      assert reviewed.reviewer_id == m.id
      assert reviewed.reviewed_at != nil
    end
  end

  describe "suspension" do
    test "admin suspends + unsuspends", %{bob: b, mod: m} do
      assert {:ok, suspended} = Moderation.suspend(m, b.id, "spammer")
      assert suspended.suspended_at != nil
      assert suspended.suspension_reason == "spammer"

      assert {:ok, restored} = Moderation.unsuspend(m, suspended.id)
      assert restored.suspended_at == nil
    end

    test "non-admin cannot suspend", %{alice: a, bob: b} do
      assert {:error, :forbidden} = Moderation.suspend(a, b.id, "tries")
    end
  end
end
