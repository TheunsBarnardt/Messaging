# Security Audit Checklist

Cross-references our implementation against [OWASP ASVS 4.0](https://github.com/OWASP/ASVS)
(API/Web) and [OWASP MASVS 2.0](https://github.com/OWASP/owasp-masvs)
(Mobile). This is the prep document for a real third-party penetration
test — see "Pen-test brief" at the bottom.

Status legend:

- ✅ implemented and verified by tests
- 🟡 implemented, not yet covered by an automated test
- ❌ not implemented (known gap)
- N/A doesn't apply to our threat model

---

## ASVS V2 — Authentication

| §     | Item                                                         | Status | Notes                                                            |
| ----- | ------------------------------------------------------------ | ------ | ---------------------------------------------------------------- |
| 2.1.1 | Strong password / equivalent (we use phone OTP)              | ✅     | 6-digit, 10-min TTL, Hammer rate-limited                         |
| 2.2.1 | Anti-automation on credential paths                          | ✅     | RateLimit plug on `/request_otp` + `/verify_otp`                 |
| 2.2.3 | OTP code generation source is CSPRNG                         | ✅     | `:crypto.strong_rand_bytes/1`                                    |
| 2.5.4 | Account lockout / cool-off after attempts                    | ✅     | OTP enforces 5 attempts then forces a fresh challenge            |
| 2.7.5 | OTP delivery is via a separate channel (SMS) and not the app | ✅     | Twilio adapter                                                   |
| 2.8.1 | TOTP secret stored encrypted on the backend                  | N/A    | We don't use TOTP                                                |
| 2.10  | Service-to-service auth (LiveKit, Twilio)                    | 🟡     | Twilio auth tokens via Secrets Manager; LiveKit JWT signed by us |

## ASVS V3 — Session management

| §     | Item                                        | Status | Notes                                                                |
| ----- | ------------------------------------------- | ------ | -------------------------------------------------------------------- |
| 3.2.1 | Session tokens generated server-side        | ✅     | Guardian (HS512), `jti` per token                                    |
| 3.3.1 | Token TTLs are short (access) / refreshable | ✅     | 15 min access / 30 day refresh                                       |
| 3.3.2 | Logout invalidates the session              | ✅     | `Auth.revoke_refresh/1` deletes Redis `jti`                          |
| 3.5.2 | Per-device tracking + per-device revocation | ✅     | Phase 12 `devices` table + `Devices.revoke/2`                        |
| 3.7.1 | Re-auth required for sensitive operations   | 🟡     | `delete_account` requires the refresh token; not biometric on mobile |

## ASVS V4 — Access control

| §     | Item                                                 | Status | Notes                                                                  |
| ----- | ---------------------------------------------------- | ------ | ---------------------------------------------------------------------- |
| 4.1.1 | All requests authorized server-side                  | ✅     | `AuthPipeline` plug on all `/api/v1/*` except `/auth/*` and `/health`  |
| 4.1.5 | Object-level authorization (conversation membership) | ✅     | `Conversations.member?/2` checked on every channel join + message read |
| 4.2.1 | Function-level authorization                         | ✅     | `RequireAdmin` plug on `/admin/*`                                      |
| 4.3.2 | Direct-object-reference attacks                      | ✅     | All IDs are UUIDs; no enumerable references                            |

## ASVS V8 — Stored data

| §     | Item                                 | Status | Notes                                                                                |
| ----- | ------------------------------------ | ------ | ------------------------------------------------------------------------------------ |
| 8.1.1 | TLS in transit                       | ✅     | ALB TLS 1.2+ (Phase 13)                                                              |
| 8.1.4 | Secrets aren't logged                | 🟡     | Phoenix request_id only; need to scrub `Authorization` headers from any debug logs   |
| 8.2.1 | Encryption at rest                   | ✅     | RDS KMS, S3 AES-256, Redis transit + at-rest                                         |
| 8.3.1 | Plaintext stored only when necessary | ✅     | E2E libsodium (Phase 8): server stores opaque ciphertext                             |
| 8.3.2 | Cryptographic agility                | 🟡     | Algorithm choices are pinned (X25519 + secretbox); MLS migration is the upgrade path |

## ASVS V13 — APIs

| §      | Item                                    | Status | Notes                                                                     |
| ------ | --------------------------------------- | ------ | ------------------------------------------------------------------------- |
| 13.2.1 | All endpoints accept JSON only (no XML) | ✅     | `:accepts ["json"]`                                                       |
| 13.2.2 | Strict CORS origins                     | 🟡     | Configured at S3 bucket; API CORS not yet locked down to specific origins |
| 13.4.1 | GraphQL DoS limits                      | N/A    | We don't expose GraphQL                                                   |

---

## MASVS 2.0 — Mobile (iOS + Android)

| §                 | Item                                              | Status | Notes                                                                      |
| ----------------- | ------------------------------------------------- | ------ | -------------------------------------------------------------------------- |
| MSTG-STORAGE-1    | Sensitive data not in shared storage              | ✅     | Identity secret in iOS Keychain / Android Keystore via `expo-secure-store` |
| MSTG-STORAGE-2    | Sensitive data not in logs                        | 🟡     | Need a release-build sweep; Expo strips most by default                    |
| MSTG-CRYPTO-1     | Standard cryptographic primitives                 | ✅     | `tweetnacl` (libsodium-compatible)                                         |
| MSTG-CRYPTO-2     | No deprecated algorithms                          | ✅     | X25519 / XSalsa20-Poly1305                                                 |
| MSTG-CRYPTO-3     | Random numbers from a secure source               | ✅     | `react-native-get-random-values`                                           |
| MSTG-AUTH-1       | App enforces server-side auth                     | ✅     | Bearer JWT                                                                 |
| MSTG-AUTH-7       | Step-up auth for high-risk actions                | ❌     | Phase 14 known gap — biometric gate on `Generate code`, account deletion   |
| MSTG-NETWORK-1    | TLS for all network                               | ✅     | Backend is HTTPS-only                                                      |
| MSTG-NETWORK-3    | Cert pinning                                      | ❌     | Deferred — adds operational complexity, mitigated by HSTS                  |
| MSTG-PLATFORM-2   | Inputs from sources of low trust validated        | ✅     | Server is the trust boundary                                               |
| MSTG-CODE-2       | Production debug symbols stripped                 | 🟡     | Verify in EAS build profile                                                |
| MSTG-CODE-3       | App not running in debug                          | ✅     | Production EAS profile sets `MIX_ENV=prod` analog                          |
| MSTG-RESILIENCE-1 | Detection of running on rooted/jailbroken devices | ❌     | Out of scope; we accept rooted users                                       |

---

## Pen-test brief (template)

Use this when scoping a third-party engagement.

### Scope

- **In-scope**:
  - Web client: `app.<domain>` (Next.js)
  - REST API: `api.<domain>/api/v1/*`
  - WebSocket: `wss://api.<domain>/socket`
  - Mobile binaries: iOS IPA + Android AAB (provided)
  - LiveKit signaling: `media.<domain>`
- **Out-of-scope**:
  - Twilio, Apple, Google FCM endpoints
  - AWS infrastructure provisioning
  - Physical security
  - Social engineering of CPF Messenger employees

### Methodology

OWASP ASVS Level 2 (web/API) + MASVS Level 1 (mobile). Not Level 3 —
we're not a financial app.

### Areas of focus

1. **E2E crypto MVP** — confirm the libsodium primitives are used
   correctly and that the wrapping protocol doesn't leak the
   conversation key. Limitation we already accept: no FS, no PCS
   (deferred to MLS).
2. **OTP-to-account-takeover chain** — SIM-swap simulation, race in
   `verify_otp` rate limit.
3. **Authorization on conversation membership** — particularly the
   E2E key endpoints (`/conversations/:id/keys`).
4. **Linked-devices flow** — anyone-with-the-code → full session
   problem; what's the blast radius if a device is unlocked and the
   "Generate code" UI is reachable?
5. **Admin endpoints** — ensure `RequireAdmin` doesn't leak metadata
   to non-admins.
6. **Trust & Safety** — reports / blocks shouldn't leak the existence
   of a user's account to a stranger (E.164 lookup edge case).
7. **WebSocket** — replay, message-injection across topic boundaries.
8. **Media uploads** — presigned URL bounds (TTL, content-type).

### Deliverables we expect

- Findings classified by CVSS + business impact
- Reproduction steps for every finding
- Remediation guidance prioritised
- Re-test after fixes (one round included)

### Logistics

- Two-week engagement window
- Staging environment access (separate from prod)
- Slack channel + daily standups
- Final report under NDA; we publish a sanitised summary internally

### Cost ballpark

US firms: $25K-50K for a two-week engagement of this scope.
EU firms: €20K-40K.
Boutiques (e.g. Trail of Bits, NCC Group, Latacora): higher end + waitlist.
