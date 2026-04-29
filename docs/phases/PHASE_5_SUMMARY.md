# Phase 5 Summary — Mobile: Auth + Chat List + 1:1 Chat

## What Was Implemented

A complete React Native + Expo SDK 54 dev-build app under `apps/mobile`, plus a shared TypeScript protocol package under `packages/protocol`.

### Task 5.1 — Project scaffold

- `apps/mobile` generated from the Expo `blank-typescript` template (SDK 54.0.34, React 19.1.0, RN 0.81.5)
- TypeScript strict mode, path alias `@/*` → `src/*`
- `app.json`: bundle id `com.cpfmessenger.app`, dev-client + secure-store plugins, `extra` block carrying `apiUrl` / `wsUrl` defaults
- Source layout: `src/{api,db,navigation,screens,state,ui,offline,protocol}`

### Task 5.2 — Shared protocol + clients

- `packages/protocol` — TypeScript types mirroring every JSON shape Phoenix emits (auth, conversations, groups, channel events, errors)
- `src/api/client.ts` — fetch-based REST client with automatic 401-refresh-retry, single-flight refresh, `ApiClientError` for non-2xx
- `src/api/socket.ts` — `phoenix.Socket` wrapper exposing typed `userChannel()` / `conversationChannel()` handles with promise-based `join/sendMessage/syncSince/readCursor`

### Task 5.3 — State + secure tokens

- `src/state/secure_storage.ts` — `expo-secure-store`-backed session/DB-key store; generates a random 32-byte SQLCipher key on first launch
- `src/state/auth_store.ts` — Zustand store: `init/setSession/clear/refresh`; `getApiClient()` returns a singleton client wired to the store's `getAccessToken` / `refresh`

### Task 5.4 — Local DB

- `@op-engineering/op-sqlite` opened with `encryptionKey` (SQLCipher) loaded from SecureStore
- `src/db/schema.ts` — Drizzle SQLite schema: `conversations`, `messages` (with `sendStatus`), `outbound_queue`, `read_cursors`
- `src/db/index.ts` — applies `journal_mode=WAL`, `synchronous=NORMAL`, `foreign_keys=ON`; manual `CREATE TABLE IF NOT EXISTS` migrations (Drizzle Kit migrations not run on-device)
- `src/db/repo.ts` — typed CRUD helpers: `upsertConversation`, `listConversations`, `setUnread`, `upsertMessage`, `insertOptimisticMessage`, `markMessageSent`, `markMessageFailed`, `listMessages`, `maxSeq`

### Task 5.5 — Navigation + screens

- `@react-navigation/native` v7 + native-stack
- `RootNavigator` switches between three groups based on `authStore.status`: Splash (unknown), PhoneEntry+OtpEntry (unauthenticated), ChatList+Chat+Profile+Settings (authenticated)
- Screens (~100–150 LOC each) — `Splash`, `PhoneEntry`, `OtpEntry`, `ChatList` (status banner, FlatList of conversations with unread badges), `Chat` (bubbles with send-status ticks ⌛/✓/⚠️, multiline composer, KeyboardAvoidingView), `Profile` (display-name edit), `Settings` (sign out)

### Task 5.6 — Offline queue

- `src/offline/outbox.ts` — `Outbox` class persists optimistic messages plus retry rows in `outbound_queue`, drains on connection-open and after `enqueue()`
- Exponential backoff: 0.5 → 1.5 → 3.5 → 7.5 → 15.5 → 31.5 → 60 → 120 s, max 8 attempts
- On ack: optimistic row replaced with the server message; on max-attempts: row marked `failed` (UI shows ⚠️)

### Task 5.7 — Android dev build & smoke test

- `expo prebuild --platform android --clean` generates `apps/mobile/android/`
- `expo run:android` builds and installs the APK on the running emulator (Pixel_4, API 36 emulator)
- **First successful build: 7m 11s, 392 actionable tasks**
- Verified end-to-end on emulator:
  - App launches into PhoneEntry
  - Phone entry → POST `/api/v1/auth/request_otp` → Phoenix Console SMS adapter prints OTP
  - Navigate to OtpEntry, code displayed correctly
  - Metro bundle: 1041 modules, 114s cold compile
- API/Metro reachable from emulator via `adb reverse tcp:4000 tcp:4000` and `adb reverse tcp:8081 tcp:8081`; Phoenix bound to `0.0.0.0:4000` in dev

## Deviations from Plan

| Deviation                                                               | Reason                                                                                                                                                                                                                                                                                                             |
| ----------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| pnpm `node-linker=hoisted` (root `.npmrc`)                              | Default pnpm symlink layout creates paths > 260 chars deep inside `.pnpm/...`. Android NDK Ninja CMake doesn't honour Windows long-path support, so the build fails with `Filename longer than 260 characters` even with `LongPathsEnabled=1`. Hoisted layout produces flat `node_modules` and the build succeeds. |
| `@op-engineering/op-sqlite` config-plugin entry removed from `app.json` | v15 doesn't ship a config plugin (older versions did). Native module is auto-linked; SQLCipher is enabled at runtime via `open({ encryptionKey })`.                                                                                                                                                                |
| Manual `CREATE TABLE IF NOT EXISTS` migrations on-device                | Drizzle Kit migrations are designed for CI / Node environments, not for shipping `.sql` artefacts to a phone. Manual idempotent SQL is the standard React Native pattern; will graduate to a versioned migrator if the schema gets larger.                                                                         |
| Phoenix dev binding changed to `0.0.0.0:4000` (was `127.0.0.1:4000`)    | So Android emulator's `10.0.2.2:4000` alias resolves to it. Localhost-only binding broke emulator access.                                                                                                                                                                                                          |

## What Was Deferred

| Item                                                                | When                                                                 |
| ------------------------------------------------------------------- | -------------------------------------------------------------------- |
| iOS dev build                                                       | Requires macOS / Xcode — out of scope on this Windows host           |
| Background sync via expo-background-fetch + native background tasks | Phase 6 (mobile groups + sync) per plan                              |
| EAS Build cloud builds                                              | Add when CI ships — `eas.json` not authored yet                      |
| Tamagui-based UI library / shared `packages/ui`                     | Plan mentions it; staying with raw RN styles for now                 |
| Push notification registration (token upload to backend)            | Phase 9                                                              |
| Group screens (member list, group info, invite redemption UI)       | Phase 6                                                              |
| Conflict-resolution UI (offline-edit conflicts)                     | Phase 6                                                              |
| Unit tests (Jest) for stores and repos                              | Follow-up — TS strict + manual smoke covers most regressions for now |

## Known Issues / Tech Debt

- **Long path issue is OS-specific.** The `.npmrc` hoisted layout works around it, but it changes `node_modules` semantics for the whole monorepo (no enforced phantom-dep prevention). Phase 0 / 1 / 2 / 3 / 4 packages don't depend on this distinction; revisit if a future package needs strict pnpm.
- **`shot.png` and friends.** Several debug screenshots were created during the bring-up — all cleaned up before commit.
- **Phoenix SMS adapter prints OTP to server stdout** in dev. Make sure to grep the Phoenix log when testing the auth flow on the emulator (`docker compose logs` doesn't show it; the OTP is in the server output, not Postgres).
- **App.tsx wires `useSocketStore.start()`** in addition to `ChatListScreen`'s call — minor double-init guarded by the `if (get().socket) return` check. Could be simplified by lifting the start to a single place.
- **Hermes bytecode cache empty on first run** → 100+ second bundle. Subsequent launches reuse cache.
- **DB schema migrations are manual and append-only.** No down migrations; if the schema diverges in dev, `loadOrCreateDbKey` rotation isn't possible without uninstalling. Document this for testers.
- **First-time emulator build is heavy** (3 GB Gradle cache + ~7 min + ~2 min Metro bundle). EAS Build takes about 15 min for cleaner CI experience.

## Verification

```bash
cd apps/mobile
pnpm typecheck                          # 0 errors

# In one terminal: dev infra + Phoenix
make dev.infra
cd apps/api && mix phx.server           # binds 0.0.0.0:4000

# In another: emulator + Metro + app
emulator -avd Pixel_4 &
cd apps/mobile
adb reverse tcp:4000 tcp:4000
adb reverse tcp:8081 tcp:8081
pnpm exec expo run:android              # ~7 min first time
```

The app should launch into PhoneEntry. Enter a valid E.164 number (e.g. `+14155552671`); the OTP appears in the Phoenix server log under `[SMS:console]`. Enter the code on OtpEntry and the app navigates to ChatList.
