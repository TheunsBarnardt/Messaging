defmodule MessagingWeb.GroupChannelTest do
  use MessagingWeb.ChannelCase, async: false

  alias Messaging.Accounts.User
  alias Messaging.Conversations
  alias Messaging.Repo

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

    {:ok, conv} =
      Conversations.create_group(alice, %{
        name: "Restricted",
        member_ids: [bob.id, carol.id],
        settings: %{"who_can_send" => "admins"}
      })

    {:ok, alice: alice, bob: bob, carol: carol, conv: conv}
  end

  defp join_conv(user, conv_id) do
    MessagingWeb.UserSocket
    |> Phoenix.ChannelTest.socket(nil, %{current_user: user})
    |> Phoenix.ChannelTest.subscribe_and_join(
      MessagingWeb.ConversationChannel,
      "conversation:" <> conv_id
    )
  end

  test "non-admin in admins-only group cannot send", %{bob: bob, conv: conv} do
    {:ok, _, sock} = join_conv(bob, conv.id)
    ref = Phoenix.ChannelTest.push(sock, "message:send", %{"body" => "hi"})
    assert_reply ref, :error, %{reason: "forbidden"}
  end

  test "owner can send in admins-only group", %{alice: alice, conv: conv} do
    {:ok, _, sock} = join_conv(alice, conv.id)
    ref = Phoenix.ChannelTest.push(sock, "message:send", %{"body" => "hi"})
    assert_reply ref, :ok, %{seq: 1}
  end

  test "promoted admin can send", %{alice: alice, bob: bob, conv: conv} do
    {:ok, _} = Conversations.change_role(conv, alice, bob.id, :admin)
    {:ok, _, sock} = join_conv(bob, conv.id)
    ref = Phoenix.ChannelTest.push(sock, "message:send", %{"body" => "hi"})
    assert_reply ref, :ok, %{seq: 1}
  end

  test "member events are pushed to subscribers when add/remove happen", %{
    alice: alice,
    conv: conv
  } do
    new_user = create_user("+14155559999")
    {:ok, _, _sock} = join_conv(alice, conv.id)

    {:ok, _} = Conversations.add_member(conv, alice, new_user.id)
    assert_push "member:added", %{user_id: id}
    assert id == new_user.id

    :ok = Conversations.remove_member(conv, alice, new_user.id)
    assert_push "member:removed", %{user_id: id2}
    assert id2 == new_user.id
  end
end
