defmodule Messaging.Conversations.ConversationServerTest do
  use Messaging.DataCase, async: false

  alias Messaging.Accounts.User
  alias Messaging.Conversations
  alias Messaging.Conversations.{ConversationServer, Message}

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

    on_exit(fn ->
      case Registry.lookup(Messaging.Conversations.Registry, conv.id) do
        [{pid, _}] -> Process.exit(pid, :normal)
        _ -> :ok
      end
    end)

    {:ok, alice: alice, bob: bob, conv: conv}
  end

  test "assigns monotonic seqs to a single sender", %{alice: alice, conv: conv} do
    msgs =
      for i <- 1..5 do
        {:ok, m} =
          ConversationServer.send_message(conv.id, alice.id, %{
            body_plaintext: "msg #{i}",
            content_type: :text
          })

        m
      end

    assert Enum.map(msgs, & &1.seq) == [1, 2, 3, 4, 5]
  end

  test "100 concurrent sends produce seqs 1..100 with no gaps or duplicates", %{
    alice: alice,
    conv: conv
  } do
    parent = self()

    pids =
      for i <- 1..100 do
        spawn_link(fn ->
          # Each test process needs to share the parent's SQL sandbox conn.
          Ecto.Adapters.SQL.Sandbox.allow(Messaging.Repo, parent, self())

          {:ok, m} =
            ConversationServer.send_message(conv.id, alice.id, %{
              body_plaintext: "msg #{i}",
              content_type: :text
            })

          send(parent, {:done, m.seq})
        end)
      end

    seqs = collect(length(pids), [])
    assert Enum.sort(seqs) == Enum.to_list(1..100)
    assert Enum.uniq(seqs) == seqs

    persisted = Repo.all(from m in Message, where: m.conversation_id == ^conv.id, order_by: m.seq)
    assert Enum.map(persisted, & &1.seq) == Enum.to_list(1..100)
  end

  defp collect(0, acc), do: acc

  defp collect(n, acc) do
    receive do
      {:done, seq} -> collect(n - 1, [seq | acc])
    after
      30_000 -> flunk("did not receive #{n} more sends within 30s")
    end
  end

  test "broadcasts message:new on conversation topic", %{alice: alice, conv: conv} do
    Phoenix.PubSub.subscribe(Messaging.PubSub, "conversation:" <> conv.id)

    {:ok, msg} =
      ConversationServer.send_message(conv.id, alice.id, %{
        body_plaintext: "hello",
        content_type: :text
      })

    assert_receive {:message_new, payload}, 1_000
    assert payload.id == msg.id
    assert payload.seq == msg.seq
  end

  test "broadcasts inbox:new on each member's user topic", %{alice: alice, bob: bob, conv: conv} do
    Phoenix.PubSub.subscribe(Messaging.PubSub, "user:" <> bob.id)
    Phoenix.PubSub.subscribe(Messaging.PubSub, "user:" <> alice.id)

    {:ok, msg} =
      ConversationServer.send_message(conv.id, alice.id, %{
        body_plaintext: "hi",
        content_type: :text
      })

    # Both members receive the inbox notification (sender included so sender's
    # other devices stay in sync).
    assert_receive {:inbox_new, %{seq: seq, conversation_id: cid}}, 1_000
    assert seq == msg.seq
    assert cid == conv.id

    assert_receive {:inbox_new, _}, 1_000
  end

  test "duplicate client_msg_id returns existing message without inserting again", %{
    alice: alice,
    conv: conv
  } do
    {:ok, first} =
      ConversationServer.send_message(conv.id, alice.id, %{
        body_plaintext: "hi",
        content_type: :text,
        client_msg_id: "dedup-1"
      })

    {:ok, second} =
      ConversationServer.send_message(conv.id, alice.id, %{
        body_plaintext: "hi (resent)",
        content_type: :text,
        client_msg_id: "dedup-1"
      })

    assert first.id == second.id
    assert Repo.aggregate(Message, :count) == 1
  end
end
