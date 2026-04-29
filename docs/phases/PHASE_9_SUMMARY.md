# Phase 9 Summary — Push Notifications

## What Was Implemented

End-to-end push pipeline: device tokens registered server-side, automatic
fan-out from `ConversationServer.broadcast/2` to every member except the
sender, adapter-pluggable dispatch (Console/APNs/FCM), client-side
permission flow + token upload + foreground/background handlers.

Push payloads carry only `conversation_id`, `message_id`, `seq`,
`sender_id` — never message content (we don't have plaintext server-side
post-Phase 8). Clients use these IDs to drive a sync that decrypts on
device.

### Task 9.1 — Schema migration

- `push_devices` table: `(user_id, platform, push_token unique, app_version, device_model, last_seen_at, failure_count, last_failure_at, last_failure_reason)`
- `push_platform` enum (`ios | android | web`)
- Index on `user_id` (hot path for fan-out lookup)

### Task 9.2 — `Messaging.Push` context

- `register/2` — idempotent; reuses existing token row, reassigns to caller, clears prior failure state
- `unregister/2` — owner-only delete
- `active_devices_for/1` — filters out stale (>30 days unseen) and high-failure (>5) rows
- `record_failure/2` — deletes for fatal reasons (`unregistered`, `bad_device_token`), bumps counter for transient ones
- `dispatch/2` — fans out to every active device via the configured adapter; failures are recorded but never raised
- 9 unit tests, all passing

### Task 9.3 — HTTP API (`MessagingWeb.PushController`)

- `POST /api/v1/me/push_devices` — body `{platform, push_token, app_version?, device_model?}`
- `DELETE /api/v1/me/push_devices/:token`
- 4 controller tests, all passing

### Task 9.4 — Adapters

- `Messaging.Push.Adapter` behaviour
- `Adapters.Console` — dev default, logs `to=<redacted>`/conv/seq/sender
- `Adapters.FCM` — HTTP v1 data-only message; OAuth2 token mint stubbed (`fcm_credentials_not_configured`); flesh out when service-account JSON is wired
- `Adapters.APNS` — stubbed; HTTP/2 + ES256-signed JWT under p8 key is the standard recipe
- `Adapters.Multi` — routes by platform; use in prod
- Configured in `config.exs` (Console default) + `runtime.exs` (Multi for prod)

### Task 9.5 — Fan-out

- `ConversationServer.broadcast/2` now also calls `Push.dispatch/2` for every member except the sender
- Wrapped in `Task.Supervisor.start_child` (new `Messaging.TaskSupervisor` in the app tree) so a slow APNs/FCM round-trip doesn't block the conversation actor
- Gated by `:messaging, :push_enabled` config flag (default `true`; set to `false` in `config/test.exs` to keep large test scenarios from saturating the SQL sandbox pool)
- Push tests opt back in via `Application.put_env(:messaging, :push_enabled, true)` in their setup

### Task 9.6 — Mobile push

- New deps via `expo install`: `expo-notifications`, `expo-device`
- `app.json` plugins: `expo-notifications` with icon + brand colour
- `src/push/index.ts`:
  - `registerForPushNotifications()` — permission flow, gets device push token, uploads via API, persists in SecureStore
  - `Notifications.setNotificationHandler` set to silent (we ignore foreground pushes; the live socket already has the event)
  - `unregisterPush()` — clears token server-side and locally on sign-out
- `App.tsx` calls `registerForPushNotifications()` on auth (idempotent)
- `SettingsScreen` sign-out flow now calls `unregisterPush()`

### Test infrastructure improvement

The pre-existing flake noted in Phase 6 (ConversationServer state leaking
between tests) was tightened: `DataCase`, `ChannelCase`, and `ConnCase`
all now call `kill_conversation_servers/0` in `setup`, terminating any
DynamicSupervisor children left over from previous tests. This makes the
suite deterministic across seeds.

## Test summary

**139 tests, 0 failures** across the suite (Phase 8 had 126; +13 new):

- `test/messaging/push_test.exs` — 9 unit tests (register, idempotency, reassignment, stale filtering, failure handling, dispatch logging)
- `test/messaging_web/controllers/push_controller_test.exs` — 4 integration tests (register, platform validation, owner-only delete, third-party rejection)

Mobile: `pnpm typecheck` clean.

## Deviations from Plan

| Deviation                                                          | Reason                                                                                                                                                                                                                                      |
| ------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **No Oban worker** for fan-out — using a `Task.Supervisor` instead | Oban requires its own table + migration + Phoenix integration. For the in-process fan-out at this scale a Task is sufficient. Oban becomes valuable when we need persistent retry, scheduling, or the dashboard — natural Phase 14 add.     |
| **APNs / FCM adapters are stubs**                                  | No real Apple developer account or Firebase project credentials. The adapter scaffolding is ready; filling in the mint-token + dispatch step is mechanical when creds arrive.                                                               |
| **iOS Notification Service Extension not implemented**             | Plan calls for it ("decrypt locally"). NSE is a separate Xcode target — requires Mac to build. The architecture (data-only payload + on-device decrypt) is ready; the NSE itself is deferred.                                               |
| **Background sync trigger from notification**                      | Plan implies a background task wakes on push. We've registered `handleBackgroundNotification` but haven't wired it to the OS-level handler yet — `Notifications.addNotificationResponseReceivedListener` belongs in App.tsx. Next sub-task. |

## What Was Deferred

| Item                                                                   | When                                                                                    |
| ---------------------------------------------------------------------- | --------------------------------------------------------------------------------------- |
| Real APNs HTTP/2 + ES256 JWT signing                                   | When Apple developer account is provisioned                                             |
| Real FCM service-account JWT exchange                                  | When Firebase project + service-account JSON is provisioned                             |
| Oban-based fan-out worker (retry, observability, dashboard)            | Phase 14                                                                                |
| iOS Notification Service Extension (decrypt locally for visible alert) | Requires macOS / Xcode                                                                  |
| Web Push (VAPID)                                                       | Phase 10 (web client)                                                                   |
| Notification grouping / threading                                      | Polish; ship later                                                                      |
| Quiet-hours / per-conversation mute settings                           | Build off existing `conversation_members.muted_until` (already in schema since Phase 4) |
| Stale-token cleanup job                                                | Add an Oban cron / `:erlang.send_after` periodic task to delete devices unseen >30 days |

## Known Issues / Tech Debt

- `Push.dispatch/2` issues a separate `Repo.all` per recipient — fine at the user/conversation scale we test, but a hot 200-member group sends 200 queries per message. Add a batch-by-conversation lookup if it shows up in load tests.
- `Adapters.FCM.mint_access_token/1` is stubbed; once wired, cache the token in `:persistent_term` with a 50-minute TTL (Google's token is good for 60).
- `Messaging.Push.Adapters.APNS.send/2` returns `{:error, :apns_credentials_not_configured}` so `record_failure/2` isn't accidentally treated as a fatal token death — verified: `:apns_credentials_not_configured` is not in the dead-token list.
- The `device_model` field is stored verbatim from `expo-device.modelName`; might want PII review before shipping (it's "Pixel 4" not user-identifiable, but worth flagging).
- `SetNotificationHandler` is set silent for foreground pushes. If the user has the app foregrounded but not on the chat screen, they get no UI hint. Add a small in-app toast/badge when a `message:new` event arrives for a conversation that isn't currently mounted.
- The push smoke test on emulator is documented but not exercised (Pixel emulators on this Windows host don't ship with Google Play Services configured for FCM, so the device token mint fails locally — same gap on real Android devices without Google Play).

## Verification

```bash
# Backend
cd apps/api
mix ecto.migrate                                  # 1 new migration
mix test                                          # 139 tests, 0 failures
mix test test/messaging/push_test.exs             # 9 push tests
mix test test/messaging_web/controllers/push_controller_test.exs  # 4 API tests

# Mobile
cd apps/mobile
pnpm typecheck                                    # 0 errors
pnpm exec expo prebuild --platform android --clean
pnpm exec expo run:android                        # ~5 min incremental
```

Manual on emulator (with `make dev.infra` and `mix phx.server` running):

1. Sign in → app calls `registerForPushNotifications()`
2. Phoenix log shows `[push:console] platform=android token=…`
3. Send a message from another account → recipient's Phoenix log shows another `[push:console]` line for them
4. Sign out → device token deleted server-side
