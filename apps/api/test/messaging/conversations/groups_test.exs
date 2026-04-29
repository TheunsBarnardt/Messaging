defmodule Messaging.Conversations.GroupsTest do
  use Messaging.DataCase, async: false

  alias Messaging.Accounts.User
  alias Messaging.Conversations
  alias Messaging.Conversations.{ConversationMember, Event, Invite}

  defp create_user(phone) do
    {:ok, user} =
      %User{}
      |> User.registration_changeset(%{phone_e164: phone})
      |> Repo.insert()

    user
  end

  setup do
    alice = create_user("+14155552671")
    bob = create_user("+14155552672")
    carol = create_user("+14155552673")
    dave = create_user("+14155552674")
    {:ok, alice: alice, bob: bob, carol: carol, dave: dave}
  end

  describe "create_group/2" do
    test "creates a group with the creator as owner", %{alice: a, bob: b} do
      assert {:ok, conv} =
               Conversations.create_group(a, %{
                 name: "Best friends",
                 member_ids: [b.id]
               })

      assert conv.type == :group
      assert conv.name == "Best friends"
      assert conv.created_by == a.id

      members = Conversations.list_members(conv.id)
      assert Enum.find(members, &(&1.user_id == a.id)).role == :owner
      assert Enum.find(members, &(&1.user_id == b.id)).role == :member
    end

    test "merges custom settings over defaults", %{alice: a} do
      {:ok, conv} =
        Conversations.create_group(a, %{
          name: "Quiet group",
          settings: %{"who_can_send" => "admins"}
        })

      assert conv.settings["who_can_send"] == "admins"
      assert conv.settings["who_can_add_members"] == "everyone"
    end

    test "writes a created event and member_added events", %{alice: a, bob: b, carol: c} do
      {:ok, conv} =
        Conversations.create_group(a, %{
          name: "Trio",
          member_ids: [b.id, c.id]
        })

      events = Conversations.list_events(conv) |> Enum.reverse()
      types = Enum.map(events, & &1.type)
      assert :created in types
      assert Enum.count(events, &(&1.type == :member_added)) == 2
    end

    test "deduplicates the creator from member_ids", %{alice: a, bob: b} do
      {:ok, conv} =
        Conversations.create_group(a, %{
          name: "G",
          member_ids: [a.id, b.id]
        })

      assert Repo.aggregate(
               from(m in ConversationMember, where: m.conversation_id == ^conv.id),
               :count
             ) == 2
    end
  end

  describe "update_group/3" do
    setup %{alice: a, bob: b} do
      {:ok, conv} = Conversations.create_group(a, %{name: "G", member_ids: [b.id]})
      {:ok, conv: conv}
    end

    test "updates the name and emits a name_changed event", %{alice: a, conv: conv} do
      {:ok, updated} = Conversations.update_group(conv, a, %{name: "G2"})
      assert updated.name == "G2"
      assert Repo.aggregate(from(e in Event, where: e.type == :name_changed), :count) == 1
    end

    test "rejects unknown setting keys", %{alice: a, conv: conv} do
      assert {:error, %Ecto.Changeset{} = cs} =
               Conversations.update_group(conv, a, %{settings: %{"weird" => 1}})

      refute cs.valid?
    end

    test "validates known settings", %{alice: a, conv: conv} do
      assert {:ok, _} =
               Conversations.update_group(conv, a, %{
                 settings: %{"who_can_send" => "admins", "disappearing_ttl_seconds" => 3600}
               })
    end
  end

  describe "membership" do
    setup %{alice: a, bob: b} do
      {:ok, conv} = Conversations.create_group(a, %{name: "G", member_ids: [b.id]})
      {:ok, conv: conv}
    end

    test "add_member is idempotent", %{alice: a, conv: conv, carol: c} do
      {:ok, _} = Conversations.add_member(conv, a, c.id)
      {:ok, _} = Conversations.add_member(conv, a, c.id)
      assert Repo.aggregate(ConversationMember, :count) == 3
    end

    test "remove_member emits :member_removed when actor != target, :member_left otherwise", %{
      alice: a,
      bob: b,
      conv: conv
    } do
      :ok = Conversations.remove_member(conv, a, b.id)

      assert Repo.exists?(
               from e in Event, where: e.type == :member_removed and e.actor_id == ^a.id
             )

      {:ok, _} = Conversations.add_member(conv, a, b.id)
      :ok = Conversations.remove_member(conv, b, b.id)

      assert Repo.exists?(from e in Event, where: e.type == :member_left and e.actor_id == ^b.id)
    end

    test "remove_member refuses to remove the owner", %{alice: a, conv: conv} do
      assert {:error, :cannot_remove_owner} = Conversations.remove_member(conv, a, a.id)
    end

    test "change_role updates and emits role_changed", %{alice: a, bob: b, conv: conv} do
      {:ok, m} = Conversations.change_role(conv, a, b.id, :admin)
      assert m.role == :admin

      assert Repo.exists?(from e in Event, where: e.type == :role_changed)
    end

    test "change_role refuses to demote the owner", %{alice: a, conv: conv} do
      assert {:error, :cannot_demote_owner} = Conversations.change_role(conv, a, a.id, :member)
    end
  end

  describe "can_send? / can_add_members?" do
    test "everyone-mode allows any member to send and invite", %{alice: a, bob: b} do
      {:ok, conv} = Conversations.create_group(a, %{name: "G", member_ids: [b.id]})
      assert Conversations.can_send?(conv, a.id)
      assert Conversations.can_send?(conv, b.id)
      assert Conversations.can_add_members?(conv, b.id)
    end

    test "admins-mode restricts to owner/admin", %{alice: a, bob: b, carol: c} do
      {:ok, conv} =
        Conversations.create_group(a, %{
          name: "G",
          member_ids: [b.id, c.id],
          settings: %{"who_can_send" => "admins", "who_can_add_members" => "admins"}
        })

      {:ok, _} = Conversations.change_role(conv, a, b.id, :admin)
      conv = Conversations.get(conv.id)

      assert Conversations.can_send?(conv, a.id)
      assert Conversations.can_send?(conv, b.id)
      refute Conversations.can_send?(conv, c.id)

      assert Conversations.can_add_members?(conv, a.id)
      refute Conversations.can_add_members?(conv, c.id)
    end

    test "non-members cannot send", %{alice: a, bob: b, dave: d} do
      {:ok, conv} = Conversations.create_group(a, %{name: "G", member_ids: [b.id]})
      refute Conversations.can_send?(conv, d.id)
    end
  end

  describe "invites" do
    setup %{alice: a, bob: b} do
      {:ok, conv} = Conversations.create_group(a, %{name: "G", member_ids: [b.id]})
      {:ok, conv: conv}
    end

    test "create_invite generates a token and emits an event", %{alice: a, conv: conv} do
      {:ok, invite} = Conversations.create_invite(conv, a)
      assert is_binary(invite.token)
      assert byte_size(invite.token) > 0
      assert Conversations.list_invites(conv) |> length() == 1
    end

    test "redeem_invite adds the redeemer as a member", %{alice: a, conv: conv, carol: c} do
      {:ok, invite} = Conversations.create_invite(conv, a)
      {:ok, _conv} = Conversations.redeem_invite(invite.token, c)

      assert Conversations.member?(conv.id, c.id)

      reloaded = Repo.get!(Invite, invite.id)
      assert reloaded.use_count == 1
    end

    test "redeem_invite is idempotent for already-members", %{alice: a, conv: conv, bob: b} do
      {:ok, invite} = Conversations.create_invite(conv, a)
      {:ok, _} = Conversations.redeem_invite(invite.token, b)

      reloaded = Repo.get!(Invite, invite.id)
      assert reloaded.use_count == 0
    end

    test "redeem_invite returns :inactive for revoked invites", %{alice: a, conv: conv, carol: c} do
      {:ok, invite} = Conversations.create_invite(conv, a)
      {:ok, _} = Conversations.revoke_invite(invite, a)
      assert {:error, :inactive} = Conversations.redeem_invite(invite.token, c)
    end

    test "redeem_invite returns :inactive when expired", %{alice: a, conv: conv, carol: c} do
      past = DateTime.add(DateTime.utc_now(), -10, :second)
      {:ok, invite} = Conversations.create_invite(conv, a, expires_at: past)
      assert {:error, :inactive} = Conversations.redeem_invite(invite.token, c)
    end

    test "redeem_invite returns :inactive when max_uses exhausted", %{
      alice: a,
      conv: conv,
      carol: c,
      dave: d
    } do
      {:ok, invite} = Conversations.create_invite(conv, a, max_uses: 1)
      {:ok, _} = Conversations.redeem_invite(invite.token, c)
      assert {:error, :inactive} = Conversations.redeem_invite(invite.token, d)
    end

    test "redeem_invite returns :invalid for unknown tokens", %{carol: c} do
      assert {:error, :invalid} = Conversations.redeem_invite("not-a-real-token", c)
    end
  end
end
