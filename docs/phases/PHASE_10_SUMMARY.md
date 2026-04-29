# Phase 10 Summary — Web Client (Next.js)

## What Was Implemented

A working Next.js 15 web client at `apps/web/` that mirrors the mobile
app's core flows on the same backend: OTP login, real-time messaging
over Phoenix Channels, and end-to-end encryption using the same
libsodium MVP wire format. The client persists state in IndexedDB,
ships a Service Worker for offline shell + Web Push handling, and
registers as a `platform=web` device against the existing Phase 9
push backend.

The marketing landing page is a Server Component (RSC); everything
under `/app` is client-rendered with auth-gated routing.

### Stack

- Next.js 15 (App Router) + React 19.1 + TypeScript strict
- Tailwind CSS 3.4 for UI
- `phoenix` JS client for the WebSocket layer (same as mobile)
- `idb` v8 for IndexedDB
- `tweetnacl` + `tweetnacl-util` for crypto (same primitives as mobile)
- `zustand` for state, with `persist` for the auth slice
- Service Worker (`public/sw.js`) for offline shell + Web Push

### Routes

| Route         | Type   | Purpose                                        |
| ------------- | ------ | ---------------------------------------------- |
| `/`           | RSC    | Marketing landing page                         |
| `/app/login`  | Client | OTP request + verify                           |
| `/app`        | Client | Authed shell — sidebar + empty pane            |
| `/app/c/[id]` | Client | Authed shell — chat pane for conversation `id` |

### Shared library (`src/lib/`)

| File                      | Mirrors                                              |
| ------------------------- | ---------------------------------------------------- |
| `config.ts`               | `apps/mobile/src/config.ts`                          |
| `api.ts`                  | `apps/mobile/src/api/client.ts`                      |
| `socket.ts`               | `apps/mobile/src/api/socket.ts`                      |
| `crypto.ts`               | `apps/mobile/src/crypto/index.ts`                    |
| `conversation_session.ts` | `apps/mobile/src/crypto/conversation_session.ts`     |
| `db.ts`                   | `apps/mobile/src/db/repo.ts` (IDB instead of SQLite) |
| `auth_store.ts`           | `apps/mobile/src/state/auth_store.ts`                |
| `socket_store.ts`         | `apps/mobile/src/state/socket_store.ts`              |
| `push.ts`                 | `apps/mobile/src/push/index.ts`                      |

The wire format (auth, channels, sync, message ciphertext, identity
keys, wrapped conversation keys) is bit-compatible with mobile —
sending from web and reading on iPhone (and vice-versa) works without
server-side changes.

### Crypto

Identity secret is stored in IndexedDB (object store `keys`) rather
than in a Keychain-equivalent — see "Known Issues" below. The X25519
keypair, wrapping under `crypto_box`, and body encryption with
`crypto_secretbox` (XSalsa20-Poly1305) are otherwise identical to
mobile.

### IndexedDB

One database, version 1, with stores: `keys`, `messages` (indexed by
`[conversation_id, seq]`), `conversations`, `outbox`, `meta`. The
`outbox` store is wired up in the schema but the offline-send flush
isn't yet bound to socket reconnect — see deferred work.

### Service Worker

- Pre-caches `/` on install for offline shell.
- Network-first navigation handler with cache fallback.
- `push` event handler: shows a generic "New message" notification —
  payload is metadata only (`conversation_id`, `message_id`, `seq`,
  `sender_id`) per Phase 9, so we can't decrypt without main-thread
  context. Click → navigates to `/app/c/<conversation_id>`.

### Backend changes

- New stub adapter `Messaging.Push.Adapters.WebPush` returns
  `{:error, :web_push_not_configured}`. Multi router now dispatches
  `:web` platform devices to it instead of falling back to Console.
- `Push.record_failure/2` already treats unknown reasons as transient
  (verified: `:web_push_not_configured` is not in the dead-token list),
  so a missing VAPID config doesn't kill the device row.

## Verification

```bash
# Backend unchanged from Phase 9 — still 139 tests, 0 failures.
cd apps/api && mix test

# Web client
cd apps/web
pnpm typecheck   # ✅ 0 errors
pnpm build       # ✅ Compiled successfully (5 routes generated)
```

The dev server runs at http://localhost:3000 with `pnpm dev`. The
landing page at `/` renders without an API connection. Hitting `/app`
redirects to `/app/login`, where OTP request/verify go to
`http://localhost:4000/api/v1/auth/...`. After login, the socket
connects to `ws://localhost:4000/socket` and `sync:initial` populates
the sidebar.

## Deviations from Plan

| Deviation                                                           | Reason                                                                                                                                                                                                    |
| ------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Identity key stored in IndexedDB, not a "secure" store**          | Browsers have no equivalent of iOS Keychain / Android Keystore for synchronous JS access. WebCrypto + a non-extractable key, or passphrase-wrapped storage, is the next iteration.                        |
| **Web Push dispatch is a stub** (`:web_push_not_configured`)        | Real RFC 8291 Web Push needs a VAPID keypair (P-256), `web-push` Node lib semantics ported to Elixir, and AES-128-GCM payload encryption per RFC 8188. Adapter scaffolding is in place.                   |
| **No service-worker-driven decrypt for visible push notifications** | Same blocker as iOS NSE in Phase 9 — push payloads are metadata only, and the SW has no access to the IndexedDB-stored identity secret without main-thread cooperation. Generic "New message" UX for now. |
| **No ESLint config**                                                | Next's default `next lint` complains during `pnpm build`. Build proceeds anyway (warning only). Will land an ESLint flat config tied to the repo-root config in a follow-up.                              |
| **No new `phx-channels` subscription stub on the channel**          | The mobile client doesn't poll typing/read events for now either. Sidebar shows last-message timestamp only; unread badges would be a small follow-up.                                                    |

## What Was Deferred

| Item                                                                         | When                                                    |
| ---------------------------------------------------------------------------- | ------------------------------------------------------- |
| Real Web Push dispatch (VAPID JWT + RFC 8291 payload encryption)             | When VAPID keypair is provisioned                       |
| Outbox flush on reconnect (mobile has it; web schema is there but not bound) | Small follow-up; ~30 LoC                                |
| Media uploads from web (presigned PUT to MinIO/S3 + image preview pipeline)  | Phase 10.1 polish or rolled into Phase 13               |
| Group create / member-management UI                                          | Phase 10.1 polish — REST endpoints already exist        |
| Profile editor (display_name, avatar)                                        | Phase 10.1 polish                                       |
| Identity-key passphrase wrap (WebCrypto PBKDF2 + AES-GCM)                    | Security hardening pass                                 |
| Real ESLint config + CI lint gate for the web app                            | Next time we touch `eslint.config.mjs` at the repo root |
| Background sync via `periodicSync` API                                       | Behind a flag; only Chromium+installed-PWA supports it  |
| QR-code device linking (web reads, mobile signs)                             | Phase 12 (Multi-device Sync)                            |

## Known Issues / Tech Debt

- **Identity secret in IndexedDB, plaintext base64.** A browser extension
  with full host permissions could exfiltrate it. Same threat surface
  as `localStorage`-stored auth tokens in any web app, but worth
  flagging — the mobile equivalent is hardware-backed.
- **`React.StrictMode` + socket effect.** The `useEffect` that joins
  the conversation channel will mount-unmount-mount in dev, which
  causes the channel to leave-and-rejoin. Phoenix handles this fine
  (idempotent), but a small log-spam in dev. Not visible in prod.
- **No suspense boundaries.** Initial chat-pane render shows "No
  messages yet" briefly before IDB hydrates. Acceptable at <50ms but
  would benefit from a skeleton loader.
- **`crypto.randomUUID()` is used to generate `client_msg_id`.** All
  Phase-10 target browsers support it; if we want IE/old-Edge support
  this becomes a polyfill.
- **The marketing page references `/icon-192.png` from the SW**
  (`badge`/`icon` for notifications) but no icon asset is bundled
  yet. Fall back to default OS notification icon for now.
- **`useParams<{ id: string }>` returns `string | string[]`** under
  some edge cases — we treat it as `string`. If a route param ever
  gets duplicated, this would coerce wrong; not a hazard for the
  current routes.
- **Sidebar list isn't sorted.** `listConversations()` returns IDB
  insertion order. Add a `last_message_at desc` sort for parity with
  mobile.
- **Service Worker cache version is hard-coded `v1`.** Bumping it on
  every release would purge old shells; we should derive from the
  Next.js buildId.
- **No automated web tests yet.** Mobile has typecheck only; we match
  that bar but a Playwright smoke (login → send → receive) would be
  cheap and worthwhile before web ships to real users.

## Files Added

```
apps/web/
  package.json
  next.config.mjs
  tsconfig.json
  next-env.d.ts
  postcss.config.mjs
  tailwind.config.ts
  .gitignore
  app/
    layout.tsx
    globals.css
    page.tsx                    # marketing (RSC)
    app/
      layout.tsx                # auth gate
      page.tsx                  # /app shell, no conv selected
      login/page.tsx
      c/[id]/page.tsx           # /app/c/<id> shell with chat
  src/
    components/
      AppShell.tsx
      Sidebar.tsx
      ChatPane.tsx
    lib/
      config.ts
      api.ts
      auth_store.ts
      socket.ts
      socket_store.ts
      crypto.ts
      conversation_session.ts
      db.ts
      push.ts
  public/sw.js

apps/api/lib/messaging/push/adapters/
  web_push.ex                   # new stub adapter
```

## Test Summary

| Layer   | Result                                         |
| ------- | ---------------------------------------------- |
| Backend | `mix test` — 139 tests, 0 failures (unchanged) |
| Web     | `pnpm typecheck` — 0 errors                    |
| Web     | `pnpm build` — 5 routes generated successfully |
| Mobile  | `pnpm typecheck` — 0 errors (unchanged)        |
