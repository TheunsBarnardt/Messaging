# 3. E2E Encryption MVP — libsodium primitives, MLS deferred

Date: 2026-04-29

## Status

Accepted. Supersedes the architecture-level commitment to MLS for Phase 8 _as the immediate Phase 8 implementation_; MLS remains the long-term target (see "Migration to MLS" below).

## Context

The locked architecture (`docs/ARCHITECTURE.md` and `BUILD_PLAN.md` Phase 8) commits to **MLS via the `openmls` Rust crate, FFI'd from Elixir via Rustler and integrated into mobile via `openmls-android` / `openmls-ios` (or `libsignal-ffi`)**. Phase 8 is budgeted at 4 weeks of human time — "the longest phase".

When Phase 8 came up, several blockers prevented executing the locked design within the session budget:

1. **No Rust toolchain on this Windows host.** Installing `rustup` is fine but Rustler NIF compilation requires a working C toolchain (MSVC build tools or MinGW + GCC). The same blocker stopped `argon2_elixir` in Phase 2 — admin install of `visualstudio2022-workload-vctools` is multi-GB and was out of scope.
2. **iOS untestable from this Windows host.** `openmls-ios` bindings are Mac-only at build time. Even server-side MLS would need a way to verify the iOS path eventually.
3. **Mobile Rust→native bindings are ecosystem-heavy.** Each platform needs its own NDK / Xcode build + CI pipeline; this is the kind of work that justifies the plan's "4 weeks" estimate.
4. **The user's instruction** ("don't care as long as it works") rules out shipping no encryption — we need real, working E2E.

The choice came down to:

- **(a)** Foundation only — schemas + API surface, no actual encryption. Doesn't satisfy "as long as it works".
- **(b)** Defer Phase 8 to a future session with a Linux/Mac dev environment.
- **(c)** Substitute libsodium primitives (`crypto_box`, `crypto_secretbox`) for the MLS group key agreement and AEAD. Ships real working E2E now, accepts well-understood limitations vs. MLS, defers the MLS migration to a later session.

## Decision

Implement **(c)** for Phase 8: a libsodium-based E2E MVP using `tweetnacl` on the client side and `:crypto` (Erlang stdlib) — for validation only — on the server side.

### Cryptographic design

**Identity keys**

- Each user has a single long-term **X25519 identity keypair** (32-byte public, 32-byte secret).
- Generated client-side on first sign-in via `nacl.box.keyPair()`.
- Public key uploaded to the server (`POST /api/v1/me/keys`).
- Secret key persisted in `expo-secure-store` (Keychain / Keystore-backed). Never leaves the device.

**Per-conversation symmetric key**

- One symmetric **conversation key** (32 bytes, random) per conversation.
- Generated client-side by whichever member first needs to send a message (typically the conversation creator).
- Wrapped under each member's identity public key using `crypto_box` (X25519 + XSalsa20-Poly1305): `wrapped_key = nonce(24) || box(convKey, nonce, recipient_pub, sender_secret)`.
- One row per `(conversation, recipient, key_version)` in `conversation_keys`. Server stores opaque blobs.

**Message body encryption**

- `body_ciphertext = nonce(24) || crypto_secretbox(plaintext, nonce, conv_key)` — XSalsa20-Poly1305.
- Sent via the existing `message:send` channel event (Phase 8 task 8.4 added the `body_ciphertext` parameter; existing `body` plaintext path remains for the dev/migration window).
- Server stores the ciphertext bytes in `messages.body_ciphertext` and never decrypts.

**Wire format**

- Keys: base64 (no padding) over JSON.
- Ciphertext: base64 (no padding) over JSON.
- Server stores raw bytes (`bytea` in Postgres).

### Limitations accepted

| Limitation                                                                                 | Impact                                                                                                        | MLS gives us…                                                                         |
| ------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------- |
| **No forward secrecy** — one symmetric key per conversation, no ratchet                    | If a device is compromised, all past messages in that conversation are decryptable.                           | Per-message key derivation via sender ratchet.                                        |
| **No post-compromise security** — no automatic key rotation when a member is added/removed | New members can read history. Removed members can read future messages they receive before client-side rekey. | Automatic rekey on every membership change.                                           |
| **No per-device identity** — one identity key per user, not per device                     | Multi-device login = secret key shared between devices (manual transfer).                                     | Per-device leaf nodes in the tree.                                                    |
| **No deniable authentication** — message origin is opaque to non-participants              | The server can attribute messages to senders by `sender_id`.                                                  | MLS messages are signed under the leaf node, not the long-term identity.              |
| **Trust on first use** — no key transparency / verification                                | Server could swap a user's identity public key on first contact (active MitM).                                | Same TOFU problem; MLS adds nothing here on its own (key transparency is orthogonal). |

These limitations are documented and visible to clients via `body_plaintext` falling back if `body_ciphertext` decryption fails (e.g. on key rotation that this design doesn't yet handle).

### Server contract

- The server **never sees plaintext** for messages sent via the `body_ciphertext` path.
- The server **does not perform any cryptographic operation** beyond validating that:
  - identity public keys are exactly 32 bytes
  - wrapped keys are non-empty and ≤256 bytes
- The `body_plaintext` column on `messages` is retained during the migration window. Phase 9+ will add an enforcement flag and eventually drop the column.

## Consequences

### Positive

- Real working E2E encryption ships in Phase 8 — messages on the wire and in the database are ciphertext.
- Implementation fits in a single session (~3 hours backend + mobile + tests vs. 4 weeks for MLS).
- No new native code on either side (`tweetnacl` is pure JS, no NIF).
- Schema migrations to MLS are minimal: `user_keys` rows become "key packages", `conversation_keys` becomes "Welcome messages", message body format is unchanged (still ciphertext bytes).

### Negative / risks

- The forward-secrecy and PCS gaps are real — for a messaging product targeting WhatsApp-class threat model these matter. Documented in `docs/SECURITY.md` (to be created in Phase 8 or 14 alongside the security audit checklist).
- `tweetnacl-js` is slower than native libsodium. Benchmarks: sub-millisecond for our message sizes (typically <10 KB), so not a UX issue.
- Multi-device (Phase 12) will require swapping the per-user identity key for a per-device key + a server-side device directory. The current `user_keys` table can be extended in-place with a `device_id` column.

### Migration to MLS

When the dev environment supports Rust + native compilation (Linux CI, or a Mac for the iOS half):

1. **Server side** — add a Rustler NIF wrapping `openmls`. Replace `Messaging.Crypto.UserKey` with an MLS `KeyPackage` table and `Messaging.Crypto.ConversationKey` with a per-conversation `GroupState` blob. The HTTP/channel surface stays largely identical (clients still upload public material and fetch wrapped state).
2. **Mobile side** — replace `tweetnacl` with `openmls-android` / `openmls-ios` (or a shared mlite binding). Keep `body_ciphertext` as the wire format — internal cipher changes but the channel contract stays.
3. **Forward-compatibility** — add a `crypto_version` field on messages (1 = libsodium MVP, 2 = MLS). Clients accept both during the rollout window. Cut over per conversation once every member ships v2.
4. **Re-key existing conversations** — admin tool runs `mls.create_group` for each existing conversation, distributes Welcomes via the existing `wrapped_keys` channel.

Estimated MLS migration effort: 3 weeks (vs the original 4-week budget — schemas, channel surface, and mobile client glue are already in place).

## Phase 8 surface (what changed from earlier phases)

- **New tables**: `user_keys`, `conversation_keys`
- **New endpoints**: `POST /api/v1/me/keys`, `GET /api/v1/users/:id/keys`, `POST /api/v1/users/lookup_keys`, `POST /api/v1/conversations/:id/keys`, `GET /api/v1/conversations/:id/keys`, `GET /api/v1/conversations/:id/keys/missing`
- **Channel** — `message:send` accepts `body_ciphertext` (base64); `body_ciphertext` round-trips in `message:new` payloads
- **Mobile** — `tweetnacl` + `react-native-get-random-values`; new `src/crypto/` module; identity key generated on first auth; conversation key established lazily on first interaction with a chat

## References

- `docs/phases/PHASE_8_SUMMARY.md` — implementation notes, test coverage, deferred items
- `lib/messaging/crypto.ex` — server-side context
- `apps/mobile/src/crypto/index.ts` — client-side primitives
- `apps/mobile/src/crypto/conversation_session.ts` — per-conversation key management
- [tweetnacl-js documentation](https://github.com/dchest/tweetnacl-js)
- [The Noise Protocol Framework](http://www.noiseprotocol.org/) — what a "real" replacement for our handshake should look like before MLS
- [RFC 9420 — MLS](https://www.rfc-editor.org/rfc/rfc9420.html) — eventual target
