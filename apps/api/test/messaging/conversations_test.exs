defmodule Messaging.ConversationsTest do
  use Messaging.DataCase, async: false

  alias Messaging.Accounts.User
  alias Messaging.Conversations
  alias Messaging.Conversations.{Conversation, ConversationMember, Message, MessageInbox}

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
    {:ok, alice: alice, bob: bob, carol: carol}
  end

  describe "direct_id/2" do
    test "is symmetric in arguments", %{alice: a, bob: b} do
      assert Conversations.direct_id(a.id, b.id) == Conversations.direct_id(b.id, a.id)
    end

    test "is stable", %{alice: a, bob: b} do
      first = Conversations.direct_id(a.id, b.id)
      second = Conversations.direct_id(a.id, b.id)
      assert first == second
    end

    test "differs for different pairs", %{alice: a, bob: b, carol: c} do
      refute Conversations.direct_id(a.id, b.id) == Conversations.direct_id(a.id, c.id)
    end
  end

  describe "get_or_create_direct/2" do
    test "creates a direct conversation with two members", %{alice: a, bob: b} do
      {:ok, conv} = Conversations.get_or_create_direct(a.id, b.id)
      assert conv.type == :direct
      assert conv.id == Conversations.direct_id(a.id, b.id)

      members = Conversations.list_members(conv.id)
      assert Enum.map(members, & &1.user_id) |> Enum.sort() == Enum.sort([a.id, b.id])
    end

    test "is idempotent — second call returns the same conversation", %{alice: a, bob: b} do
      {:ok, c1} = Conversations.get_or_create_direct(a.id, b.id)
      {:ok, c2} = Conversations.get_or_create_direct(a.id, b.id)
      assert c1.id == c2.id
      assert Repo.aggregate(Conversation, :count) == 1
      assert Repo.aggregate(ConversationMember, :count) == 2
    end

    test "rejects same-user pairs", %{alice: a} do
      assert {:error, :same_user} = Conversations.get_or_create_direct(a.id, a.id)
    end
  end

  describe "next_seq/1 and insert_message/4" do
    setup %{alice: a, bob: b} do
      {:ok, conv} = Conversations.get_or_create_direct(a.id, b.id)
      {:ok, conv: conv}
    end

    test "next_seq is monotonic", %{conv: conv} do
      seqs = for _ <- 1..5, do: Conversations.next_seq(conv.id)
      assert seqs == [1, 2, 3, 4, 5]
    end

    test "insert_message persists message and creates inbox rows for both members", %{
      alice: a,
      bob: b,
      conv: conv
    } do
      seq = Conversations.next_seq(conv.id)

      {:ok, msg} =
        Conversations.insert_message(conv.id, a.id, seq, %{
          body_plaintext: "hello",
          content_type: :text
        })

      assert msg.seq == 1
      assert msg.sender_id == a.id

      inbox =
        Repo.all(from(i in MessageInbox, where: i.message_id == ^msg.id))
        |> Enum.map(& &1.user_id)
        |> Enum.sort()

      assert inbox == Enum.sort([a.id, b.id])

      # last_message_at should be bumped on the conversation
      reloaded = Conversations.get(conv.id)
      assert reloaded.last_message_at != nil
    end
  end

  describe "list_for_user/2 ordering" do
    test "orders by last_message_at desc", %{alice: a, bob: b, carol: c} do
      {:ok, ab} = Conversations.get_or_create_direct(a.id, b.id)
      {:ok, ac} = Conversations.get_or_create_direct(a.id, c.id)

      seq1 = Conversations.next_seq(ab.id)

      {:ok, _} =
        Conversations.insert_message(ab.id, a.id, seq1, %{
          body_plaintext: "hi b",
          content_type: :text
        })

      Process.sleep(10)
      seq2 = Conversations.next_seq(ac.id)

      {:ok, _} =
        Conversations.insert_message(ac.id, a.id, seq2, %{
          body_plaintext: "hi c",
          content_type: :text
        })

      [first, second] = Conversations.list_for_user(a.id)
      assert first.id == ac.id
      assert second.id == ab.id
    end
  end

  describe "mark_read/3 and unread_counts/1" do
    setup %{alice: a, bob: b} do
      {:ok, conv} = Conversations.get_or_create_direct(a.id, b.id)

      seqs =
        for i <- 1..3 do
          seq = Conversations.next_seq(conv.id)

          {:ok, _} =
            Conversations.insert_message(conv.id, a.id, seq, %{
              body_plaintext: "msg #{i}",
              content_type: :text
            })

          seq
        end

      {:ok, conv: conv, seqs: seqs}
    end

    test "unread_counts reflects all unread inbox rows for the user", %{bob: b, conv: conv} do
      counts = Conversations.unread_counts(b.id)
      assert counts == %{conv.id => 3}
    end

    test "mark_read updates last_read_seq and stamps inbox.read_at", %{bob: b, conv: conv} do
      :ok = Conversations.mark_read(b.id, conv.id, 2)

      member = Repo.get_by!(ConversationMember, conversation_id: conv.id, user_id: b.id)
      assert member.last_read_seq == 2

      counts = Conversations.unread_counts(b.id)
      assert counts == %{conv.id => 1}
    end

    test "mark_read does not move backwards", %{bob: b, conv: conv} do
      :ok = Conversations.mark_read(b.id, conv.id, 3)
      :ok = Conversations.mark_read(b.id, conv.id, 1)

      member = Repo.get_by!(ConversationMember, conversation_id: conv.id, user_id: b.id)
      assert member.last_read_seq == 3
    end
  end

  describe "messages_since/3" do
    test "returns messages with seq > since_seq", %{alice: a, bob: b} do
      {:ok, conv} = Conversations.get_or_create_direct(a.id, b.id)

      for i <- 1..5 do
        seq = Conversations.next_seq(conv.id)

        {:ok, _} =
          Conversations.insert_message(conv.id, a.id, seq, %{
            body_plaintext: "msg #{i}",
            content_type: :text
          })
      end

      results = Conversations.messages_since(conv.id, 2)
      assert Enum.map(results, & &1.seq) == [3, 4, 5]
    end
  end

  describe "find_existing_by_client_id/3" do
    test "returns the prior message for a duplicate client_msg_id", %{alice: a, bob: b} do
      {:ok, conv} = Conversations.get_or_create_direct(a.id, b.id)
      seq = Conversations.next_seq(conv.id)

      {:ok, msg} =
        Conversations.insert_message(conv.id, a.id, seq, %{
          body_plaintext: "hi",
          content_type: :text,
          client_msg_id: "abc-123"
        })

      assert %Message{id: id} =
               Conversations.find_existing_by_client_id(conv.id, a.id, "abc-123")

      assert id == msg.id
    end

    test "returns nil for unknown client_msg_id", %{alice: a, bob: b} do
      {:ok, conv} = Conversations.get_or_create_direct(a.id, b.id)
      assert nil == Conversations.find_existing_by_client_id(conv.id, a.id, "never-sent")
    end

    test "returns nil for nil client_msg_id", %{alice: a, bob: b} do
      {:ok, conv} = Conversations.get_or_create_direct(a.id, b.id)
      assert nil == Conversations.find_existing_by_client_id(conv.id, a.id, nil)
    end
  end
end
