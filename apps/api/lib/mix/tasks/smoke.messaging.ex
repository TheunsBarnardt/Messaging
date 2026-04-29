defmodule Mix.Tasks.Smoke.Messaging do
  @moduledoc """
  Phase 3 messaging load smoke test.

      mix smoke.messaging --users 1000 --convs 100 --per-user 10

  Drives `Messaging.Conversations.ConversationServer.send_message/3`
  concurrently and reports throughput + p50/p99 latency. Measures the
  in-process write path — full WebSocket load testing belongs in Phase 14.
  """
  use Mix.Task
  require Logger

  alias Messaging.Accounts.User
  alias Messaging.Conversations
  alias Messaging.Conversations.ConversationServer
  alias Messaging.Repo

  @shortdoc "Phase 3 messaging load smoke test"

  @impl true
  def run(args) do
    Mix.Task.run("app.start")
    Logger.configure(level: :warning)

    {opts, _} =
      OptionParser.parse!(args,
        strict: [users: :integer, per_user: :integer, cleanup: :boolean]
      )

    users_n = opts[:users] || 1_000
    per_user = opts[:per_user] || 10
    cleanup? = Keyword.get(opts, :cleanup, true)

    # Direct (1:1) convs only in Phase 3 — N/2 conversations from N users.
    convs_n = div(users_n, 2)

    IO.puts(
      "Smoke test: #{users_n} users, #{convs_n} 1:1 conversations, #{per_user} messages each"
    )

    {users, convs, user_to_conv} = setup_world(users_n)
    IO.puts("World built. Sending #{users_n * per_user} messages...")

    parent = self()
    started = System.monotonic_time(:millisecond)

    pids =
      for u <- users do
        conv = Map.fetch!(user_to_conv, u)

        spawn_link(fn ->
          latencies = drive(conv, u, per_user)
          send(parent, {:done, latencies})
        end)
      end

    latencies =
      for _ <- 1..length(pids), reduce: [] do
        acc ->
          receive do
            {:done, ls} -> acc ++ ls
          end
      end

    elapsed_ms = System.monotonic_time(:millisecond) - started
    sorted = Enum.sort(latencies)
    n = length(sorted)
    sum = Enum.sum(sorted)

    IO.puts("\n--- Results ---")
    IO.puts("Messages:        #{n}")
    IO.puts("Elapsed:         #{elapsed_ms} ms")
    IO.puts("Throughput:      #{Float.round(n * 1_000 / elapsed_ms, 1)} msg/sec")
    IO.puts("Mean latency:    #{Float.round(sum / n, 2)} ms")
    IO.puts("p50 latency:     #{Enum.at(sorted, div(n, 2))} ms")
    IO.puts("p95 latency:     #{Enum.at(sorted, trunc(n * 0.95))} ms")
    IO.puts("p99 latency:     #{Enum.at(sorted, trunc(n * 0.99))} ms")
    IO.puts("max latency:    #{List.last(sorted)} ms")

    if cleanup?, do: cleanup(users, convs)
    :ok
  end

  defp setup_world(users_n) do
    now = DateTime.utc_now()

    user_attrs =
      for i <- 1..users_n do
        %{
          id: Ecto.UUID.generate(),
          phone_e164: "+1415000#{String.pad_leading(Integer.to_string(i), 4, "0")}",
          inserted_at: now,
          updated_at: now
        }
      end

    # Insert in batches to avoid Postgres parameter limits.
    user_attrs
    |> Enum.chunk_every(500)
    |> Enum.each(&Repo.insert_all(User, &1))

    user_ids = Enum.map(user_attrs, & &1.id)
    pairs = Enum.chunk_every(user_ids, 2)

    {convs, user_to_conv} =
      Enum.reduce(pairs, {[], %{}}, fn [a, b], {convs, mapping} ->
        {:ok, c} = Conversations.get_or_create_direct(a, b)
        {[c | convs], mapping |> Map.put(a, c) |> Map.put(b, c)}
      end)

    {user_ids, Enum.reverse(convs), user_to_conv}
  end

  defp drive(conv, user_id, n) do
    for i <- 1..n do
      t0 = System.monotonic_time(:millisecond)

      {:ok, _} =
        ConversationServer.send_message(conv.id, user_id, %{
          body_plaintext: "msg #{i}",
          content_type: :text,
          client_msg_id: "#{user_id}-#{i}"
        })

      System.monotonic_time(:millisecond) - t0
    end
  end

  defp cleanup(_users, _convs) do
    Repo.delete_all(Messaging.Conversations.MessageInbox)
    Repo.delete_all(Messaging.Conversations.Message)
    Repo.delete_all(Messaging.Conversations.ConversationMember)
    Repo.delete_all(Messaging.Conversations.Conversation)
    Repo.delete_all(User)
    IO.puts("Cleaned up.")
  end
end
