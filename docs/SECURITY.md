# Security & Threat Model

Per BUILD_PLAN.md this document was scheduled to start in Phase 8;
landed at the Phase 13 production-infrastructure pass since that's
when many of the controls below become real.

## Threat actors we model

| Actor                        | Goal                                            | Mitigation surface                                                                                 |
| ---------------------------- | ----------------------------------------------- | -------------------------------------------------------------------------------------------------- |
| Network passive eavesdropper | Read message contents                           | TLS everywhere; E2E libsodium MVP (Phase 8) at the application layer                               |
| Network active attacker      | Inject / replay messages                        | TLS pinning (mobile, future); HMAC on E2E ciphertext (Poly1305 in MVP)                             |
| Stolen mobile device         | Read messages, impersonate user                 | OS-level disk encryption; Keychain/Keystore for identity secret; revoke session via Linked Devices |
| Compromised primary device   | Mint device-link codes, link an attacker device | Phase 12 link codes are 5-min single-use; biometric gate is deferred                               |
| Compromised app server       | Read message contents                           | E2E: server stores opaque ciphertext (Phase 8). No plaintext on the server.                        |
| Compromised database         | Bulk read user data                             | Encrypted at rest (RDS KMS); access via VPC + SG only; no public exposure                          |
| Insider with AWS access      | Read DB / S3                                    | IAM least-privilege; audit via CloudTrail; secrets rotated quarterly                               |
| Stolen JWT (replay)          | Use a session                                   | Short access TTL (15 min); refresh-token revocation via Redis                                      |
| Malicious group member       | Read messages they shouldn't                    | Conversation membership enforced server-side on every channel join + REST                          |
| Targeted account takeover    | Take over via SIM swap / SMS interception       | Phase 14: 2FA, abuse heuristics, alerts on new sign-ins                                            |

## Known limitations (today)

These are documented inline in the relevant phase summaries; consolidated here:

- **No forward secrecy / post-compromise security.** Compromise of an
  identity key gives access to past messages encrypted under any
  conversation key wrapped with that identity. Mitigated only by
  rolling forward to MLS (deferred from Phase 8).
- **Per-user (not per-device) crypto identity** — Phase 12 linked
  devices share the same identity key. Loss of one device's storage
  does not give you the other devices' identity, but loss of any
  device gives you all conversation keys ever wrapped to the user.
- **Argon2 → PBKDF2** for OTP code hashing (Windows dev compat).
  PBKDF2 with HMAC-SHA512 at 600k iterations is acceptable for the
  6-digit OTP keyspace; would not be for full passwords.
- **No certificate pinning** on mobile clients yet.
- **No TURN over TLS** in Phase 11 — coturn `turns://` is a
  configuration knob, but the dev setup runs in the clear over WAN.
- **APNs / FCM payloads carry only metadata** (sender id, conv id,
  message id, seq) — no plaintext. Notification UI shows "New
  message". iOS Notification Service Extension would let us decrypt
  on device for a richer notification; deferred (Mac required).
- **Web Push (VAPID) is stubbed** — `Adapters.WebPush` returns
  `:web_push_not_configured` and the dispatch infra is documented in
  Phase 10 SUMMARY.

## Controls inventory

### Network / transport

- TLS 1.2 minimum at the ALB (`ELBSecurityPolicy-TLS13-1-2-2021-06`).
- HSTS via Phoenix `force_ssl` in prod runtime.exs.
- ALB only — no direct EC2 / Fargate IPs exposed.

### Identity / sessions

- OTP via Twilio; 6-digit, 10-min TTL; Hammer-rate-limited.
- Access JWT (Guardian, HS512), 15 min.
- Refresh JWT, 30 days, revoked via Redis `jti` index.
- Linked-device sessions trackable + revocable per row.

### Application data

- E2E libsodium MVP (Phase 8). Identity keys X25519. Conversation
  keys 32-byte symmetric, wrapped per recipient with `crypto_box`.
  Bodies encrypted with `crypto_secretbox` (XSalsa20-Poly1305).
- Server stores opaque ciphertext in `messages.body_ciphertext`.
- The `messages.body` column (plaintext, dev path) is intentionally
  NOT removed: existing tests + initial onboarding still use it.
  Production should never ship with the dev path enabled — see
  Phase 8 ADR.

### Infrastructure

- Subnets segregated public/private/database; RDS + ElastiCache in
  subnets with no internet route.
- IAM least-privilege at task role (only `messaging` S3 prefix +
  specific Secrets ARNs).
- KMS envelopes: RDS, S3 (AES-256), ElastiCache transit + at-rest.
- VPC Flow Logs disabled by default — enable per environment in
  Terraform (TODO follow-up; tracked in NOTES_FOR_HUMAN.md).

### Secrets

- AWS Secrets Manager, 7-day recovery window on every secret.
- Rotation cadence + procedures in [RUNBOOK.md](./RUNBOOK.md#secret-rotation).

### Audit / observability

- CloudTrail enabled at the AWS account level (organisational).
- Phoenix request IDs included in every log line.
- CloudWatch Container Insights for ECS.
- Alarms route to SNS → email; PagerDuty integration deferred.

### Trust & safety

- Report message + block user — Phase 14 scope.
- Admin moderation panel — Phase 14 scope.
- Abuse pattern detection (mass account creation) — Phase 14 scope.

## Compliance posture

- **GDPR** — data export (machine-readable JSON of user's messages +
  metadata) and deletion (`DELETE /api/v1/me/account` cascading) are
  Phase 14 deliverables. The schema's `on_delete: :cascade` /
  `:nilify_all` settings are consistent with the deletion intent.
- **Retention** — automatic; no policy enforced beyond the user-
  initiated delete. A retention engine that purges messages older
  than N days where the conversation has opted in is a forthcoming
  feature.

## Audit cadence

- **Pen test** — yearly, by an external vendor. First run is a Phase
  14 deliverable.
- **Dependency CVE scan** — Dependabot is configured (Phase 0); CI
  fails on `high` severity from `pnpm audit` / `mix deps.audit`
  (TODO: wire `mix deps.audit` into CI).
- **OWASP ASVS / MASVS checklist** — review each phase summary
  against the relevant section of the checklist.

## Reporting a vulnerability

`security@example.com` (replace with real address pre-launch). PGP
key: TBD. Response SLA: 48 h to acknowledge, 30 d for non-critical
fixes, 7 d for critical (CVSS ≥ 7).
