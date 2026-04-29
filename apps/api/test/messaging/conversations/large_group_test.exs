defmodule Messaging.Conversations.LargeGroupTest do
  @moduledoc """
  Phase 4 acceptance: 200-member group, 50 concurrent senders, no message
  loss, ordered correctly.

  This exercises the per-conversation single-writer invariant under realistic
  group fan-out — 50 senders concurrently calling `ConversationServer.send_message`
  while the same actor fans out 50 inbox rows per message (50 * 200 = 10k inbox
  rows), all serialized through one GenServer.
  """
  use Messaging.DataCase, async: false

  alias Messaging.Accounts.User
  alias Messaging.Conversations
  alias Messaging.Conversations.{ConversationServer, Message, MessageInbox}

  @members 200
  @senders 50
  @msgs_per_sender 5

  test "200-member group: #{@senders} concurrent senders sending #{@msgs_per_sender} each" do
    parent = self()

    {creator, member_ids} = make_users(@members)

    {:ok, conv} =
      Conversations.create_group(creator, %{
        name: "Big group",
        member_ids: member_ids
      })

    # First @senders members are the senders.
    senders = Enum.take([creator.id | member_ids], @senders)
    expected_total = @senders * @msgs_per_sender

    pids =
      for s_id <- senders do
        spawn_link(fn ->
          Ecto.Adapters.SQL.Sandbox.allow(Messaging.Repo, parent, self())

          for i <- 1..@msgs_per_sender do
            {:ok, _msg} =
              ConversationServer.send_message(conv.id, s_id, %{
                body_plaintext: "msg #{i}",
                content_type: :text,
                client_msg_id: "#{s_id}-#{i}"
              })
          end

          send(parent, :done)
        end)
      end

    for _ <- pids do
      receive do
        :done -> :ok
      after
        60_000 -> flunk("did not see all senders complete")
      end
    end

    # 1. All messages persisted with strict seqs 1..N
    msgs =
      Repo.all(from m in Message, where: m.conversation_id == ^conv.id, order_by: m.seq)

    assert length(msgs) == expected_total
    assert Enum.map(msgs, & &1.seq) == Enum.to_list(1..expected_total)

    # 2. Every member has exactly N inbox rows for this conversation
    counts_by_user =
      Repo.all(
        from i in MessageInbox,
          where: i.conversation_id == ^conv.id,
          group_by: i.user_id,
          select: {i.user_id, count(i.message_id)}
      )
      |> Map.new()

    member_user_ids = [creator.id | member_ids]
    assert map_size(counts_by_user) == @members

    Enum.each(member_user_ids, fn uid ->
      assert Map.get(counts_by_user, uid) == expected_total,
             "user #{uid} expected #{expected_total} inbox rows, got #{Map.get(counts_by_user, uid)}"
    end)

    # 3. Conversation last_message_seq == expected_total
    reloaded = Conversations.get(conv.id)
    assert reloaded.last_message_seq == expected_total
  end

  defp make_users(n) do
    now = DateTime.utc_now()

    attrs =
      for i <- 1..n do
        %{
          id: Ecto.UUID.generate(),
          phone_e164: "+1415099#{String.pad_leading(Integer.to_string(i), 4, "0")}",
          inserted_at: now,
          updated_at: now
        }
      end

    {_, _} = Repo.insert_all(User, attrs)
    [creator | rest] = Enum.map(attrs, & &1.id)
    creator_user = Repo.get!(User, creator)
    {creator_user, rest}
  end
end
