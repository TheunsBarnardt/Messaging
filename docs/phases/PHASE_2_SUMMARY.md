# Phase 2 Summary — Backend Foundation: Auth + Users

## What Was Implemented

### Task 2.1 — Phoenix project

- Generated `apps/api` via `mix phx.new api --module Messaging --app messaging --no-html --no-assets --binary-id --database postgres`
- OTP app: `:messaging`, top-level modules `Messaging.*` and `MessagingWeb.*`
- Configured to read DB credentials from `POSTGRES_*` env vars (matches `infra/docker/.env.dev`)
- `mix ecto.create && mix test` — green

### Task 2.2 — Core dependencies

Added (production, pinned by `~>` minor version per plan; lockfile pins exact):

- `guardian ~> 2.3` — JWT
- `pbkdf2_elixir ~> 2.2` — slow KDF for OTP code hashing (deviation, see below)
- `ex_phone_number ~> 0.4` — E.164 parsing/validation
- `hammer ~> 6.2` — rate limiting (ETS backend in dev/test, Redis in prod – Phase 13)
- `redix ~> 1.5` — Redis client
- `tesla ~> 1.10` — HTTP client (Twilio)
- `open_api_spex ~> 3.18` — installed but not yet wired (deferred)
- Test-only: `mox ~> 1.1`, `stream_data ~> 1.0`

Hammer requires explicit ETS-backend config — added to `config/config.exs`.

### Task 2.3 — `Messaging.Accounts` context

- Schemas: `User` (binary_id, phone_e164 unique, display_name, avatar_url) and `OtpChallenge` (binary_id, phone_e164, code_hash, expires_at, attempts, consumed_at)
- Migrations: `20260429070941_create_users`, `20260429070943_create_otp_challenges`
- Public API: `request_otp/1`, `verify_otp/2`, `get_user/1`, `get_user_by_phone/1`, `update_profile/2`, `normalize_phone/1`
- 6-digit OTPs, 5-minute TTL, max 5 attempts; consumed challenges cannot be reused
- All public functions covered by `test/messaging/accounts_test.exs` — **15 tests, 100% coverage** for `Messaging.Accounts`

### Task 2.4 — SMS adapter

- Behaviour: `Messaging.SMS.Adapter` with `send_sms/2` callback
- Concrete adapters in `lib/messaging/sms/adapters/`:
  - `Console` — dev default; logs redacted phone (`***1234`) and body
  - `Twilio` — prod adapter using Tesla; reads creds from app env; reports `:rate_limited` on 429, `{:http_status, n}` on other failures
  - Mock for tests (defined via `Mox` in `test_helper.exs`)
- Public entry: `Messaging.SMS.send_sms/2` dispatches to the configured adapter
- Wired in `config/dev.exs` (Console), `test_helper.exs` (Mock), `config/runtime.exs` (Twilio for prod)

### Task 2.5 — Auth tokens (Guardian)

- `Messaging.Auth.Guardian` implements `subject_for_token/2` and `resource_from_claims/1`
- `Messaging.Auth` public API: `issue_tokens/1`, `refresh/1`, `revoke_refresh/1`, `revoke_refresh_jwt/1`
- Access tokens — 15-minute TTL, claims `{typ: "access", sub: user_id}`
- Refresh tokens — 30-day TTL, claims `{typ: "refresh", sub, jti}`. `jti` recorded in Redis under `auth:refresh:<jti>` with TTL == token TTL
- Revocation deletes the Redis key; refresh attempts call `EXISTS` and return `{:error, :revoked}` if absent
- HS512 secret in dev (placeholder); RS256 to be introduced in Phase 13
- Tests: `test/messaging/auth_test.exs` — 7 tests

### Task 2.6 — HTTP API

Routes:

- `POST /api/v1/auth/request_otp` `{phone}` → `{challenge_id}`, rate-limited 5/15min per phone
- `POST /api/v1/auth/verify_otp` `{phone, code}` → `{access_token, refresh_token, access_expires_at, refresh_expires_at, user}`, rate-limited 5/15min per phone
- `POST /api/v1/auth/refresh` `{refresh_token}` → `{access_token, access_expires_at}`
- `POST /api/v1/auth/logout` (authed) → 204; revokes the refresh token in the body
- `GET /api/v1/me` (authed) → `{user}`
- `PATCH /api/v1/me` `{display_name, avatar_url}` (authed) → `{user}`

Plugs:

- `MessagingWeb.Plugs.AuthPipeline` — Guardian Bearer pipeline; sets `:current_user`
- `MessagingWeb.Plugs.AuthErrorHandler` — JSON 401 on auth failure
- `MessagingWeb.Plugs.RateLimit` — Hammer-backed per-action rate limit, key from JSON body field
- `MessagingWeb.FallbackController` — translates `{:error, status, payload}` tuples to JSON responses

Integration tests: `test/messaging_web/integration/auth_flow_test.exs` covers the full happy path, error cases, and rate limiting — 5 tests.

### Task 2.7 — Telemetry & structured logging

- `:telemetry.execute/3` events: `[:messaging, :accounts, :otp_requested]` (duration, result), `[:messaging, :accounts, :otp_verified]` (count, result)
- Metrics registered in `MessagingWeb.Telemetry`: counters and summaries for both events, tagged by `:result`
- JSON log formatter in prod via `config :logger, :default_formatter` in `runtime.exs`
- Phone numbers redacted in `Console` adapter (`***last4`); never logged by `Accounts` directly

### Test summary

**33 tests, 0 failures** across:

- `test/messaging/accounts_test.exs` (15)
- `test/messaging/auth_test.exs` (7)
- `test/messaging/sms/console_test.exs` (1)
- `test/messaging/sms/twilio_test.exs` (3)
- `test/messaging_web/integration/auth_flow_test.exs` (5)
- Phx.new defaults (2)

`Messaging.Accounts`, `Messaging.Accounts.User`, `Messaging.Accounts.OtpChallenge` — **100% coverage**.

## Deviations from Plan

| Deviation                                      | Reason                                                                                                                                                                                                                                                                                      |
| ---------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Elixir 1.19.5 + OTP 28 (plan: 1.16.2 + OTP 26) | These are the latest stable; OTP 26 not in winget. Plan's pinned versions weren't installable on this Windows host without significant build tooling. `.tool-versions` updated to match.                                                                                                    |
| `pbkdf2_elixir` instead of `argon2_elixir`     | Argon2 needs a C compiler (NIF). MSVC build tools are multi-GB and need admin; gcc isn't on this Windows host. PBKDF2 is pure-Elixir and security-equivalent for hashing 6-digit OTP codes (slow KDF; brute-force resistant). Linux production deploys can switch back to Argon2 trivially. |
| `phoenix_live_dashboard` retained              | Generated by `phx.new`; left in place for development tooling.                                                                                                                                                                                                                              |
| `swoosh` mailer retained                       | Generated by `phx.new`; placeholder for future email flows (account recovery, etc.).                                                                                                                                                                                                        |
| OpenAPI spec via `open_api_spex` not wired up  | Dependency added per plan, but route documentation generation not yet implemented. Plan asks for `/api/openapi.json` in dev; deferred to a follow-up task.                                                                                                                                  |
| `/metrics` Prometheus endpoint not added       | Would require `telemetry_metrics_prometheus` (extra dep). Plan asks for it but observability stack is broadly Phase 14. Telemetry events emitted; metrics defined; reporter not yet attached.                                                                                               |
| `bcrypt_elixir` not added                      | Plan listed it as alternative to Argon2; chose only one (PBKDF2).                                                                                                                                                                                                                           |
| `joken` not added                              | Plan said "Guardian OR Joken, not both. Recommend Guardian." Chose Guardian per plan recommendation.                                                                                                                                                                                        |
| HS512 secret hard-coded for dev                | Plan permits HS512 with secret-from-env until Phase 13 introduces RS256. Dev placeholder is in `config/config.exs`; prod requires `GUARDIAN_SECRET_KEY` env var.                                                                                                                            |

## What Was Deferred

| Item                                                  | When                                             |
| ----------------------------------------------------- | ------------------------------------------------ |
| OpenAPI spec generation (`open_api_spex` integration) | Phase 3 or follow-up task                        |
| Prometheus `/metrics` endpoint with IP allowlist      | Phase 14 (observability)                         |
| RS256 JWT signing (key file)                          | Phase 13 (production infra)                      |
| Hammer Redis backend                                  | Phase 13 — currently ETS, OK for single-node dev |

## Known Issues / Tech Debt

- Some Phoenix-generated test helpers (`MessagingWeb.ConnCase`) include `import Plug.Conn` etc. that emit warnings in Elixir 1.19; non-blocking.
- The dev SMS adapter (`Console`) requires the Logger level ≤ `:info` to actually print; default in `dev.exs` is fine but tests need a level override.
- `test/support/conn_case.ex` is generator-default — sandbox setup is correct for our async-false tests.
- `config :logger, :level` in test is `:warning`; SMS console test temporarily lowers it. Document if more tests need info-level logs.
- Phone number `+15551234567` is **not** valid per `ex_phone_number` (NANP rules forbid 555 NPA). Tests use `+14155552671` (the well-known Google docs example). Documented for future test authors.
- `test/messaging_web/integration/auth_flow_test.exs` clears Hammer ETS state in `setup` — required because Hammer state outlives the SQL sandbox.

## Verification

```bash
cd apps/api
mix ecto.create
mix ecto.migrate
mix test                          # 33 tests, 0 failures
mix test --cover test/messaging/accounts_test.exs   # 100% Accounts coverage
```

End-to-end smoke (with `make dev.infra` running):

```bash
mix phx.server &
curl -s -X POST http://localhost:4000/api/v1/auth/request_otp \
  -H 'content-type: application/json' \
  -d '{"phone":"+14155552671"}'
# → {"challenge_id":"..."}
# Code is logged by Console adapter; copy from server output.
curl -s -X POST http://localhost:4000/api/v1/auth/verify_otp \
  -H 'content-type: application/json' \
  -d '{"phone":"+14155552671","code":"<code>"}'
# → {access_token, refresh_token, ...}
```
