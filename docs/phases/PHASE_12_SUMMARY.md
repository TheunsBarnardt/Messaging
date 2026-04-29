# Phase 12 Summary — Multi-device Sync (Linked Devices MVP)

## What Was Implemented

A linked-devices model layered on top of the existing session/refresh-token
infrastructure. Users can:

- See every active device that's signed into their account (name, platform,
  user agent, IP, last seen).
- Sign individual devices out remotely — refresh token revoked on the
  server, the device's next refresh attempt fails with `:revoked`.
- Link a new device without OTP: primary device generates a 6-character
  code (5-min single-use), secondary device redeems it via a new
  `POST /api/v1/auth/redeem_device_link` endpoint.

Cross-device read state already worked "for free" — `last_read_seq` is
keyed on `conversation_members` (user_id, conversation_id), so all of a
user's devices see the same read cursor. Same for typing indicators.

### Backend

- **Migration `20260429190000_create_devices`**: `devices` table with
  `id`, `user_id`, `name`, `platform`, `user_agent`, `ip_address`,
  `refresh_jti`, `last_seen_at`, timestamps. Indexed on `(user_id)` and
  `(refresh_jti)`.

- **`Messaging.Devices`** context:
  - `create/2`, `list_for_user/1`, `revoke/2`, `touch/2`.
  - `revoke/2` deletes the row **and** revokes the bound refresh token
    via `Messaging.Auth.revoke_refresh/1`.
  - `create_link_code/1` mints a 6-char code over a 32-symbol
    unambiguous alphabet (excludes I, O, 0, 1), stored in Redis with a
    5-minute TTL under `auth:device_link:<CODE>`.
  - `consume_link_code/1` uses Redis `GETDEL` for atomic single-use
    redemption.

- **`Messaging.Auth.issue_tokens/2`** now accepts an optional `opts`
  keyword list. When `name`/`platform`/`user_agent`/`ip_address` are
  passed, it inserts a `Device` row with the new refresh token's `jti`
  recorded — enabling per-device revocation. Old call sites
  (`issue_tokens(user)` with no opts) keep working — back-compat path
  doesn't touch the devices table.

- **`MessagingWeb.AuthController`**:
  - `verify_otp` now reads optional `device_name`/`platform` from the
    request body, captures `User-Agent` header + remote IP, and forwards
    to `Auth.issue_tokens/2`.
  - New `redeem_device_link` action — same code path, but the user is
    looked up via the link code instead of OTP verification.

- **`MessagingWeb.DevicesController`** (authed):
  - `GET    /api/v1/me/devices` — list
  - `DELETE /api/v1/me/devices/:id` — revoke
  - `POST   /api/v1/me/device_links` — create one-shot code

- **`POST /api/v1/auth/redeem_device_link`** — public (rate-limited by
  the same OTP path conventions; no extra rate limit added yet).

### Web client

- New `/app/devices` page — list of devices, "Sign out" button per row,
  "Generate code" button.
- Login page now has a second flow: "Already have an account? Link from
  another device" → 6-char code input → `redeemDeviceLink` → straight
  into the app.
- Login captures a friendly device name (e.g. "Chrome on web") + platform
  on `verifyOtp` and `redeemDeviceLink`.
- Sidebar gets a "Linked devices" link.

### Mobile client

- New `DevicesScreen` (under Settings) — same UX as web.
- New `LinkDeviceScreen` reachable from the phone-entry screen via
  "Already signed in elsewhere? Link with a code".
- `OtpEntryScreen` and `LinkDeviceScreen` send a friendly device name
  (e.g. "iPhone app", "Android app") + `Platform.OS`.

## Verification

```bash
cd apps/api
mix ecto.migrate                                # 1 new migration
mix test                                        # 156 tests, 0 failures
mix test test/messaging/devices_test.exs        # 10 devices tests

cd apps/web
pnpm typecheck                                  # 0 errors
pnpm build                                      # 6 routes generated

cd apps/mobile
pnpm typecheck                                  # 0 errors
```

Manual:

1. Sign into web in browser A — `Settings → Linked devices` shows one row.
2. Open the mobile app. Phone-entry screen → "Already signed in elsewhere?".
3. On web, click "Generate code" → 6 chars displayed.
4. Type that code into the mobile screen. Mobile signs in directly into
   the same account, no SMS sent. Both rows now visible in
   `Linked devices`.
5. Tap "Sign out" on the web device from the mobile list. Web's next
   token refresh fails; web kicks back to the login screen.

## Deviations from Plan

| Deviation                                                   | Reason                                                                                                                                                                                             |
| ----------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **No per-device MLS leaf node**                             | Phase 8 deferred MLS (libsodium MVP). Per-device crypto identity is the point of MLS leaves; without it, all of a user's devices share the same X25519 identity key. Lands with the MLS migration. |
| **No primary→secondary attestation**                        | Without per-device keys, attestation adds no cryptographic guarantee — the link code itself is the auth gate. Becomes useful when MLS lands.                                                       |
| **No encrypted message-history transfer**                   | The server has no plaintext post-Phase 8, so it can't backfill old messages. Secondary device sees new messages from link time forward. With MLS this becomes a primary-device job.                |
| **No conflict resolution layer** beyond what already exists | Read cursors and message ordering are already keyed per-user on the server, so multiple devices for the same user converge naturally. Typed/read state collisions show last-write-wins.            |
| **Link code is 6 ASCII chars, not a QR / numeric pin**      | Easy to type, easy to read aloud, no camera dependency. QR is a small enhancement using a `qrcode` lib if/when desired.                                                                            |
| **No biometric / re-auth gate for "Generate code"**         | Anyone holding an unlocked logged-in device can mint a code. WhatsApp etc. require biometric on the parallel flow. Worth adding once iOS/Android are wired to platform biometric APIs.             |

## What Was Deferred

| Item                                                                          | When                                                                           |
| ----------------------------------------------------------------------------- | ------------------------------------------------------------------------------ |
| Per-device MLS leaves + attestation chain                                     | When the MLS migration from Phase 8 lands                                      |
| Encrypted history transfer (primary → secondary)                              | Same — needs MLS                                                               |
| QR code for the link flow (more ergonomic than typing)                        | Polish; just a `qrcode` lib + a scanner page on the secondary                  |
| Biometric / re-auth gate before `Generate code`                               | When the platform biometric wrappers are added                                 |
| Push to other devices when a session is created (`new sign-in` notification)  | Easy add — broadcast on `user:<id>` when `Auth.issue_tokens/2` opts are passed |
| Rate limiting on `redeem_device_link`                                         | Mirror the OTP rate-limit plug onto the new endpoint; few-line follow-up       |
| "Sign out everywhere" sweep                                                   | Add a button that loops over `Devices.list_for_user/1` and revokes each        |
| Suspicious-IP / new-country alerting                                          | Phase 14 hardening                                                             |
| Linked-devices badge on first connection (lights up the existing device list) | UX polish                                                                      |
| Mobile native QR scanner for the link code                                    | Requires `expo-barcode-scanner` install + permission flow                      |

## Known Issues / Tech Debt

- **Old logins (pre-Phase-12) have no Device row.** They keep working
  via the existing Redis-backed refresh check; they just don't appear
  in the linked-devices list and can't be remotely revoked from the
  UI. A migration that backfills a synthetic device row on next
  refresh would close the gap, but it's not critical until real users
  sign in.
- **Race between `revoke` and an in-flight refresh.** A client that's
  mid-refresh when its row is deleted will get its new access token
  successfully (the refresh succeeded before the row was deleted) and
  then have a working access token until expiry (15 min). Acceptable
  for an MVP, fixable by also adding the access-token's `jti` to a
  short-lived deny-list on revoke.
- **`Devices.create_link_code/1` recursion on collision.** With a
  32^6 keyspace and 5-min TTL the chance of collision is negligible,
  but the recursion is unbounded — a misconfigured Redis would loop.
  Tighten with a max-attempts wrapper in a follow-up.
- **`Auth.refresh/1` does not bump `last_seen_at` on the device row.**
  The row only tracks token creation. Adding a hook in `Auth.refresh/1`
  to call `Devices.touch/2` (looked up by `refresh_jti`) is straight
  forward; left out so this phase didn't grow.
- **No push-on-call or push-on-new-device.** The pattern from Phase 9
  (broadcast on `user:<id>`, push fan-out via `Push.dispatch/2`) would
  let us notify other devices when a new device signs in.
- **Mobile `Platform.OS` returns `'web'` under expo-web** (not used in
  production). The device row would store platform=`web`, which is
  fine — `web_push` adapter handles it.
- **Web's `device_name()` is brittle browser sniffing.** `client-hints`
  / `userAgentData` is the cleaner modern API but isn't supported in
  Safari yet.

## Files Added / Modified

```
apps/api/
  priv/repo/migrations/20260429190000_create_devices.exs       (new)
  lib/messaging/devices.ex                                     (new)
  lib/messaging/devices/device.ex                              (new)
  lib/messaging/auth.ex                                        (issue_tokens/2 + maybe_create_device)
  lib/messaging_web/controllers/auth_controller.ex             (device_opts, redeem_device_link)
  lib/messaging_web/controllers/devices_controller.ex          (new)
  lib/messaging_web/router.ex                                  (+ /me/devices, /me/device_links, /auth/redeem_device_link)
  test/messaging/devices_test.exs                              (new — 10 tests)

packages/protocol/src/index.ts                                 (+ DeviceSummary, DeviceLinkCode)

apps/web/
  src/lib/api.ts                                               (+ listDevices, revokeDevice, createDeviceLink, redeemDeviceLink, verifyOtp opts)
  app/app/devices/page.tsx                                     (new)
  app/app/login/page.tsx                                       (+ link redeem flow)
  src/components/Sidebar.tsx                                   (+ Linked devices link)

apps/mobile/
  src/api/client.ts                                            (+ listDevices, revokeDevice, createDeviceLink, redeemDeviceLink, verifyOtp opts)
  src/screens/DevicesScreen.tsx                                (new)
  src/screens/LinkDeviceScreen.tsx                             (new)
  src/screens/OtpEntryScreen.tsx                               (+ device opts on verify)
  src/screens/PhoneEntryScreen.tsx                             (+ link to LinkDevice)
  src/screens/SettingsScreen.tsx                               (+ Linked devices row)
  src/navigation/types.ts                                      (+ Devices, LinkDevice routes)
  src/navigation/RootNavigator.tsx                             (+ register screens)
```

## Test Summary

| Layer   | Result                                                |
| ------- | ----------------------------------------------------- |
| Backend | `mix test` — **156 tests, 0 failures** (146 + 10 new) |
| Web     | `pnpm typecheck` — 0 errors                           |
| Web     | `pnpm build` — 6 routes generated                     |
| Mobile  | `pnpm typecheck` — 0 errors                           |
