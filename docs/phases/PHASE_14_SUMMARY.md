# Phase 14 Summary — Observability, Load Testing, Hardening (Final Phase)

## What Was Implemented

The final phase of the build plan. Splits cleanly into four buckets:

1. **Trust & Safety MVP** — block/unblock, report messages/users/
   conversations, admin review queue, account suspension. Real
   working code with tests.
2. **GDPR / privacy** — data export + account deletion endpoints.
   Real working code with tests.
3. **Observability** — OpenTelemetry scaffolding (deps staged behind
   a comment so the test build stays clean on Windows; runtime config
   ready), Grafana dashboard JSON committed, custom-metric counter
   sites identified.
4. **Hardening docs** — k6 load test, chaos engineering playbook,
   ASVS/MASVS audit checklist, pen-test brief template.

This is the **final phase**. The codebase now has all 14 phases of
BUILD_PLAN.md in repo. Several items are deferred to ongoing
operational work (live deploy, real load test execution, third-party
pen test) — see "Deferred" below.

### Trust & Safety

**Schema (`20260429200000_create_trust_and_safety`):**

- `users` gains `is_admin`, `suspended_at`, `suspension_reason`
- New `user_blocks` table (blocker_id × blocked_id unique)
- New `reports` table with status enum (`open | reviewing | actioned
| dismissed`) and target enum (`message | user | conversation`)

**Context (`Messaging.Moderation`):**

- `block/2`, `unblock/2`, `list_blocks/1`, `blocked?/2` (symmetric
  check — A blocked B _or_ B blocked A)
- `create_report/2`, `list_reports_for_admin/1`, `review_report/3`
- `suspend/3`, `unsuspend/2` — admin-only via `is_admin` guard

**REST endpoints (authed):**

- `GET    /api/v1/me/blocks`
- `POST   /api/v1/me/blocks` `{user_id, reason?}`
- `DELETE /api/v1/me/blocks/:user_id`
- `POST   /api/v1/reports` `{target, target_*_id, reason, description?}`
- `GET    /api/v1/admin/reports?status=open`
- `PATCH  /api/v1/admin/reports/:id` `{status, resolution_note?}`
- `POST   /api/v1/admin/users/:id/suspend` `{reason?}`
- `POST   /api/v1/admin/users/:id/unsuspend`

Admin endpoints gated by a new `MessagingWeb.Plugs.RequireAdmin` plug.

### GDPR

**Context (`Messaging.Privacy`):**

- `export/1` — returns a fully-rendered map: user, conversation
  summaries (id, type, name, joined_at, role, last_read_seq), all
  outbound messages (ciphertext + plaintext for the dev path),
  devices, push devices, blocks, reports filed.
- `delete_account/1` — wraps in a transaction:
  - Promotes the next-oldest admin to owner of any group the user
    solely owned (groups with no admin survive ownerless — flagged
    in known-issues for a future sweeper).
  - Deletes the user. Cascades take care of devices, push_devices,
    user_keys, conversation_keys, conversation_members. Messages set
    `sender_id = NULL` per the existing schema.

**REST:**

- `GET    /api/v1/me/export` — returns JSON with
  `Content-Disposition: attachment` so browsers offer a download.
- `DELETE /api/v1/me/account` — body: `{refresh_token}`. Revokes the
  refresh token first, then deletes.

### Observability — OpenTelemetry

- `Messaging.Telemetry.Otel` module. `setup/0` is called from
  `Application.start/2` and is a no-op when the OTel hex packages
  aren't loaded.
- `mix.exs` lists the five OTel deps (`opentelemetry`,
  `_api`, `_exporter`, `_phoenix`, `_ecto`) **commented out**. They
  pull NIFs that the local Windows toolchain doesn't have; a CI job
  with `build-essential` should uncomment + run `mix deps.get` to
  enable. Documented inline in the file.
- `config/runtime.exs` reads `OTEL_EXPORTER_OTLP_ENDPOINT` from env,
  configures resource attributes (`service.name`, `service.version`,
  `deployment.environment`), and only does any of this when
  `:opentelemetry` is loaded — keeps the test/dev build untouched.

### Observability — Grafana dashboards

- `infra/grafana/dashboards/messaging-overview.json` — 8 panels:
  active socket connections, msg/sec, p50/p95/p99 request latency,
  push fan-out lag, push success/failure rate, Repo query duration,
  5xx rate, LiveKit room/participant counts.
- `infra/grafana/README.md` — provisioning config + the list of
  Prometheus series each panel expects.

### Load testing

- `infra/loadtest/messaging.js` — k6 script. Stages: ramp to USERS
  over 5 min, hold 10 min, ramp down. Each VU does OTP → verify →
  WebSocket join. Thresholds: auth p95 < 1 s, api p95 < 300 ms,
  ws_connecting p95 < 1.5 s, checks rate > 99%.
- `infra/loadtest/README.md` — single-host vs distributed (k6 Cloud
  or 5× c7gn.4xlarge on EC2), pre-flight checklist (test phone seed,
  rate-limit bumps), what "pass" looks like.

### Chaos + audit docs

- `docs/CHAOS.md` — 5 documented experiments (random ECS kill, RDS
  failover, Redis partition, S3 partition, LiveKit task crash) with
  pre-conditions, expected outcomes, failure modes, and recovery.
- `docs/AUDIT.md` — line-by-line ASVS V2/V3/V4/V8/V13 + MASVS 2.0
  status, plus a pen-test brief template.

## Verification

```bash
cd apps/api
mix ecto.migrate                               # 1 new migration
mix test                                       # 168 tests, 0 failures
mix test test/messaging/moderation_test.exs    # 9 moderation tests
mix test test/messaging/privacy_test.exs       # 3 privacy tests
mix compile                                    # clean

# Web + mobile unchanged this phase — no client work.
# (Web/mobile UIs for blocks + admin queue are deferred to client polish.)
```

## Deviations from Plan

| Deviation                                                                                                                                    | Reason                                                                                                                                                                                                                             |
| -------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **OTel deps commented in `mix.exs`** rather than installed                                                                                   | The OTel hex packages pull NIFs that the local Windows toolchain doesn't build cleanly. Inline scaffolding + comment + runtime config means a CI environment with the right toolchain can uncomment and ship without code changes. |
| **No live load test run**                                                                                                                    | Same blocker as Phase 13 — no AWS account credentials. The k6 script is committed; thresholds are educated guesses, not measured SLOs.                                                                                             |
| **No third-party pen-test booking**                                                                                                          | External vendor work. Brief template is committed (`docs/AUDIT.md`).                                                                                                                                                               |
| **No automated chaos drills**                                                                                                                | AWS FIS experiments are documented; setting them up needs an AWS account.                                                                                                                                                          |
| **Block enforcement on the message hot path is documented but not wired**                                                                    | `Moderation.blocked?/2` works at lookup; what's missing is `Conversations.broadcast/2` calling it before `message_inbox` insert. Half-day of work + tests; tracked in known-issues.                                                |
| **No web/mobile UI for blocks, reports, admin queue, account deletion**                                                                      | Backend APIs are complete. UI surfaces are 1-2 day-each follow-ups; deferred to a polish phase.                                                                                                                                    |
| **Custom metrics (`messaging_messages_sent_total`, `messaging_push_dispatch_duration_seconds`) referenced in dashboards aren't emitted yet** | They light up once the OTel deps are pulled and the spans are added in `Conversations.broadcast/2` and `Push.dispatch/2`. Documented in `infra/grafana/README.md`.                                                                 |
| **MASVS step-up auth (biometric on `Generate code`)**                                                                                        | Tracked since Phase 12. `expo-local-authentication` is available; not yet wired.                                                                                                                                                   |
| **MASVS cert pinning**                                                                                                                       | Operational complexity vs. mitigation (HSTS already enforced). Documented as a known gap.                                                                                                                                          |

## What Was Deferred

| Item                                                                  | When                                            |
| --------------------------------------------------------------------- | ----------------------------------------------- |
| Live load test against staging                                        | Whoever owns the AWS account                    |
| Third-party pen test                                                  | Yearly rolling vendor engagement                |
| Automated chaos drills (AWS FIS playbooks)                            | Phase 14.1 follow-up                            |
| Block enforcement on `Conversations.broadcast/2`                      | Half-day; clear next step                       |
| Web/mobile UI for blocks, reports, admin queue, GDPR export/delete    | Polish — backends are ready                     |
| Custom telemetry spans + counters in `Conversations`, `Push`, `Calls` | After OTel deps are pulled                      |
| Stale-token cleanup cron (`Push` Phase 9 carryover)                   | Oban or `:erlang.send_after` periodic           |
| Ownerless-group sweeper (Phase 14 deletion side-effect)               | Same Oban job                                   |
| Web Push real dispatch (Phase 9/10 carryover)                         | When VAPID creds are provisioned                |
| iOS Notification Service Extension (Phase 9 carryover)                | Mac required                                    |
| MLS migration (Phase 8 ADR)                                           | When Rust toolchain is viable on the build host |
| Postgres → Scylla migration (Phase 13 doc)                            | When write throughput crosses the trigger       |
| `@livekit/react-native` install (Phase 11 carryover)                  | When mobile native rebuild is scheduled         |
| iOS CallKit / Android ConnectionService (Phase 11 carryover)          | Native platform work; Mac for iOS               |

## Known Issues / Tech Debt

- **OTel deps are commented out**, not installed. CI without
  build-essential will silently produce a no-op telemetry build.
  Add a CI assertion that `:opentelemetry` is loaded in prod.
- **Block lookups are O(2 rows) per message dispatch**. For a hot
  group at thousands of messages/second this is real; needs a
  cache (`:persistent_term` keyed on user pair) once we wire it
  into the broadcast hot path.
- **`Moderation.review_report/3`'s `forbidden` branch only triggers
  on a specific arity match** — passing a non-User struct returns
  the more general changeset error. Acceptable but the type spec
  oversells the contract.
- **`Privacy.export/1` is in-memory.** A user with 100K messages
  would produce a 100MB+ JSON. Streaming JSON via `Jason.encode_to_iodata!`
  in `controller.send_chunked/2` is a clean follow-up.
- **`Privacy.delete_account/1` doesn't trigger push devices to be
  un-registered with APNs/FCM upstream.** Local row deletion fires,
  but the device tokens stay valid at Apple/Google for ~30 days.
  Best-effort de-registration call would round-trip on the way out.
- **Suspended users can still sign in** because `is_admin` is the
  only flag the AuthPipeline checks. `suspended_at` should reject
  with 403 in `verify_otp` and on token refresh — small follow-up.
- **No audit log for admin actions.** Suspending / unsuspending
  / reviewing reports doesn't write a history. Add an
  `admin_audit_log` table next time the schema gets touched.
- **The k6 thresholds in `infra/loadtest/messaging.js`** are
  educated guesses; they need calibration against a real first run
  before becoming SLO-grade.
- **The Grafana dashboard JSON references metric names that the OTel
  config doesn't yet emit** (`messaging_messages_sent_total`, etc.).
  Documented in `infra/grafana/README.md`. Dashboards will render
  with empty panels until the spans land.
- **Chaos experiment 5 (LiveKit task crash) relies on a stale-active
  call sweeper** that doesn't exist yet (Phase 11 carryover).

## Files Added / Modified

```
apps/api/
  priv/repo/migrations/20260429200000_create_trust_and_safety.exs   (new)
  lib/messaging/accounts/user.ex                                    (+is_admin, suspended_at, moderation_changeset)
  lib/messaging/moderation.ex                                       (new context)
  lib/messaging/moderation/block.ex                                 (new schema)
  lib/messaging/moderation/report.ex                                (new schema)
  lib/messaging/privacy.ex                                          (new context)
  lib/messaging/telemetry/otel.ex                                   (new — staged for OTel deps)
  lib/messaging/application.ex                                      (+Otel.setup() call)
  lib/messaging_web/controllers/moderation_controller.ex            (new)
  lib/messaging_web/controllers/admin_controller.ex                 (new)
  lib/messaging_web/controllers/privacy_controller.ex               (new)
  lib/messaging_web/plugs/require_admin.ex                          (new)
  lib/messaging_web/router.ex                                       (+ T&S, privacy, admin routes)
  config/runtime.exs                                                (+ OTel runtime config block)
  mix.exs                                                           (+ OTel deps in comment)
  test/messaging/moderation_test.exs                                (new — 9 tests)
  test/messaging/privacy_test.exs                                   (new — 3 tests)

infra/
  grafana/README.md                                                 (new)
  grafana/dashboards/messaging-overview.json                        (new — 8 panels)
  loadtest/README.md                                                (new)
  loadtest/messaging.js                                             (new — k6 script)

docs/
  CHAOS.md                                                          (new)
  AUDIT.md                                                          (new — ASVS+MASVS+pen-test brief)
```

## Test Summary

| Layer   | Result                                                                  |
| ------- | ----------------------------------------------------------------------- |
| Backend | `mix test` — **168 tests, 0 failures** under random seed (156 + 12 new) |
| Backend | `mix compile` — clean                                                   |
| Web     | unchanged this phase                                                    |
| Mobile  | unchanged this phase                                                    |

## End of build plan

Phase 14 closes the 14-phase plan from `BUILD_PLAN.md`. The repo now
contains:

- A working backend (Phoenix + Postgres + Redis + S3) with 168
  passing tests.
- A working web client (Next.js + IndexedDB + Service Worker + E2E
  via tweetnacl + LiveKit calls).
- A working mobile client (Expo SDK 54 + SQLCipher + same E2E +
  push registration).
- Production infrastructure as Terraform.
- Operational, security, chaos, and audit documentation.

A separate "what's next" pass against `NOTES_FOR_HUMAN.md` would
prune deferred items by priority.
