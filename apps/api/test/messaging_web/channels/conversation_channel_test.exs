defmodule MessagingWeb.ConversationChannelTest do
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
    {:ok, conv} = Conversations.get_or_create_direct(alice.id, bob.id)

    {:ok, _, alice_socket} =
      MessagingWeb.UserSocket
      |> Phoenix.ChannelTest.socket(nil, %{current_user: alice})
      |> Phoenix.ChannelTest.subscribe_and_join(
        MessagingWeb.ConversationChannel,
        "conversation:" <> conv.id
      )

    {:ok, _, bob_socket} =
      MessagingWeb.UserSocket
      |> Phoenix.ChannelTest.socket(nil, %{current_user: bob})
      |> Phoenix.ChannelTest.subscribe_and_join(
        MessagingWeb.ConversationChannel,
        "conversation:" <> conv.id
      )

    {:ok, alice: alice, bob: bob, conv: conv, alice_socket: alice_socket, bob_socket: bob_socket}
  end

  test "non-member is rejected at join", %{conv: conv} do
    eve = create_user("+14155552674")

    assert {:error, %{reason: "forbidden"}} =
             MessagingWeb.UserSocket
             |> Phoenix.ChannelTest.socket(nil, %{current_user: eve})
             |> Phoenix.ChannelTest.subscribe_and_join(
               MessagingWeb.ConversationChannel,
               "conversation:" <> conv.id
             )
  end

  test "message:send broadcasts message:new to all members", %{
    alice_socket: alice_socket
  } do
    ref = Phoenix.ChannelTest.push(alice_socket, "message:send", %{"body" => "hello"})

    assert_reply ref, :ok, %{server_msg_id: _id, seq: 1}

    # Both subscribed sockets receive it
    assert_push "message:new", %{seq: 1, body_plaintext: "hello"}
    assert_push "message:new", %{seq: 1, body_plaintext: "hello"}
  end

  test "duplicate client_msg_id replies with the existing message", %{alice_socket: alice} do
    ref1 =
      Phoenix.ChannelTest.push(alice, "message:send", %{"body" => "hi", "client_msg_id" => "x"})

    assert_reply ref1, :ok, %{seq: seq1, server_msg_id: id1}

    ref2 =
      Phoenix.ChannelTest.push(alice, "message:send", %{"body" => "hi", "client_msg_id" => "x"})

    assert_reply ref2, :ok, %{seq: ^seq1, server_msg_id: ^id1}
  end

  test "two clients can converse with strict ordering", %{
    alice_socket: alice,
    bob_socket: bob
  } do
    refa = Phoenix.ChannelTest.push(alice, "message:send", %{"body" => "a1"})
    assert_reply refa, :ok, %{seq: 1}
    refb = Phoenix.ChannelTest.push(bob, "message:send", %{"body" => "b1"})
    assert_reply refb, :ok, %{seq: 2}
    refa2 = Phoenix.ChannelTest.push(alice, "message:send", %{"body" => "a2"})
    assert_reply refa2, :ok, %{seq: 3}

    # Each socket sees three message:new pushes
    for _ <- 1..3, do: assert_push("message:new", %{})
    for _ <- 1..3, do: assert_push("message:new", %{})
  end

  test "read:cursor updates the cursor and broadcasts to peers", %{
    alice_socket: alice,
    bob_socket: bob,
    bob: bob_user,
    conv: conv
  } do
    # Send so there's a real seq to read
    ref = Phoenix.ChannelTest.push(alice, "message:send", %{"body" => "hi"})
    assert_reply ref, :ok, %{seq: seq}

    ref2 = Phoenix.ChannelTest.push(bob, "read:cursor", %{"seq" => seq})
    assert_reply ref2, :ok

    # Alice sees bob's read cursor
    assert_push "read:cursor", %{user_id: id, seq: ^seq}
    assert id == bob_user.id

    # Persisted: bob's last_read_seq should be 1
    member =
      Repo.get_by!(Messaging.Conversations.ConversationMember,
        conversation_id: conv.id,
        user_id: bob_user.id
      )

    assert member.last_read_seq == seq
  end

  test "typing:start is broadcast on first call and throttled on second", %{
    alice_socket: alice
  } do
    ref1 = Phoenix.ChannelTest.push(alice, "typing:start", %{})
    assert_reply ref1, :ok, %{broadcast: true}

    ref2 = Phoenix.ChannelTest.push(alice, "typing:start", %{})
    assert_reply ref2, :ok, %{broadcast: false, throttled: true}
  end

  test "message:send accepts body_ciphertext (base64) and round-trips it", %{
    alice_socket: alice
  } do
    raw = <<1, 2, 3, 4, 5, 6, 7, 8, 9, 10>>
    b64 = Base.encode64(raw, padding: false)

    ref =
      Phoenix.ChannelTest.push(alice, "message:send", %{
        "body_ciphertext" => b64,
        "client_msg_id" => "ct-1"
      })

    assert_reply ref, :ok, %{seq: 1}
    assert_push "message:new", payload
    assert payload.body_ciphertext == b64
    assert payload.body_plaintext == nil
  end

  test "rejects malformed body_ciphertext", %{alice_socket: alice} do
    ref =
      Phoenix.ChannelTest.push(alice, "message:send", %{
        "body_ciphertext" => "not!!!base64!!!",
        "client_msg_id" => "bad-ct"
      })

    assert_reply ref, :error, %{reason: "invalid_ciphertext"}
  end
end
