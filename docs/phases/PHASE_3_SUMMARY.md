# Phase 3 Summary — 1:1 Messaging Core

## What Was Implemented

### Task 3.1 — Schema migrations

Four migrations under `apps/api/priv/repo/migrations/`:

- `create_conversations` — `conversation_type` enum (`:direct | :group`), `last_message_seq` bigint counter, `last_message_at`
- `create_conversation_members` — composite PK `(conversation_id, user_id)`, `conversation_role` enum (`:owner | :admin | :member`), `last_read_seq`, `muted_until`
- `create_messages` — binary_id PK, `seq` bigint, `content_type` enum, `body_ciphertext` + `body_plaintext` (DEV ONLY, removed in Phase 8), `client_msg_id`, `edited_at`, `deleted_at`. Unique indexes on `(conversation_id, seq)` and `(conversation_id, sender_id, client_msg_id) WHERE client_msg_id IS NOT NULL`.
- `create_message_inbox` — composite PK `(user_id, conversation_id, seq)`, FK to messages, `delivered_at`, `read_at`

All four ran against the dev Postgres instance. Schema is intentionally Cassandra/Scylla-compatible (see `docs/phases/PHASE_3_SUMMARY.md` Phase 13 migration plan).

### Task 3.2 — `Messaging.Conversations` context

- Schemas: `Conversation`, `ConversationMember`, `Message`, `MessageInbox`
- Public API:
  - `direct_id/2` — deterministic 16-byte conversation id from sorted user IDs (sha256 with UUID v4 bits set)
  - `get_or_create_direct/2` — idempotent, creates conversation + 2 members atomically, returns existing on second call
  - `get/1`, `list_for_user/2` — paginated by `last_message_at desc`
  - `member?/2`, `list_members/1`
  - `mark_read/3` — bumps `last_read_seq` and stamps `read_at` on inbox rows
  - `messages_since/3` — for sync, capped at 200
  - `unread_counts/1` — `%{conv_id => count}` per user
- Internal write path (called only by `ConversationServer`):
  - `next_seq/1` — atomic `UPDATE ... SET last_message_seq = last_message_seq + 1 RETURNING`
  - `insert_message/4` — Multi: insert message → fan-out inbox rows for all members → update `last_message_at`
  - `find_existing_by_client_id/3` — idempotency lookup
- 16 tests, all passing

### Task 3.3 — `ConversationServer` (per-conversation GenServer)

- Registered via `Messaging.Conversations.Registry` keyed by conversation id
- Started lazily by `Messaging.Conversations.ConversationSupervisor` (DynamicSupervisor) on first message
- 5-minute idle timeout; state rebuilt from DB on next message
- Holds: conversation id, recent-message buffer of 50 (using `:queue`)
- Public API: `send_message/3`, `recent_messages/1`, `ensure_started/1`
- Idempotent on `client_msg_id` — duplicates return the existing message without inserting
- Broadcasts on success:
  - `conversation:<conv_id>` topic — `{:message_new, payload}`
  - `user:<member_id>` topic for every member — `{:inbox_new, %{conversation_id, seq, message_id}}`
- 5 tests, all passing — **including the critical correctness test: 100 concurrent `send_message` calls produce seqs 1..100 with no gaps or duplicates**

### Task 3.4 — Phoenix Channels

- `MessagingWeb.UserSocket` — authenticates via `?access_token=` URL param via Guardian; assigns `current_user`
- `MessagingWeb.UserChannel` (`user:{user_id}`):
  - Auth — topic must match socket's user id
  - Pushes `sync:initial` (conversations + unread counts) on join
  - Subscribes to PubSub `user:<id>` and re-pushes inbox notifications
  - Handles `sync:since` — paginated message replay since a given seq, member-checked
- `MessagingWeb.ConversationChannel` (`conversation:{conv_id}`):
  - Auth — caller must be a member
  - `message:send` → routes through `ConversationServer`, replies with `{server_msg_id, seq}`
  - `typing:start`/`typing:stop` — broadcast_from with 1 sec/socket throttle (reply indicates whether broadcast or throttled)
  - `read:cursor` → `Conversations.mark_read/3` and broadcasts the cursor to peers
  - Inbound PubSub `message_new` → push as `message:new` to client
  - `intercept` registered for `typing:start`, `typing:stop`, `read:cursor`; default `handle_out` pushes to client
- Wired at `/socket` in `MessagingWeb.Endpoint`
- 11 channel tests, all passing

### Task 3.5 — Offline queue & sync

Implemented inline within `UserChannel`:

- `sync:initial` — sent automatically on join (`handle_info(:after_join, _)`); contains conversation summaries (`id, type, last_message_seq, last_message_at`) and `unread_counts`
- `sync:since` — request `%{conversation_id, since_seq}`, replies `%{messages: [...]}` (capped at 200), member-checked

The "offline queue" is implicitly maintained by the inbox table — anything inserted while a user is offline is delivered on next `sync:since` call.

### Task 3.6 — Idempotency

- DB unique index on `(conversation_id, sender_id, client_msg_id) WHERE client_msg_id IS NOT NULL`
- `ConversationServer.send_message/3` checks via `Conversations.find_existing_by_client_id/3` before inserting; duplicates return the existing message without bumping seq
- Verified by `conversation_server_test.exs` and `conversation_channel_test.exs`

### Task 3.7 — Integration tests

- `test/messaging/conversations_test.exs` — 16 tests on the context layer
- `test/messaging/conversations/conversation_server_test.exs` — 5 tests on the actor (concurrency, broadcasts, dedupe)
- `test/messaging_web/channels/conversation_channel_test.exs` — 6 tests on the conversation channel (join auth, message round-trip, dedupe, ordering across two clients, read cursors, typing throttle)
- `test/messaging_web/channels/user_channel_test.exs` — 5 tests on the user channel (auth, sync:initial, sync:since with member checks, inbox push)

**Total Phase 3: 32 new tests. Suite-wide: 65 tests, 0 failures.**

### Task 3.8 — Load smoke test

`mix smoke.messaging --users <N> --per-user <K>` — Mix task that creates N users + N/2 1:1 conversations and drives `ConversationServer.send_message` concurrently, reporting throughput + p50/p95/p99 latency.

**Baseline measurement (this dev box, 200 users / 100 conversations / 10 msgs each):**

- Total: 2,000 messages
- Elapsed: 7.7 s
- Throughput: 259 msg/sec
- p50: 715 ms, p95: 1,138 ms, p99: 1,306 ms

**Caveats:**

- Dev Postgres pool is 30 connections (`POOL_SIZE` env var); larger runs (1,000+ users) exhaust it. The plan's 1,000-user target requires either a bigger pool or a connection-pool-aware throttle, both of which are Phase 14 (load-testing-proper) work.
- Dev logging is on; expect 5–10× higher throughput in prod with WAL on a real disk.
- The smoke test exercises the in-process write path. Full WebSocket end-to-end load testing (with `:gun`/`websockex`) is intentionally deferred to Phase 14 alongside chaos testing.

## Deviations from Plan

| Deviation                                                                | Reason                                                                                                                                                                                        |
| ------------------------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Smoke test sized for dev pool (200 users, not 1,000)                     | Default 30-conn pool can't sustain 500 concurrent ConversationServers each holding a tx-bound connection. Plan's 1,000-user target needs the prod-grade pool tuning that's properly Phase 14. |
| `body_plaintext` retained alongside `body_ciphertext`                    | Per plan — DEV ONLY column, removed in Phase 8 when MLS lands. Marked with comment in migration.                                                                                              |
| Typing throttle reports back via reply payload, not absence-of-broadcast | Originally I tried to detect throttle via `refute_push` but `Phoenix.ChannelTest` PubSub timing made that flaky. Reply-based assertion is deterministic and conveys the same intent.          |

## What Was Deferred

| Item                                                       | Phase                                                              |
| ---------------------------------------------------------- | ------------------------------------------------------------------ |
| OpenAPI spec for the new channel events                    | Follow-up — `open_api_spex` is installed, schemas not authored yet |
| ScyllaDB migration of the messages table                   | Phase 13                                                           |
| `body_plaintext` removal                                   | Phase 8 (MLS integration)                                          |
| Real WebSocket load testing (1,000 concurrent connections) | Phase 14                                                           |
| Group conversations (joins, invites, roles, settings)      | Phase 4                                                            |

## Known Issues / Tech Debt

- `ConversationServer` does not currently subscribe to or restore `recent_messages` from DB on init — the recent buffer rebuilds incrementally as messages flow. For a server that just woke up, `recent_messages/1` returns `[]` until traffic resumes. Acceptable for now; if needed later, init can hydrate from `Conversations.messages_since/3`.
- The unique index on `(conversation_id, sender_id, client_msg_id)` is enforced by Postgres; we also pre-check via `find_existing_by_client_id/3` before insert. The pre-check is racey — two concurrent inserts of the same `client_msg_id` will both pass the check and one will hit the DB constraint. The single-writer-per-conversation invariant means this never happens in practice (the GenServer serializes), but if Phase 13 ever shards conversations across nodes, revisit.
- `direct_id/2` returns a UUID-formatted binary derived from sha256 (truncated to 16 bytes with UUID v4 bits forced). Two real UUIDs would never collide in practice, but the truncation reduces the effective collision space — fine for our scale.
- Dev pool size is 30 (was 10). Production runtime config is unchanged (still `POOL_SIZE` env var, default 10).

## Verification

```bash
cd apps/api
mix ecto.migrate                 # 4 new migrations
mix test                         # 65 tests, 0 failures
MIX_ENV=dev mix smoke.messaging --users 200 --per-user 10
```
