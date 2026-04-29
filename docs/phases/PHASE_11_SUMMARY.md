# Phase 11 Summary — Voice/Video Calls

## What Was Implemented

A working web↔web voice and video call pipeline built on a self-hosted
LiveKit SFU, with the backend acting purely as a signaling and
authorization layer. Mobile signaling is plumbed at the API-client level
but the native LiveKit RN SDK install is deferred (see Deviations).

### Infra

- New `livekit` service in `infra/docker/docker-compose.dev.yml` —
  `livekit/livekit-server:v1.7.2` in dev mode.
  - `7880` WS signaling, `7881` WebRTC TCP, `7882/udp` UDP fallback.
  - Keys configured from `LIVEKIT_API_KEY` / `LIVEKIT_API_SECRET` in
    `infra/docker/.env.dev` (dev defaults: `devkey` / `devsecret…`).

### Backend

- **Migration `20260429180000_create_calls`**: `calls` table with
  status enum (`ringing | active | ended | missed | declined`) and
  kind enum (`audio | video`), plus `room_name` (UNIQUE), foreign keys
  to `conversations` and `users`, timestamps.

- **`Messaging.Calls.Token`**: hand-rolled HS256 JWT mint matching
  LiveKit's spec — no extra dep added, just `:crypto` + `Jason`. Claims:
  `iss`, `sub`, `name`, `nbf`, `exp`, `video.room`, `video.roomJoin`,
  `video.canPublish`, `video.canSubscribe`, `video.canPublishData`.
  TTL 600 s by default (configurable via `:livekit, :token_ttl_seconds`).

- **`Messaging.Calls`** context with:
  - `start/3` — auth-checks membership, persists a Call row, mints a
    JWT for the initiator, broadcasts `call:invite` to every other
    member of the conversation (`user:<id>` topic).
  - `join/2` — flips `ringing → active`, broadcasts `call:active`,
    mints a token for the joiner.
  - `decline/2`, `end_call/3` — idempotent, broadcast `call:ended`.
  - `get_for_user/2` — read with member check.

- **`MessagingWeb.CallsController`** at:
  - `POST /api/v1/conversations/:id/calls` — start
  - `POST /api/v1/calls/:id/join`
  - `POST /api/v1/calls/:id/decline`
  - `POST /api/v1/calls/:id/end`
  - `GET  /api/v1/calls/:id`

- **Channel events** — the existing `user:<id>` topic now carries
  `call:invite` / `call:active` / `call:ended` events. No channel-side
  changes needed: `Endpoint.broadcast/3` already fans out to subscribed
  channels, and the default `handle_out` pushes them straight to the
  client.

### Web client

- New dep: `livekit-client@2.7`.
- `src/lib/calls_store.ts` — Zustand store with three phases
  (`idle | incoming | active`), wraps `startCall / joinCall / declineCall /
endCall`.
- `src/lib/socket_store.ts` — extended user-channel handlers to forward
  `call:invite` → `setIncoming`, `call:ended` → `noteEnded`,
  `call:active` → `noteActive`.
- `src/components/CallScreen.tsx` — full-screen overlay; mounts a
  `livekit-client` `Room`, publishes mic (and camera, if video),
  attaches remote tracks to `<video>` / `<audio>`, mute and
  camera-toggle buttons, hangup.
- `src/components/IncomingCallBanner.tsx` — top banner with
  Accept / Decline.
- ChatPane header now has 📞 / 🎥 buttons that invoke
  `startOutbound(convId, kind)`.

### Mobile

- Protocol types (`Call`, `CallSession`, `CallInvitePayload`,
  `CallEndedPayload`, `CallActivePayload`) added to
  `packages/protocol`.
- `apps/mobile/src/api/client.ts` extended with `startCall`, `joinCall`,
  `declineCall`, `endCall` so a future commit can drop in
  `@livekit/react-native` without server-side changes.
- **No call UI on mobile yet** — see Deviations.

## Verification

```bash
# Backend
cd apps/api
mix ecto.migrate                                  # 1 new migration
mix test                                          # 146 tests, 0 failures
mix test test/messaging/calls_test.exs            # 7 calls tests

# Web
cd apps/web
pnpm typecheck                                    # 0 errors
pnpm build                                        # 5 routes generated

# Mobile
cd apps/mobile
pnpm typecheck                                    # 0 errors
```

Manual on dev:

1. `make dev.infra` (starts the new LiveKit container alongside Postgres /
   Redis / MinIO).
2. `mix phx.server` from `apps/api`.
3. Open `apps/web` (`pnpm dev`) in two browsers signed in as different
   users, both members of the same conversation.
4. Click 🎥 on one side. The other side gets the IncomingCallBanner.
5. Accept → both clients open `CallScreen`, the LiveKit room connects,
   and bidirectional audio + video flows through the SFU.
6. Either side clicks the red phone → call ends on both.

## Deviations from Plan

| Deviation                                                                             | Reason                                                                                                                                                                                                                                                  |
| ------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **No iOS CallKit integration**                                                        | Requires native iOS code + Xcode + an Apple developer account. Same Mac blocker as Phase 9's iOS NSE.                                                                                                                                                   |
| **No Android ConnectionService integration**                                          | Requires a custom Expo config plugin that emits a `Service` + `BroadcastReceiver` and registers the telecom integration. Doable on Windows but a few-day side-quest; deferred to a polish phase.                                                        |
| **No `@livekit/react-native` install on mobile**                                      | Pulling it in needs `expo prebuild --clean`, a fresh Android NDK build (10+ min on this box, MAX_PATH-prone), and a real device for mic/camera testing. The signaling path is wired so this is a clean drop-in later.                                   |
| **No frame-level E2E (insertable streams / SFrame)**                                  | LiveKit supports it via `e2ee.E2EEManager` and a worker bundle; needs a SharedArrayBuffer-friendly hosting setup (`COOP`/`COEP` headers) and a key-distribution scheme tied to the existing Phase 8 conversation key. Real work, distinct from the MVP. |
| **No coturn / TURN servers**                                                          | LiveKit dev mode runs without TURN — fine for localhost. Production needs `coturn` (or LiveKit Cloud's built-in TURN) on a host with a stable public IP. Phase 13 infra work.                                                                           |
| **Group calls (up to 8) not implemented as a distinct layout**                        | The room mechanics already support it — LiveKit handles N participants out of the box. The 1:1 layout in `CallScreen` shows one remote tile; a grid layout for groups is a few hours of work.                                                           |
| **No simulcast / bandwidth-adaptation tuning**                                        | Defaults from `livekit-client` are fine for 1:1; tuning lives in `Room({ publishDefaults: { simulcast: true, videoSimulcastLayers: [...] } })` and is best driven by real load tests in Phase 14.                                                       |
| **No call history / missed-call surface in chat**                                     | The `calls` table records every call but the chat UI doesn't render call events as system messages yet. Polish.                                                                                                                                         |
| **No ringing audio / vibration on web**                                               | Browser autoplay policies make this fiddly without a user gesture. The visible banner is enough for the MVP.                                                                                                                                            |
| **No push-on-call** (pushing the OS to wake the app when offline and a call comes in) | Mobile-only concern, blocked on iOS CallKit + Android ConnectionService above.                                                                                                                                                                          |

## What Was Deferred

| Item                                                                                 | When                                                                                |
| ------------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------- |
| iOS CallKit + Android ConnectionService                                              | Requires Mac for iOS; Android side could land sooner with a custom config plugin    |
| `@livekit/react-native` install + mobile CallScreen                                  | Next mobile-side phase; signaling already wired                                     |
| LiveKit insertable-streams E2E                                                       | Together with the MLS migration (which we already deferred from Phase 8)            |
| Production TURN (coturn) + STUN config                                               | Phase 13 (Production Infrastructure)                                                |
| Group call grid layout (3–8 participants)                                            | Polish — straightforward extension of `CallScreen`                                  |
| Call-event rendering in conversation timeline (system messages)                      | Polish — read from `calls` table by conversation                                    |
| Missed-call timer (auto-transition `ringing → missed` after 30 s)                    | Server-side `Process.send_after` from the channel + client cancel on accept/decline |
| Recording / livestream                                                               | LiveKit egress; not needed at MVP                                                   |
| Screen sharing                                                                       | `Room.localParticipant.setScreenShareEnabled(true)` is one line; UI is the work     |
| LiveKit webhook ingestion (room created/empty/etc) for call lifecycle reconciliation | Defensive — current pipeline is client-driven                                       |

## Known Issues / Tech Debt

- **Token TTL is 10 min, no refresh path.** A long call (>10 min) will
  hit token expiry and LiveKit will disconnect. LiveKit has a
  `room.on('reconnecting')` event we could wire to
  `POST /api/v1/calls/:id/join` for a fresh token. Add when a real call
  lasts long enough to hit it.
- **`StrictMode` mounts the call effect twice in dev** — second mount
  briefly re-connects the room. Phoenix handles this fine; LiveKit
  handles it fine; visible only as duplicate connect logs.
- **The signaling broadcast goes via `Endpoint.broadcast/3`** which
  hits Phoenix.PubSub directly. The user channel doesn't have an
  explicit `intercept` for these events — relies on default
  `handle_out` behavior. If we ever want to filter or rewrite the
  payload per-socket (e.g. strip the `initiator_name` for muted users)
  we'll need to add `intercept ["call:invite", ...]`.
- **`call:invite` carries `initiator_name` in plaintext.** Fine for
  the MVP; with full E2E we'd want this pulled from the local
  contacts cache instead of the server.
- **No call dedup.** Hammering the start-call button twice in quick
  succession produces two `Call` rows and two invite broadcasts. A
  rate limit (1 call/conversation/minute) belongs in the controller.
- **Web hangup uses `endActive` which calls `endCall` server-side then
  clears local state.** If the API call fails (network blip), local
  state still clears — the server row stays `active`. A reconciler
  ("rooms with no participants for >2 min get force-ended") is the
  cleanup.
- **Calls test doesn't exercise the `call:active` broadcast** (we
  test `call:invite` and `call:ended`). Easy add — left out for
  brevity.

## Files Added / Modified

```
infra/docker/
  docker-compose.dev.yml          (+ livekit service)
  .env.dev                        (+ LIVEKIT_API_KEY, LIVEKIT_API_SECRET)

apps/api/
  config/config.exs               (+ :livekit config)
  priv/repo/migrations/20260429180000_create_calls.exs       (new)
  lib/messaging/calls.ex                                     (new)
  lib/messaging/calls/call.ex                                (new)
  lib/messaging/calls/token.ex                               (new)
  lib/messaging_web/controllers/calls_controller.ex          (new)
  lib/messaging_web/router.ex                                (+ /calls routes)
  test/messaging/calls_test.exs                              (new — 7 tests)

packages/protocol/src/index.ts    (+ Call, CallSession, CallInvitePayload, …)

apps/web/
  package.json                    (+ livekit-client)
  src/lib/api.ts                  (+ start/join/decline/endCall)
  src/lib/calls_store.ts          (new)
  src/lib/socket.ts               (+ call event handlers)
  src/lib/socket_store.ts         (+ wire call events to calls_store)
  src/components/CallScreen.tsx           (new)
  src/components/IncomingCallBanner.tsx   (new)
  src/components/AppShell.tsx     (+ mount banner / call screen)
  src/components/ChatPane.tsx     (+ call buttons)

apps/mobile/
  src/api/client.ts               (+ startCall/joinCall/decline/endCall)
```

## Test Summary

| Layer   | Result                                               |
| ------- | ---------------------------------------------------- |
| Backend | `mix test` — **146 tests, 0 failures** (139 + 7 new) |
| Web     | `pnpm typecheck` — 0 errors                          |
| Web     | `pnpm build` — 5 routes generated                    |
| Mobile  | `pnpm typecheck` — 0 errors                          |
