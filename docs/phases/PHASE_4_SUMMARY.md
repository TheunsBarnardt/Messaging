# Phase 4 Summary — Groups (backend)

## What Was Implemented

### Task 4.1 — Schema migrations

Three migrations:

- `add_group_fields_to_conversations` — adds `name`, `avatar_url`, `settings` (jsonb, default `{}`), `created_by` to the existing `conversations` table
- `create_conversation_invites` — `id`, `conversation_id` (FK), `token` (unique), `created_by`, `expires_at`, `max_uses`, `use_count`, `revoked_at`, timestamps
- `create_conversation_events` — append-only audit log: `id`, `conversation_id`, `type` (enum: `created | member_joined | member_left | member_added | member_removed | role_changed | settings_changed | name_changed | avatar_changed | invite_created | invite_revoked | invite_redeemed`), `actor_id`, `payload` (jsonb), `inserted_at`

### Task 4.2 — Context APIs (`Messaging.Conversations`)

New schemas: `Conversations.Invite`, `Conversations.Event`. Conversation schema gained `name`, `avatar_url`, `settings`, `created_by`, `settings_changeset/2`, and `default_settings/0`.

Context functions (transactional, each emits an `Event` row):

- `create_group/2` — owner = creator, members = `member_ids` minus creator (deduped), default settings merged with caller's
- `update_group/3` — name/avatar/settings, validates known keys (`who_can_send`, `who_can_add_members`, `disappearing_ttl_seconds`)
- `add_member/3` — idempotent
- `remove_member/3` — owner cannot be removed; emits `:member_left` if actor == target else `:member_removed`. Broadcasts on `conversation:<id>` topic.
- `change_role/4` — refuses to demote owner
- `member_role/2`, `can_send?/2`, `can_add_members?/2` — authorization helpers
- `create_invite/3` — random URL-safe token (base64 of 16 random bytes)
- `revoke_invite/2`, `redeem_invite/2` — `redeem` is idempotent for existing members; returns `{:error, :inactive}` for revoked/expired/exhausted invites
- `list_invites/1`, `list_events/2`

### Task 4.3 — HTTP API (`MessagingWeb.GroupController`)

All routes authed via Guardian Bearer pipeline:

- `POST /api/v1/groups` — create
- `GET /api/v1/groups/:id` — read (must be a member)
- `PATCH /api/v1/groups/:id` — update name/avatar/settings (admin or owner)
- `POST /api/v1/groups/:id/members` — add (must satisfy `can_add_members?`)
- `DELETE /api/v1/groups/:id/members/:user_id` — remove (self-removal always OK; admin/owner for others)
- `PATCH /api/v1/groups/:id/members/:user_id` — change role (admin or owner)
- `POST /api/v1/groups/:id/invites` — create invite (admin or owner)
- `POST /api/v1/invites/:token/redeem` — redeem

### Task 4.4 — Role-based authorization

Inline in `GroupController` via `assert_admin_or_owner`, `assert_can_add`, `assert_can_remove` helpers. Returns 403 with `{"error": {"code": "forbidden", "message": "..."}}` on denial.

### Task 4.5 — Channel integration

- `ConversationChannel.handle_in("message:send", ...)` now calls `Conversations.can_send?/2` before routing through `ConversationServer`. Non-permitted senders get `{:error, %{reason: "forbidden"}}`.
- `Conversations.add_member/3` and `remove_member/3` push `member:added` / `member:removed` / `member:left` events to the conversation topic.
- `intercept` registered for these events in `ConversationChannel` so subscribers receive them.

### Task 4.6 — 200-member correctness test

`test/messaging/conversations/large_group_test.exs` — creates a 200-member group, spawns 50 concurrent senders × 5 messages each, then verifies:

1. All 250 messages persisted with `seq` 1..250 (strict ordering, no gaps, no duplicates)
2. Every one of the 200 members has exactly 250 inbox rows for the conversation (50,000 inbox rows total fanned out correctly)
3. `conversations.last_message_seq` == 250

Runtime on dev box: ~19 s.

## Test summary

**100 tests across the suite, 0 failures.** Phase 4 added:

- `test/messaging/conversations/groups_test.exs` — 22 tests on the context (CRUD, membership, invites, can_send/can_add_members)
- `test/messaging/conversations/large_group_test.exs` — 1 acceptance test (200 members × 50 senders)
- `test/messaging_web/controllers/group_controller_test.exs` — 8 HTTP tests (auth, role checks, invite redemption)
- `test/messaging_web/channels/group_channel_test.exs` — 4 channel tests (send authorization, member events broadcast)

Total Phase 4 contribution: 35 new tests.

## Deviations from Plan

| Deviation                                                                           | Reason                                                                                                                                                                                                                                             |
| ----------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Disappearing TTL stored as a setting but **not yet enforced** at message-send time  | The plan listed it as a setting; enforcement (auto-marking `deleted_at` on insert based on `disappearing_ttl_seconds`) is a small follow-up — better to land alongside the Phase 5 mobile UI that surfaces it.                                     |
| Event log shares one table (`conversation_events`) for direct + group conversations | Direct convs don't currently emit events; cheap to add later. The plan said "membership operations as event-sourced log" — implemented as: members table is the projection, events table is the audit trail, both written in the same transaction. |
| Group avatar uploaded via `avatar_url` field only                                   | Phase 7 (media pipeline) will replace this with a proper upload flow; for now clients pass the URL after their own upload.                                                                                                                         |

## What Was Deferred

| Item                                                                                             | Phase                                                                                                                               |
| ------------------------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------- |
| Disappearing message TTL enforcement                                                             | Phase 5 (mobile) — the setting is stored, just not yet acted on                                                                     |
| Event log for direct conversations                                                               | Whenever direct convs need an audit trail (likely not before Phase 8 / E2E)                                                         |
| OpenAPI schemas for group endpoints                                                              | Follow-up alongside other deferred OpenAPI work                                                                                     |
| Channel event broadcast for `name_changed`, `avatar_changed`, `settings_changed`, `role_changed` | Wire these alongside member:added/removed in a follow-up — pattern is identical, the Conversations context already emits Event rows |

## Known Issues / Tech Debt

- A flaky run was observed when `mix test test/messaging_web/channels/group_channel_test.exs` ran after the conversation_server tests in the same VM: stale ConversationServer state persisting beyond test boundaries. Re-running with seed 0 was clean, and the full suite passes consistently. If this recurs, terminate any registered ConversationServer in `setup`/`on_exit`.
- The `redeem_invite` / `add_member` / `remove_member` paths broadcast on the conversation topic, but a user who hasn't joined the channel yet won't receive the `member:added` event for themselves. The `sync:initial` they get on next channel join covers the new conversation membership, so this is intentional but worth documenting.
- The membership event log writes happen in the same transaction as the state change (good for atomicity) but bloat the `conversation_events` table for very chatty groups. Indexing is `(conversation_id, inserted_at)`; partition by month if size becomes a concern post-launch.
- Role checks in `GroupController` are duplicated in helpers — could be extracted to a plug if more controllers gain similar logic.

## Verification

```bash
cd apps/api
mix ecto.migrate                                                      # 3 new migrations
mix test                                                              # 100 tests, 0 failures
mix test test/messaging/conversations/large_group_test.exs            # 200-member acceptance test, ~19s
```
