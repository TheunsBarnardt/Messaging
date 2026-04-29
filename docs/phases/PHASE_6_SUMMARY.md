# Phase 6 Summary — Mobile: Groups + Local DB + Sync

## What Was Implemented

Builds on the Phase 5 foundation. The app now supports group conversations end-to-end, deep-link invite redemption, real-time channel updates while a chat is open, and OS-driven background sync.

### Task 6.1 — Local DB extensions

- New table `conversation_members` (composite PK `(conversation_id, user_id)`, role, joined_at, last_read_seq) — local cache of the server projection
- `messages` table gained a `merged_at` column (idempotent ALTER for existing installs)
- `db/repo.ts`: `listMembers`, `replaceMembers`, `upsertMember`, `removeMember`, plus a smarter `markMessageSent` that detects when the server returned a different body for our `client_msg_id` and stamps `merged_at`

### Task 6.2 — Live channel hook

- `src/hooks/useConversationChannel.ts` joins `conversation:<id>` for the Chat screen's lifetime, listens for `message:new` and `member:added/removed/left`, and writes through to the local DB
- ChatScreen now polls every 1.5 s instead of 750 ms (channel pushes do most of the work)
- Connection banner shows "Connecting…" until the channel is joined

### Task 6.3 — Group screens

- `NewGroupScreen` — name + comma/space-separated member UUIDs (phone-number lookup is a follow-up); creates via `POST /api/v1/groups`, navigates straight into the new chat
- `GroupInfoScreen` — full member list with role badges, admin-only actions (rename, promote/demote, remove member, generate invite); self-leave for everyone; invite URL shared via `Share.share` as `cpfmessenger://invite/<token>`
- `InviteRedeemScreen` — auto-redeems on mount, navigates into the chat on success or shows a friendly error for 404 / 410
- ChatList header now has a "New group" link
- ChatScreen header has an "Info" button that pushes `GroupInfo`

### Task 6.4 — Deep linking

- `src/navigation/linking.ts` maps `cpfmessenger://invite/:token` (and the dev-client variant `exp+cpf-messenger://invite/:token`) onto the `InviteRedeem` route
- Wired into `<NavigationContainer linking={...}>`
- `app.json` already declared `scheme: "cpfmessenger"` in Phase 5 — no native changes needed

### Task 6.5 — Background sync

- `expo-background-fetch` + `expo-task-manager` installed via `expo install`
- `src/offline/background_sync.ts` defines `cpf-messenger.background-sync` at module load (mandatory for TaskManager) and registers it whenever the user is authenticated
- Task body: load session from SecureStore → refresh access token if needed → open a short-lived `MessagingSocket` → join the user channel → call `sync:since` per known conversation → drain into the local DB → close the socket
- Re-uses the same socket/channel/repo plumbing as the foreground path, so any bug fix in the foreground path benefits the background one
- iOS `minimumInterval` set to 15 minutes (the OS floor); Android may run more often
- Settings now has a "Sync now" affordance that runs `runOnce()` and reports new-message count — useful for manual testing

### Task 6.6 — Conflict resolution UI

- A new `merged_at` column on `messages` is set by `markMessageSent` when the server's body for our `client_msg_id` differs from the optimistic body (typical case: the same message was already sent from a sibling device)
- Chat bubbles render a subtle "Merged with version sent from another device" caption under the message in that case
- Direction-aware styling (right-aligned for own messages)

### Task 6.7 — Smoke test on emulator

- `expo prebuild --platform android --clean` — adds the new native modules to the generated `android/`
- `expo run:android` — incremental build: **4m 39s** (vs 7m11s in Phase 5; 180 cache hits)
- App launches into PhoneEntry, navigation works, deep-link routes resolve, dev-client connects to Metro on `localhost:8081` via `adb reverse`

## Deviations from Plan

| Deviation                                             | Reason                                                                                                                                                                                                      |
| ----------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Member picker takes raw user UUIDs, not phone numbers | The contacts/lookup API isn't built yet — the plan didn't specify when. Drop-in replacement: a server endpoint `POST /api/v1/users/lookup` taking phone numbers; UI swap is small.                          |
| Background sync reuses foreground socket code         | The plan suggested "native background tasks" — Expo's TaskManager + BackgroundFetch is the supported cross-platform path on Expo SDK 54; native modules can be added later if iOS push or VoIP requires it. |
| Conflict UI is a single line of caption text          | Sufficient for the dev-only case (multi-device send race). Real conflicts (offline edits, deletions) are E2E-aware and properly land in Phase 8.                                                            |

## What Was Deferred

| Item                                                                                       | When                                                                                   |
| ------------------------------------------------------------------------------------------ | -------------------------------------------------------------------------------------- |
| Phone-number-based member picker                                                           | Whenever contacts/discovery API arrives                                                |
| Real-time member-event broadcasts for `name_changed` / `settings_changed` / `role_changed` | Phase 4 deferred these from the channel; they'd light up automatically here once added |
| Foreground notification when a member is added/removed                                     | Phase 9 (push notifications) is the natural home                                       |
| Conflict resolution for offline edits / deletions                                          | Phase 8 (E2E) — the cipher layer changes the conflict model                            |
| Group avatar upload                                                                        | Phase 7 (media pipeline)                                                               |

## Known Issues / Tech Debt

- `unread_count` maintained in the background-sync path is approximate — increments by the number of newly arriving messages without consulting `read_at`. The next foreground `sync:initial` overwrites with the authoritative count.
- The connection banner only watches `joined`, not the full `connection` state — disconnects mid-chat won't show "Reconnecting" until a re-join attempt fails.
- Deep links work in the dev-client; production iOS will need an associated-domain entitlement (universal links) for `https://invite.example.com/<token>` style URLs. App Store-shipped builds normally don't allow custom-scheme links to drive auth flows.
- `markMessageSent` queries the optimistic row before deletion — two DB round-trips instead of one. Could be merged into a single statement; not on the hot path so kept readable.
- `onMember` handlers in `useConversationChannel` set role to `"member"` for all add events — server doesn't currently include the role in the broadcast payload. Add a follow-up to include it on the backend (Phase 4 deferred this).

## Verification

```bash
cd apps/mobile
pnpm typecheck                                 # 0 errors
pnpm exec expo prebuild --platform android --clean
pnpm exec expo run:android                     # ~5 min incremental, ~7 min cold
```

Manual:

1. Sign in with an existing or new phone (e.g. `+14155552671`).
2. ChatList → "New group" → enter `Trip` and a member UUID → navigates straight into the new chat.
3. Open the new chat → "Info" → Group Info screen renders members + role.
4. Generate an invite → share sheet appears with `cpfmessenger://invite/<token>`.
5. Sign out → sign in as another user → tap the invite URL → InviteRedeem auto-joins → lands in the chat.
6. Settings → "Sync now" → toast indicates new-or-no-new messages.
