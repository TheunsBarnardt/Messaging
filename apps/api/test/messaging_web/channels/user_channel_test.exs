defmodule MessagingWeb.UserChannelTest do
  use MessagingWeb.ChannelCase, async: false

  alias Messaging.Accounts.User
  alias Messaging.Conversations
  alias Messaging.Conversations.ConversationServer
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
    {:ok, conv} = Conversations.get_or_create_direct(alice.id, bob.id)
    {:ok, alice: alice, bob: bob, conv: conv}
  end

  test "rejects mismatched user id at join", %{alice: a, bob: b} do
    assert {:error, %{reason: "forbidden"}} =
             MessagingWeb.UserSocket
             |> Phoenix.ChannelTest.socket(nil, %{current_user: a})
             |> Phoenix.ChannelTest.subscribe_and_join(
               MessagingWeb.UserChannel,
               "user:" <> b.id
             )
  end

  test "pushes sync:initial on join with conversations and unread counts", %{
    alice: a,
    bob: b,
    conv: conv
  } do
    # Generate two messages so bob has 2 unread
    {:ok, _} =
      ConversationServer.send_message(conv.id, a.id, %{
        body_plaintext: "hi",
        content_type: :text
      })

    {:ok, _} =
      ConversationServer.send_message(conv.id, a.id, %{
        body_plaintext: "again",
        content_type: :text
      })

    {:ok, _, _} =
      MessagingWeb.UserSocket
      |> Phoenix.ChannelTest.socket(nil, %{current_user: b})
      |> Phoenix.ChannelTest.subscribe_and_join(
        MessagingWeb.UserChannel,
        "user:" <> b.id
      )

    assert_push "sync:initial", payload
    assert payload.unread_counts == %{conv.id => 2}
    assert Enum.any?(payload.conversations, &(&1.id == conv.id))
  end

  test "sync:since returns messages with seq > since_seq for a member", %{
    alice: a,
    bob: b,
    conv: conv
  } do
    for i <- 1..5 do
      {:ok, _} =
        ConversationServer.send_message(conv.id, a.id, %{
          body_plaintext: "m#{i}",
          content_type: :text
        })
    end

    {:ok, _, socket} =
      MessagingWeb.UserSocket
      |> Phoenix.ChannelTest.socket(nil, %{current_user: b})
      |> Phoenix.ChannelTest.subscribe_and_join(
        MessagingWeb.UserChannel,
        "user:" <> b.id
      )

    ref =
      Phoenix.ChannelTest.push(socket, "sync:since", %{
        "conversation_id" => conv.id,
        "since_seq" => 2
      })

    assert_reply ref, :ok, %{messages: msgs}
    assert Enum.map(msgs, & &1.seq) == [3, 4, 5]
  end

  test "sync:since rejects non-members", %{alice: a, conv: conv} do
    eve = create_user("+14155552674")

    {:ok, _, socket} =
      MessagingWeb.UserSocket
      |> Phoenix.ChannelTest.socket(nil, %{current_user: eve})
      |> Phoenix.ChannelTest.subscribe_and_join(
        MessagingWeb.UserChannel,
        "user:" <> eve.id
      )

    {:ok, _} =
      ConversationServer.send_message(conv.id, a.id, %{
        body_plaintext: "secret",
        content_type: :text
      })

    ref =
      Phoenix.ChannelTest.push(socket, "sync:since", %{
        "conversation_id" => conv.id,
        "since_seq" => 0
      })

    assert_reply ref, :error, %{reason: "forbidden"}
  end

  test "inbox:new is pushed when a message arrives in another tab/process", %{
    alice: a,
    bob: b,
    conv: conv
  } do
    {:ok, _, _socket} =
      MessagingWeb.UserSocket
      |> Phoenix.ChannelTest.socket(nil, %{current_user: b})
      |> Phoenix.ChannelTest.subscribe_and_join(
        MessagingWeb.UserChannel,
        "user:" <> b.id
      )

    # Discard initial sync push
    assert_push "sync:initial", _

    {:ok, msg} =
      ConversationServer.send_message(conv.id, a.id, %{
        body_plaintext: "hi b",
        content_type: :text
      })

    assert_push "inbox:new", %{conversation_id: conv_id, seq: seq, message_id: id}
    assert conv_id == conv.id
    assert seq == msg.seq
    assert id == msg.id
  end
end
