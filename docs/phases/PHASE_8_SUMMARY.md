# Phase 8 Summary — E2E Encryption (libsodium MVP)

## What Was Implemented

End-to-end encryption: messages on the wire and in the database are
ciphertext. Server never sees plaintext for messages sent via the new
`body_ciphertext` path.

**Deviation from the locked architecture: substituting libsodium primitives
(via `tweetnacl`) for MLS.** Full rationale and migration plan in
[`docs/adr/0003-e2e-encryption-mvp.md`](../adr/0003-e2e-encryption-mvp.md).

### Task 8.1 — Schema migrations

- `user_keys` — composite PK on `user_id`, stores 32-byte X25519 identity
  public key; `version` bumps on rotation.
- `conversation_keys` — `(conversation_id, recipient_id, key_version)`
  composite uniq, stores opaque `wrapped_key` ≤ 256 bytes plus optional
  `sender_id` (whose key wrapped it).

### Task 8.2 — `Messaging.Crypto` context

- `register_identity_key/2` — upsert; replacement bumps version
- `get_identity_key/1`, `lookup_identity_keys/1` (bulk)
- `post_wrapped_keys/3` — bulk insert/replace, member-checked
- `my_wrapped_keys/2` — fetch keys addressed to the caller
- `missing_recipients/3` — returns members who lack a wrapped key for the
  given version (used by clients to know who they need to wrap a fresh key
  for)
- 32-byte pubkey validation; non-empty + max-size wrapped-key validation
- 10 unit tests, all passing

### Task 8.3 — HTTP API (`MessagingWeb.KeysController`)

All authed:

- `POST /api/v1/me/keys` — `{identity_public_key: "<b64>"}` (upsert)
- `GET /api/v1/users/:id/keys`
- `POST /api/v1/users/lookup_keys` — bulk lookup
- `POST /api/v1/conversations/:id/keys` — `{key_version, entries: [{recipient_id, wrapped_key}]}`
- `GET /api/v1/conversations/:id/keys` — fetch keys addressed to me
- `GET /api/v1/conversations/:id/keys/missing?key_version=N`
- 5 controller integration tests, all passing

### Task 8.4 — Channel: `body_ciphertext`

- `message:send` accepts `body_ciphertext` (base64); validates and stores
  raw bytes
- `message:new` and `messages_since` emit `body_ciphertext` as base64
- Plaintext path retained — both transitions and dev clients keep working
- 2 new channel tests (round-trip ciphertext, malformed ciphertext rejection)

### Task 8.5 — Mobile crypto module

New deps: `tweetnacl`, `tweetnacl-util`, `react-native-get-random-values`.

`src/crypto/index.ts`:

- `ensureIdentityKey()` — generates X25519 keypair on first call, persists
  secret in SecureStore, uploads public to server. Idempotent.
- `wrapConversationKey/3`, `unwrapConversationKey/3` — `crypto_box`
  (X25519 + XSalsa20-Poly1305), wire format `nonce(24) || ciphertext`
- `encryptBody/2`, `decryptBody/2` — `crypto_secretbox` under the
  conversation key
- `generateConversationKey()` — 32 random bytes
- base64/utf8 helpers

`src/crypto/conversation_session.ts`:

- Per-conversation symmetric-key cache + on-first-use establishment:
  1. Try to fetch an existing wrapped key addressed to me; unwrap with
     my secret + the sender's public.
  2. If none, generate a fresh key, wrap it for every member who has
     an identity key registered, post to server.
- `tryEncrypt(conversationId, body)` and `tryDecrypt(conversationId, ct)`
  return `null` if no key can be established (e.g. peer hasn't registered
  an identity yet) — caller falls back to plaintext.

### Task 8.6 — Encrypt outgoing / decrypt incoming

- `outbox.send/3` calls `tryEncrypt`; sends `body_ciphertext` if it succeeds,
  falls back to `body` if not (covers the migration window).
- `useConversationChannel` decrypts `message:new` events before persisting.
- `socket_store` decrypts every message returned by `sync:since` (initial
  sync + inbox-new tail-pulls) before upserting.
- `App.tsx` calls `ensureIdentityKey()` on auth; clears the in-memory
  conversation-key cache on sign-out.

### Task 8.7 — ADR 0003

[`docs/adr/0003-e2e-encryption-mvp.md`](../adr/0003-e2e-encryption-mvp.md)
documents the deviation: cryptographic design, accepted limitations
(forward secrecy, PCS, multi-device, deniability), and a step-by-step
MLS migration plan estimated at 3 weeks once Rust + native toolchains
are available.

## Test summary

**126 tests, 0 failures** across the suite (Phase 7 had 109; +17 new):

- `test/messaging/crypto_test.exs` — 10 unit tests
- `test/messaging_web/controllers/keys_controller_test.exs` — 5 integration tests
- `test/messaging_web/channels/conversation_channel_test.exs` — 2 new (ciphertext round-trip, malformed rejection)

Mobile: `pnpm typecheck` clean.

## Deviations from Plan

| Deviation                                           | Reason                                                                                                                                                                                                                                                                                            |
| --------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **MLS → libsodium MVP**                             | See ADR 0003. Locked architecture commits to MLS via `openmls` (Rust) + `openmls-android`/`openmls-ios`. Rust toolchain not installed; Rustler NIF needs a C compiler not available on this Windows host (same blocker that pushed Argon2 → PBKDF2 in Phase 2). MLS migration plan is in the ADR. |
| **Per-user identity, not per-device**               | Plan calls for "per-device identity keys" — that's properly Phase 12 (multi-device). Schema can extend in-place.                                                                                                                                                                                  |
| **`body_plaintext` retained on the messages table** | Plan says "remove `body_plaintext` column". We kept it for the migration window; new clients use `body_ciphertext`. Drop column once the migration window closes.                                                                                                                                 |
| **No backup of group state**                        | Plan mentions it. Without ratchet/PCS there's no per-message group state to back up; identity secrets persist in SecureStore (OS-backed) and conversation keys are server-stored (wrapped). Add a manual export/import flow when MLS lands.                                                       |
| **Welcome messages, key packages**                  | MLS-specific concepts; not applicable to the libsodium MVP. The `conversation_keys` table fills the equivalent role.                                                                                                                                                                              |

## What Was Deferred

| Item                                                   | When                                        |
| ------------------------------------------------------ | ------------------------------------------- |
| MLS migration (openmls + Rustler NIF)                  | When Rust + C toolchain available; ~3 weeks |
| Forward secrecy (per-message ratchet)                  | Comes with MLS                              |
| Post-compromise security (auto rekey on member change) | Comes with MLS                              |
| Per-device identity keys                               | Phase 12 (multi-device sync)                |
| Drop the `body_plaintext` column                       | After migration window closes               |
| `docs/SECURITY.md` (threat model + mitigations)        | Phase 14 alongside the security audit       |
| Key transparency / verification UX (safety numbers)    | Out of scope for v1; standard add-on later  |

## Known Issues / Tech Debt

- Rekeying on member add/remove is **manual / lazy**: when a new member
  joins, an existing member who interacts with the conversation will
  notice them in `missing_recipients` and wrap the current key for them.
  No rekeying happens on member removal — removed members can decrypt
  any future messages they manage to sniff with the old key. Acceptable
  for v1; MLS solves this automatically.
- `establishConversationKey` returns `null` if no member has an identity
  key registered yet. The send path falls back to plaintext in that case.
  Once the user's own identity key is registered (`ensureIdentityKey`
  fires on auth), at minimum a self-wrapped key is always possible for
  conversations with you in them.
- The conversation-key cache is in-memory only — every cold start re-runs
  the unwrap path. Consider persisting to the local SQLite DB if cold-
  start latency becomes a problem.
- `body_ciphertext` and `body_plaintext` can both be set on a row only
  via legacy paths; new clients send one or the other. Add a constraint
  or just lean on the plaintext-removal migration when MLS lands.
- Server-side key validation is structural (length checks) — no actual
  point validation on X25519 public keys. tweetnacl rejects invalid
  points client-side, so this is fine, but production hardening
  should add server-side validation too.

## Verification

```bash
# Backend
cd apps/api
mix ecto.migrate                                      # 2 new migrations
mix test                                              # 126 tests, 0 failures
mix test test/messaging/crypto_test.exs               # 10 crypto unit tests
mix test test/messaging_web/controllers/keys_controller_test.exs  # 5 API tests

# Mobile
cd apps/mobile
pnpm typecheck                                        # 0 errors
pnpm exec expo prebuild --platform android --clean
pnpm exec expo run:android                            # ~5 min incremental
```

Manual: with two emulators / devices signed into different accounts,
exchange a message — the wire payload (visible via Phoenix log) carries
`body_ciphertext` (base64) instead of `body`, the database column
`messages.body_ciphertext` is non-null and `body_plaintext` is null.
The recipient's chat shows the decrypted text.
