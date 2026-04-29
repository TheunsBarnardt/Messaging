# WhatsApp-Class Messaging App — Master Build Plan

**Audience:** Claude Code (or any AI coding agent), supervised by a human engineer.
**Target:** Production system supporting 2M users initially, architected to scale to 60M+.
**Total scope:** ~14 phases, ~12–18 months of human-team work. AI accelerates this but does not eliminate it.

---

## ⚠️ READ THIS FIRST — RULES THAT NEVER CHANGE

These rules apply to **every phase, every task, every file**. Violating any of them = stop and ask the human.

### R1. Phase Gates Are Hard Stops

- You execute **one phase at a time**.
- At the end of each phase there is a **HUMAN CHECKPOINT**. You stop, summarize what was done, and wait for explicit approval before starting the next phase.
- You do **not** "get ahead" by starting the next phase early. You do **not** combine phases.

### R2. Task Gates Within Phases

- Every phase is broken into numbered tasks. You execute tasks **in order**.
- After each task, run the task's **Acceptance Test** (every task has one). If it fails, fix it before moving on. If you can't fix it in 3 attempts, stop and ask.
- Do not start task N+1 until task N's acceptance test passes.

### R3. No Scope Creep — Ever

- You only implement what the current task says. If you notice something else that "should" be done, add it to `NOTES_FOR_HUMAN.md` and **keep going**. Do not silently expand scope.
- If a task seems wrong or missing context, **stop and ask** rather than guessing.

### R4. No Fake Code

- Every function you write must be either (a) fully implemented, or (b) explicitly marked `# TODO(phase-X): not implemented yet` with a reason and a phase reference.
- Do not write stubs that pretend to work. Do not write `return {"status": "ok"}` to make a test pass when the logic isn't real.
- If you can't implement something properly because of missing dependencies, **stop and ask**.

### R5. No Hallucinated APIs

- Before using any library function, verify it exists. If you're unsure, run `mix help`, `npm view`, read `node_modules/<pkg>/README.md`, or grep the source.
- If a documented API isn't behaving as expected, **read the actual source code** of the library before guessing.

### R6. Test Before You Claim Done

- Every task has an Acceptance Test. The acceptance test is a **command you actually run**, not a vibe check.
- A task is not done until the acceptance test passes from a clean shell. If the test requires services, document how to start them.

### R7. Reproducibility

- Anything that requires manual setup goes in `docs/SETUP.md`. Anything that requires environment variables goes in `.env.example`. No "it works on my machine."
- Pin all dependency versions exactly. No `^` or `~` ranges in lockfiles for production deps.

### R8. Honest Status Reporting

- At the end of each phase, write a phase summary in `docs/phases/PHASE_N_SUMMARY.md` containing:
  - What was implemented (with file paths)
  - What was deferred and why (with phase reference for when it'll be done)
  - Any deviations from the plan, with justification
  - Known issues / tech debt incurred
- Do not write summaries that sound better than reality. If something is half-done, say so.

### R9. Security Defaults

- Never commit secrets. Use `.env`, listed in `.gitignore`.
- Never log raw passwords, tokens, or message plaintext.
- Every external input is validated. Every database query uses parameterized statements.
- No `eval`. No `exec` on user input. No `Marshal.load` / `pickle.loads` on untrusted data.

### R10. Stop Conditions — Mandatory

You **must stop and ask the human** if any of the following happen:

- An acceptance test fails 3 times after fix attempts.
- A required external service (Stripe, Twilio, AWS, etc.) needs credentials you don't have.
- The plan contradicts itself or contradicts something already built.
- A task would require >500 lines of code in a single file.
- You're about to delete or rewrite something not explicitly listed in the current task.
- You discover a security issue in existing code.
- The user asks you to skip a phase or skip a test.

---

## 📐 ARCHITECTURE — LOCKED DECISIONS

These decisions are **made**. Do not re-litigate them mid-build. If you think one is wrong, raise it at a phase checkpoint.

| Layer                      | Choice                                                                            | Why                                                                                                  |
| -------------------------- | --------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| Realtime backend           | **Elixir + Phoenix** (latest stable, currently 1.7.x)                             | Proven at WhatsApp/Discord scale; per-user/per-group GenServer model maps the domain                 |
| Persistent message store   | **ScyllaDB** (production); **Postgres** (dev/MVP)                                 | Scylla is wire-compatible with Cassandra, handles fan-out writes; Postgres is fine until ~500K users |
| Metadata DB                | **PostgreSQL 16+**                                                                | Users, groups, memberships, key material, billing                                                    |
| Cache / presence / pub-sub | **Redis 7+** (cluster mode in prod)                                               | Presence TTLs, rate limiting, ephemeral state                                                        |
| Object storage             | **S3-compatible** (AWS S3 in prod, MinIO in dev)                                  | Media files, encrypted backups                                                                       |
| CDN                        | **CloudFront** (or Cloudflare)                                                    | Media delivery                                                                                       |
| Mobile                     | **React Native + Expo** (development build, not managed)                          | Single codebase, native modules where needed                                                         |
| Web client                 | **Next.js 14+ (App Router) + TypeScript**                                         | SSR for marketing, CSR for app shell                                                                 |
| Desktop                    | **Tauri** wrapping the web client                                                 | Smaller and faster than Electron                                                                     |
| E2E encryption             | **MLS** (RFC 9420) via `openmls` (Rust, FFI'd)                                    | Modern standard, scales to large groups                                                              |
| Calls                      | **LiveKit** (self-hosted SFU)                                                     | Open source, production-grade WebRTC SFU                                                             |
| Push notifications         | **APNs** (iOS) + **FCM** (Android) — direct, no wrapper                           | At our scale, wrappers add cost without value                                                        |
| Auth                       | **Phone-number based** with SMS OTP via Twilio                                    | WhatsApp parity                                                                                      |
| CI/CD                      | **GitHub Actions** + **EAS Build** (mobile) + **Fly.io** or **AWS ECS** (backend) | Standard, well-documented                                                                            |
| Observability              | **OpenTelemetry** → **Grafana Cloud** (or self-hosted Grafana stack)              | Vendor-neutral, scales                                                                               |
| Error tracking             | **Sentry**                                                                        | Universal                                                                                            |
| Feature flags              | **PostHog** (also handles product analytics)                                      | Two birds                                                                                            |

**Repo layout (monorepo):**

```
/apps
  /api          # Phoenix backend
  /mobile       # React Native app
  /web          # Next.js web client
  /desktop      # Tauri wrapper (later phase)
/packages
  /protocol     # Shared TS types for client-server protocol
  /crypto       # MLS / Signal Protocol bindings
  /ui           # Shared UI components (RN + Web via Tamagui)
/infra
  /terraform    # Cloud infrastructure
  /k8s          # Kubernetes manifests (for production scale)
  /docker       # Local dev compose files
/docs
  /phases       # Phase summaries
  /adr          # Architecture decision records
  /runbooks     # On-call runbooks
```

---

## 🗺️ PHASE OVERVIEW

| Phase | Title                                       | Approx LOC | Human Time | Gate |
| ----- | ------------------------------------------- | ---------- | ---------- | ---- |
| 0     | Repo Bootstrap & Tooling                    | ~500       | 1 day      | ✋   |
| 1     | Local Dev Infrastructure                    | ~800       | 2 days     | ✋   |
| 2     | Backend Foundation: Auth + Users            | ~3,000     | 1 week     | ✋   |
| 3     | Backend Foundation: 1:1 Messaging Core      | ~4,000     | 2 weeks    | ✋   |
| 4     | Backend Foundation: Groups                  | ~3,500     | 2 weeks    | ✋   |
| 5     | Mobile Client: Auth + Chat List + 1:1 Chat  | ~6,000     | 3 weeks    | ✋   |
| 6     | Mobile Client: Groups + Local DB + Sync     | ~5,000     | 3 weeks    | ✋   |
| 7     | Media Pipeline (images, voice notes, video) | ~4,000     | 2 weeks    | ✋   |
| 8     | E2E Encryption (MLS integration)            | ~5,000     | 4 weeks    | ✋   |
| 9     | Push Notifications (APNs + FCM)             | ~1,500     | 1 week     | ✋   |
| 10    | Web Client (Next.js, parity with mobile)    | ~6,000     | 4 weeks    | ✋   |
| 11    | Voice/Video Calls (LiveKit integration)     | ~4,500     | 4 weeks    | ✋   |
| 12    | Multi-device Sync                           | ~3,500     | 3 weeks    | ✋   |
| 13    | Production Infrastructure & Deploy          | ~2,000     | 2 weeks    | ✋   |
| 14    | Observability, Load Testing, Hardening      | ~2,000     | 2 weeks    | ✋   |

**Each ✋ is a hard stop.** Do not proceed without human approval.

---

# PHASE 0 — Repo Bootstrap & Tooling

**Goal:** A monorepo skeleton with linting, formatting, commit hooks, CI, and a working `make help`.
**Duration:** ~1 day of human time.
**Output:** Empty but well-organized repo. No app code yet.

## Tasks

### 0.1 — Initialize repo and directory structure

**Do:**

- `git init` in target directory
- Create directory structure exactly as specified in the Architecture section
- Add `README.md` with project name, one-paragraph description, and link to this plan
- Add `LICENSE` (default to `BUSL-1.1` — Business Source License — unless human specifies otherwise; ask if unsure)
- Add `.gitignore` covering: Node, Elixir, Python, Rust, macOS, Windows, IDE files, `.env`, `_build`, `deps`, `node_modules`, `.next`, `.expo`

**Do not:** Add any source code files yet.

**Acceptance test:**

```bash
test -d apps/api && test -d apps/mobile && test -d apps/web && \
test -d packages/protocol && test -d infra/docker && test -d docs/phases && \
test -f README.md && test -f LICENSE && test -f .gitignore && \
echo "PASS"
```

### 0.2 — Tooling: Node, Elixir, Rust version pinning

**Do:**

- Add `.tool-versions` (asdf format) at repo root specifying:
  - `nodejs 20.11.1`
  - `elixir 1.16.2-otp-26`
  - `erlang 26.2.2`
  - `rust 1.76.0`
  - `python 3.12.2`
- Add `.nvmrc` with `20.11.1` for environments using nvm
- Add `package.json` at repo root with `"private": true`, `"workspaces": ["apps/*", "packages/*"]`
- Use **pnpm** as the package manager: add `"packageManager": "pnpm@8.15.4"`
- Create `pnpm-workspace.yaml` mirroring the workspaces

**Do not:** Install any actual JS dependencies yet.

**Acceptance test:**

```bash
test -f .tool-versions && grep -q "nodejs 20.11.1" .tool-versions && \
test -f package.json && grep -q "\"packageManager\"" package.json && \
test -f pnpm-workspace.yaml && \
echo "PASS"
```

### 0.3 — Linters and formatters (config only, not running yet)

**Do:**

- Root `.editorconfig` with: 2-space indent, LF line endings, trim trailing whitespace, final newline
- `.prettierrc.json` with: `{"semi": true, "singleQuote": true, "trailingComma": "all", "printWidth": 100}`
- `.prettierignore` covering build outputs
- Root `eslint.config.mjs` (flat config, ESLint 9+) with TypeScript + React rules — but only enabled inside JS/TS workspaces
- For Elixir: each Elixir app will have `.formatter.exs` (Phase 2)
- For Rust: each Rust crate will have `rustfmt.toml` (Phase 8)

**Acceptance test:**

```bash
test -f .editorconfig && test -f .prettierrc.json && \
test -f eslint.config.mjs && \
echo "PASS"
```

### 0.4 — Pre-commit hooks (Husky + lint-staged)

**Do:**

- Install husky and lint-staged at repo root: `pnpm add -Dw husky lint-staged`
- Set up `.husky/pre-commit` to run `pnpm lint-staged`
- Configure lint-staged in root `package.json`:
  - `*.{ts,tsx,js,jsx}`: prettier + eslint
  - `*.{json,md,yml,yaml}`: prettier
  - `*.ex`, `*.exs`: `mix format`
  - `*.rs`: `cargo fmt`

**Acceptance test:**

```bash
test -f .husky/pre-commit && test -x .husky/pre-commit && \
grep -q "lint-staged" package.json && \
echo "PASS"
```

### 0.5 — Makefile / Justfile for common commands

**Do:**

- Create root `Makefile` with these targets (each just echoes "not implemented yet" and exits 0 — they'll be filled in by later phases):
  - `help` — list all targets with descriptions
  - `setup` — full first-time setup
  - `dev` — start all services for local dev
  - `dev.api`, `dev.mobile`, `dev.web` — start individual services
  - `test` — run all tests
  - `lint` — run all linters
  - `format` — run all formatters
  - `clean` — clean all build artifacts
  - `db.migrate`, `db.reset`, `db.seed` — database commands
- `make help` must work and print all targets with one-line descriptions

**Do not:** Implement any of the targets yet beyond `help`. They are placeholders.

**Acceptance test:**

```bash
make help | grep -q "setup" && \
make help | grep -q "dev" && \
make help | grep -q "test" && \
echo "PASS"
```

### 0.6 — GitHub Actions CI skeleton

**Do:**

- Create `.github/workflows/ci.yml` with three jobs:
  1. `lint` — runs `pnpm install --frozen-lockfile` then `make lint`
  2. `test` — runs `make test`
  3. `build` — runs `make build` (placeholder, can be no-op for now)
- All three jobs run on `push` and `pull_request` to `main`
- Use `actions/checkout@v4`, `pnpm/action-setup@v3`, `actions/setup-node@v4` with the version from `.nvmrc`
- Add `.github/dependabot.yml` for npm, github-actions, and (later) docker, mix, cargo

**Do not:** Add deployment workflows yet — that's Phase 13.

**Acceptance test:**

```bash
test -f .github/workflows/ci.yml && test -f .github/dependabot.yml && \
echo "PASS"
```

### 0.7 — Documentation skeleton

**Do:**

- `docs/SETUP.md` — first-time developer setup (will grow)
- `docs/ARCHITECTURE.md` — copy the Architecture section from this plan
- `docs/CONTRIBUTING.md` — how to contribute, how phases work, how to run tests
- `docs/adr/0001-record-architecture-decisions.md` — meta-ADR explaining the ADR process (use [Michael Nygard's template](https://github.com/joelparkerhenderson/architecture-decision-record/blob/main/locales/en/templates/decision-record-template-by-michael-nygard/index.md))
- `docs/adr/0002-monorepo-structure.md` — first real ADR
- `docs/phases/` — empty directory; `PHASE_0_SUMMARY.md` will be the first file written here

**Acceptance test:**

```bash
test -f docs/SETUP.md && test -f docs/ARCHITECTURE.md && \
test -f docs/adr/0001-record-architecture-decisions.md && \
echo "PASS"
```

### 0.8 — Phase 0 summary

**Do:**

- Write `docs/phases/PHASE_0_SUMMARY.md` per the template in R8.
- Commit everything with message `phase 0: bootstrap`.

## ✋ HUMAN CHECKPOINT — End of Phase 0

Before proceeding, the human reviews:

- [ ] Repo structure matches the plan
- [ ] All acceptance tests pass
- [ ] CI runs green on first push
- [ ] `docs/phases/PHASE_0_SUMMARY.md` is honest

Human says "proceed to Phase 1" — and only then continue.

---

# PHASE 1 — Local Dev Infrastructure

**Goal:** A single command (`make dev.infra`) brings up Postgres, Redis, MinIO, and Mailhog locally via Docker Compose. Health checks pass.
**Duration:** ~2 days.
**Output:** No application code. Just infrastructure that subsequent phases depend on.

## Tasks

### 1.1 — Docker Compose for local services

**Do:**

- Create `infra/docker/docker-compose.dev.yml` with services:
  - `postgres` — image `postgres:16-alpine`, exposed on `5432`, with healthcheck (`pg_isready`), volume `pgdata` mounted at `/var/lib/postgresql/data`
  - `redis` — image `redis:7-alpine`, exposed on `6379`, with healthcheck (`redis-cli ping`), volume `redisdata`
  - `minio` — image `minio/minio:RELEASE.2024-02-26T09-33-48Z` (pin exact tag), exposed on `9000` (API) and `9001` (console), with healthcheck on `/minio/health/live`
  - `mailhog` — image `mailhog/mailhog:v1.0.1`, exposed on `1025` (SMTP) and `8025` (web UI)
- All services on a network named `messaging-dev`
- Use environment variables from a file `infra/docker/.env.dev` (committed; dev-only credentials, clearly marked as such)
- Document credentials in `docs/SETUP.md` — they are public for local dev only

**Do not:** Add ScyllaDB yet (Phase 3). Do not add LiveKit yet (Phase 11). Do not add Kafka or any queue we haven't decided on.

**Acceptance test:**

```bash
docker compose -f infra/docker/docker-compose.dev.yml up -d && \
sleep 10 && \
docker compose -f infra/docker/docker-compose.dev.yml ps | grep -c "healthy" | grep -q "3" && \
echo "PASS" || echo "FAIL"
docker compose -f infra/docker/docker-compose.dev.yml down
```

(MinIO doesn't always report "healthy" via compose; allow `running` for it. Adjust the test accordingly but document.)

### 1.2 — Wire `make dev.infra`, `make dev.infra.down`, `make dev.infra.logs`

**Do:** Update Makefile with the three targets calling the appropriate compose commands.

**Acceptance test:**

```bash
make dev.infra && sleep 10 && make dev.infra.down && echo "PASS"
```

### 1.3 — Bootstrap script: `make setup`

**Do:**

- Implement `make setup` to:
  1. Check for required tools (asdf or mise, pnpm, docker, docker compose). If missing, print install instructions and exit 1.
  2. Run `asdf install` (or equivalent)
  3. Run `pnpm install`
  4. Run `make dev.infra`
  5. Print "Setup complete. Next: see docs/SETUP.md"
- The script must be idempotent — running it twice in a row is safe.

**Acceptance test:** Manual — fresh checkout, run `make setup`, verify all services are up. Document the steps in `docs/SETUP.md`.

### 1.4 — Seed data for MinIO bucket

**Do:**

- Add `infra/docker/init-minio.sh` that creates buckets: `media-dev`, `backups-dev`, `avatars-dev`. Make `avatars-dev` publicly readable.
- Wire it into compose as a one-shot init container that depends on `minio` being healthy.

**Acceptance test:**

```bash
make dev.infra && sleep 15 && \
docker run --rm --network messaging-dev minio/mc \
  alias set local http://minio:9000 minioadmin minioadmin && \
docker run --rm --network messaging-dev minio/mc ls local/media-dev && \
echo "PASS"
```

### 1.5 — Phase 1 summary & commit

**Do:** Write `docs/phases/PHASE_1_SUMMARY.md`. Commit as `phase 1: local dev infra`.

## ✋ HUMAN CHECKPOINT — End of Phase 1

Reviewer checklist:

- [ ] `make setup` works on a fresh clone
- [ ] All services come up healthy
- [ ] Credentials are not real secrets
- [ ] Phase summary is honest

---

# PHASE 2 — Backend Foundation: Auth + Users

**Goal:** A Phoenix app that can register a user via phone+OTP, issue a JWT, refresh tokens, and serve `/api/v1/me`. No messaging yet.
**Duration:** ~1 week.
**Output:** ~3,000 LOC. Tests pass. Coverage >80% for the auth domain.

## Tasks

### 2.1 — Generate Phoenix project

**Do:**

```bash
cd apps && mix phx.new api --no-html --no-assets --binary-id --database postgres
```

- Move generated `apps/api` contents to be at the right path. Confirm `mix.exs` is at `apps/api/mix.exs`.
- Configure `apps/api/config/dev.exs` to use Postgres credentials from Phase 1 (`infra/docker/.env.dev`).
- Add `apps/api/.formatter.exs` (Phoenix generates this) — confirm it's there.
- Add `apps/api/.tool-versions` symlink or copy from root.

**Do not:** Add any custom code yet beyond what `mix phx.new` generates.

**Acceptance test:**

```bash
cd apps/api && mix deps.get && mix ecto.create && mix test && echo "PASS"
```

### 2.2 — Add core dependencies (pinned)

**Do:** Update `apps/api/mix.exs` deps with these **exact versions** (verify each on hex.pm before adding):

- `{:guardian, "~> 2.3"}` — JWT
- `{:argon2_elixir, "~> 4.0"}` — password hashing (we may use it later for backup keys)
- `{:bcrypt_elixir, "~> 3.1"}` — alternative; pick one (recommend Argon2)
- `{:ex_phone_number, "~> 0.4"}` — phone number parsing/validation
- `{:hammer, "~> 6.2"}` — rate limiting
- `{:redix, "~> 1.5"}` — Redis client
- `{:finch, "~> 0.18"}` — HTTP client (for Twilio etc.)
- `{:joken, "~> 2.6"}` — alternative JWT lib (decide: Guardian OR Joken, not both. Recommend Guardian.)
- `{:tesla, "~> 1.10"}` — HTTP middleware (for Twilio API client)
- `{:open_api_spex, "~> 3.18"}` — OpenAPI spec generation
- Test deps: `{:mox, "~> 1.1", only: :test}`, `{:stream_data, "~> 1.0", only: :test}`

Run `mix deps.get`. Confirm clean compile.

**Decision required at this task:** Guardian or Joken? **Default to Guardian** unless human says otherwise.

### 2.3 — Domain modules: `Accounts` context

**Do:** Create the `Accounts` context with these modules and **only** these modules in this task:

- `Messaging.Accounts.User` — Ecto schema. Fields: `id` (binary_id), `phone_e164` (string, unique, NOT NULL), `display_name` (string), `avatar_url` (string, nullable), `inserted_at`, `updated_at`. Add unique index migration.
- `Messaging.Accounts.OtpChallenge` — Ecto schema. Fields: `id`, `phone_e164`, `code_hash` (Argon2 hash), `expires_at`, `attempts` (integer, default 0), `consumed_at` (nullable), timestamps.
- `Messaging.Accounts` — context module with public functions:
  - `request_otp(phone_e164)` — returns `{:ok, challenge_id}` or `{:error, reason}`. Generates 6-digit code, hashes it, stores in `OtpChallenge`, sends via SMS adapter (next task).
  - `verify_otp(phone_e164, code)` — returns `{:ok, user}` (creates user if first time) or `{:error, :invalid}` / `{:error, :expired}` / `{:error, :too_many_attempts}`.
  - `get_user(id)`, `get_user_by_phone(phone)`.
- Tests for every public function. Use `Mox` for the SMS adapter.

**Do not:** Add any controller, channel, or HTTP route yet. This is pure domain logic.

**Acceptance test:**

```bash
cd apps/api && mix test test/messaging/accounts && echo "PASS"
```

Coverage for `Messaging.Accounts` must be >80%.

### 2.4 — SMS adapter (Twilio + dev/test stubs)

**Do:**

- Define behavior `Messaging.SMS.Adapter` with callback `send_sms(to_e164, body) :: :ok | {:error, reason}`
- Implement three adapters:
  - `Messaging.SMS.Adapters.Twilio` — uses Tesla + Twilio API. Reads creds from app env.
  - `Messaging.SMS.Adapters.Console` — prints to console (dev default)
  - `Messaging.SMS.Adapters.Mock` — for tests, set up via Mox
- Configure adapter in `config/dev.exs` → Console, `config/test.exs` → Mock, `config/prod.exs` → Twilio
- Tests for the Twilio adapter mocking the HTTP layer with `Tesla.Mock`

**Acceptance test:**

```bash
cd apps/api && mix test test/messaging/sms && echo "PASS"
```

### 2.5 — Auth tokens (Guardian)

**Do:**

- Configure Guardian per its docs. Issuer: `messaging`. Algorithm: `HS512` (with secret from env) for now; switch to RS256 in Phase 13.
- Create `Messaging.Auth.Guardian` implementing `subject_for_token/2` and `resource_from_claims/1`.
- Token types:
  - `access` — TTL 15 minutes, claims `{typ: "access", sub: user_id}`
  - `refresh` — TTL 30 days, claims `{typ: "refresh", sub: user_id, jti: random}`. Store `jti` in Redis with TTL for revocation.
- Public API: `Messaging.Auth.issue_tokens(user)`, `Messaging.Auth.refresh(refresh_jwt)`, `Messaging.Auth.revoke_refresh(jti)`.
- Tests covering issue, refresh, revoke, and expired/invalid token cases.

**Acceptance test:**

```bash
cd apps/api && mix test test/messaging/auth && echo "PASS"
```

### 2.6 — HTTP API (controllers + router)

**Do:** Add these endpoints and **only** these endpoints:

- `POST /api/v1/auth/request_otp` body `{phone}` → `{challenge_id}` or 4xx
- `POST /api/v1/auth/verify_otp` body `{phone, code}` → `{access_token, refresh_token, user}` or 4xx
- `POST /api/v1/auth/refresh` body `{refresh_token}` → `{access_token}` or 401
- `POST /api/v1/auth/logout` — revokes the calling refresh token. 204.
- `GET /api/v1/me` — returns current user. Requires access token.
- `PATCH /api/v1/me` body `{display_name, avatar_url}` — updates profile.

Pipeline:

- `:api` pipeline with `Plug.Parsers`, JSON-only
- `:authed` pipeline with Guardian access token verification
- Rate limiting via `Hammer` on `request_otp` and `verify_otp` — 5 requests per phone per 15 minutes for `request_otp`, 5 attempts per challenge for `verify_otp`.

OpenAPI spec generated via `open_api_spex`. Available at `/api/openapi.json` in dev.

**Acceptance test:** End-to-end test (`apps/api/test/messaging_web/integration/auth_flow_test.exs`):

```elixir
# Should:
# - request OTP → 200 with challenge_id
# - verify OTP with mocked code → 200 with tokens
# - GET /me with access token → 200 with user
# - refresh → 200 with new access token
# - logout → 204
# - GET /me with revoked refresh → still works (access not revoked); after access expires, refresh fails
```

```bash
cd apps/api && mix test test/messaging_web && echo "PASS"
```

### 2.7 — Telemetry & structured logging

**Do:**

- Configure `:logger` with JSON formatter in prod, pretty in dev
- Add `:telemetry` handlers for: HTTP request duration, DB query duration, OTP requests, OTP failures
- Expose metrics endpoint at `/metrics` (Prometheus format) gated by IP allowlist in prod
- Do NOT log phone numbers in full — log last 4 digits only

### 2.8 — Phase 2 summary & commit

## ✋ HUMAN CHECKPOINT — End of Phase 2

Reviewer:

- [ ] Can run the full auth flow with `curl` against the dev server
- [ ] Tests pass, coverage >80% for Accounts
- [ ] No phone numbers logged in plaintext
- [ ] `docs/phases/PHASE_2_SUMMARY.md` written

---

# PHASE 3 — Backend Foundation: 1:1 Messaging Core

**Goal:** Two authenticated users can connect via WebSocket and exchange messages. Messages persist. Ordering is server-assigned and monotonic per conversation. Offline messages are queued and delivered on reconnect.
**Duration:** ~2 weeks.
**Output:** ~4,000 LOC.

## Locked design decisions for this phase

- **Transport:** Phoenix Channels over WebSocket. Topic per conversation: `conversation:{conv_id}`. Topic per user inbox: `user:{user_id}`.
- **Conversation ID:** for 1:1, deterministic — `sha256(min(user_a, user_b) || max(user_a, user_b))[:16]`. This means looking up "the conversation between A and B" is O(1) without a query.
- **Ordering:** server-assigned monotonic `seq` per conversation. Single-writer guaranteed by routing all writes for a conversation to one GenServer (per-conversation actor).
- **Storage (this phase):** Postgres only. Cassandra/Scylla migration is Phase 13. Schema designed to be Cassandra-compatible from day 1.
- **Delivery model:** fan-out on write. Two inbox rows per 1:1 message (one per participant).

## Tasks

### 3.1 — Schema migrations

**Do:** Migrations for:

- `conversations` (id binary_id, type enum `:direct | :group`, created_at, updated_at, last_message_seq bigint default 0, last_message_at timestamp)
- `conversation_members` (conversation_id, user_id, role enum, joined_at, last_read_seq, muted_until, PRIMARY KEY (conversation_id, user_id))
- `messages` (id binary_id, conversation_id, sender_id, seq bigint, body_ciphertext bytea, body_plaintext text NULL, content_type enum, created_at, edited_at NULL, deleted_at NULL). UNIQUE (conversation_id, seq).
- `message_inbox` (user_id, conversation_id, seq, message_id, delivered_at NULL, read_at NULL, PRIMARY KEY (user_id, conversation_id, seq))

`body_plaintext` is for development before E2E lands in Phase 8. Mark with comment `-- DEV ONLY, removed in Phase 8`.

### 3.2 — `Messaging.Conversations` context

- `get_or_create_direct(user_a_id, user_b_id)` — idempotent, returns conversation
- `list_for_user(user_id, opts)` — paginated, ordered by `last_message_at desc`
- `mark_read(user_id, conv_id, seq)` — updates `last_read_seq` and writes inbox `read_at`

### 3.3 — Per-conversation GenServer (`ConversationServer`)

- Registered via `Registry` keyed by conversation ID
- Started lazily by a `DynamicSupervisor` on first message
- Holds: conversation ID, current seq, recent message buffer (last 50)
- Public API: `send_message(conv_id, sender_id, body, content_type)` returns `{:ok, message}` with assigned seq.
- On message: assigns seq (atomic), persists to Postgres, writes inbox rows for all members, broadcasts on `conversation:{id}` and on each member's `user:{id}`.
- Idle timeout: 5 minutes. State is rebuilt from DB on next message.

**Critical correctness test:** spawn 100 concurrent send_message calls for the same conversation → all 100 messages persisted with seqs 1..100, no gaps, no duplicates.

### 3.4 — Phoenix Channels

- `UserSocket` authenticates via `access_token` URL param (Guardian)
- `UserChannel` (`user:{user_id}`) — auth: must match own user_id. Receives inbox notifications.
- `ConversationChannel` (`conversation:{conv_id}`) — auth: must be a member. Events: `message:new`, `message:edit`, `message:delete`, `typing:start`, `typing:stop`, `read:cursor`.
- Client → server events:
  - `message:send` payload `{client_msg_id, body, content_type}` → ack with `{server_msg_id, seq}`. `client_msg_id` is for client-side dedup.
  - `typing:start`, `typing:stop` — ephemeral, not persisted, throttled server-side to 1/sec per user per conversation.
  - `read:cursor` payload `{seq}` — calls `mark_read`.
- All payloads validated with `open_api_spex` schemas.

### 3.5 — Offline queue & sync

- On `UserChannel` join, server sends a `sync:initial` event with: `{conversations: [...], unread_counts: {...}}`.
- Client can request `sync:since` with `{conv_id, since_seq}` → server replies with messages with seq > since_seq up to a limit (200). Pagination via subsequent calls.
- Server-side: a per-user inbox cursor tracks "last delivered seq" per conversation; on connect, anything newer is candidate for sync.

### 3.6 — Idempotency

- `messages` table has unique constraint on `(conversation_id, sender_id, client_msg_id)` where `client_msg_id` is not null
- If a duplicate `client_msg_id` arrives, return the existing message instead of creating a new one. **Do not** error.

### 3.7 — Integration tests

- Two-client test: open two WebSocket connections, send messages back and forth, verify delivery, ordering, and offline queue.
- Use `Phoenix.ChannelTest` and a custom test helper that simulates a real socket lifecycle.

**Acceptance test:**

```bash
cd apps/api && mix test test/messaging/conversations test/messaging_web/channels && echo "PASS"
```

### 3.8 — Load smoke test

- Write a simple load test using `:gun` or `WebSockex` that spawns 1,000 concurrent users in 100 conversations, sends 10 messages each. Run on dev box.
- Document baseline: messages/sec, p99 latency. This is the floor we improve from later.

### 3.9 — Phase 3 summary & commit

## ✋ HUMAN CHECKPOINT — End of Phase 3

---

# PHASES 4–14 — STRUCTURE (full detail expanded as we approach each phase)

The remaining phases follow the **same exact format** as 0–3:

- Locked design decisions stated up front
- Tasks numbered, with explicit Do / Do not / Acceptance test
- Hard human checkpoint at the end
- Phase summary doc

**The reason we're not pre-writing all 14 phases in full detail right now is intentional:** real architecture decisions will be informed by what we learn in earlier phases. Pre-writing 60 pages of code-level instructions for Phase 11 right now would either be wrong or force us to follow a plan that became wrong. **At each human checkpoint, you (the human) ask Claude Code to expand the next phase to the same level of detail before starting it.**

What follows is the **outline-level commitment** for each remaining phase. When we get there, expand it into Phase-0-style detail.

### Phase 4 — Groups (backend)

- Group CRUD, membership operations as event-sourced log
- Per-group GenServer (same pattern as conversations)
- Member roles: owner, admin, member
- Invite links (token-based, expirable, revocable)
- Group settings: who can send, who can add members, message disappearing TTL
- Acceptance: 200-member group, 50 concurrent senders, no message loss, ordered correctly

### Phase 5 — Mobile: Auth + Chat List + 1:1 Chat

- Expo dev build setup with EAS
- Navigation: React Navigation 7 with native stack
- State: Zustand (avoid Redux unless team strongly prefers it)
- WebSocket: `phoenix` JS client wrapped in a typed React hook
- Local DB: op-sqlite + Drizzle ORM
- Encrypted at rest: SQLCipher via op-sqlite
- Screens: Splash, PhoneEntry, OtpEntry, ChatList, Chat, Profile, Settings
- Offline queue with retry + exponential backoff

### Phase 6 — Mobile: Groups + Local DB + Sync

- Group screens, member list, group info, invite flow
- Sync protocol implementation on mobile
- Background sync via expo-background-fetch (+ native background tasks)
- Conflict resolution UI (when needed, e.g. message edited offline)

### Phase 7 — Media Pipeline

- Upload: presigned S3 URLs, client-side compression, resumable (tus.io protocol)
- Image: HEIC→JPEG conversion, max 1920px, EXIF strip
- Video: H.264, max 720p in v1, ffmpeg pipeline server-side for thumbnails
- Voice notes: Opus codec, waveform generation client-side
- All media stored encrypted (server-side encryption is for Phase 8 — pre-encryption)

### Phase 8 — E2E Encryption (MLS)

- Integrate `openmls` Rust crate via Rustler NIF for Elixir
- Mobile: integrate libsignal-ffi or openmls-android/ios bindings
- Migrate `body_ciphertext` to be the source of truth; remove `body_plaintext` column
- Key packages, group state, welcome messages
- Per-device identity keys
- Backup of group state
- This is the longest phase — budget 4 weeks of human time minimum

### Phase 9 — Push Notifications

- APNs HTTP/2 client (token-based auth, p8 key)
- FCM HTTP v1 API
- Push fan-out worker (Oban job)
- Payload: encrypted notification (don't leak content), only sender + conv ID
- iOS Notification Service Extension to decrypt locally
- Android: data-only messages, decrypted in app

### Phase 10 — Web Client (Next.js)

- App Router, RSC for marketing, client components for app
- WebSocket via `phoenix` JS client (same as mobile)
- IndexedDB for local message store (idb library)
- Service Worker for offline shell
- Push notifications via Web Push API + VAPID
- Shared protocol package consumed from `packages/protocol`

### Phase 11 — Voice/Video Calls

- LiveKit self-hosted SFU
- 1:1 calls first, then group up to 8
- iOS CallKit integration, Android ConnectionService
- E2E encryption via insertable streams (frame-level)
- TURN servers for NAT traversal (coturn)
- Bandwidth adaptation, simulcast

### Phase 12 — Multi-device Sync

- "Linked devices" model — primary device authorizes secondaries
- Each device has its own MLS leaf node
- Message history transfer on link (encrypted, primary→secondary)
- Conflict resolution for cross-device read/typed state

### Phase 13 — Production Infrastructure

- Terraform modules for AWS (or Fly.io alternative): VPC, ECS/EKS, RDS, ElastiCache, S3, CloudFront, Route53, ACM
- Deploy ScyllaDB cluster (or use ScyllaDB Cloud)
- Migration: Postgres messages → Scylla, dual-write period, cutover
- Secrets management: AWS Secrets Manager
- Blue/green deploys
- Database backups, encrypted, tested restores
- Cost monitoring + alerts

### Phase 14 — Observability, Load Testing, Hardening

- OpenTelemetry traces end-to-end
- Grafana dashboards: connections, msg/sec, p50/p99 latency, fan-out lag, push success rate
- Distributed load test: simulate 100K concurrent users, measure capacity per node
- Chaos engineering: kill random node, kill DB primary, network partition — verify recovery
- Security audit checklist (from OWASP MASVS for mobile + ASVS for web/API)
- Penetration test (external vendor — human task to schedule)
- Privacy compliance review: GDPR data export, deletion APIs, retention policies
- Trust & Safety tooling MVP: report message, block user, admin moderation panel

---

## 📝 LIVING DOCUMENTS — UPDATED EVERY PHASE

These files exist in the repo and are updated continuously:

- `docs/phases/PHASE_N_SUMMARY.md` — written at end of each phase
- `docs/adr/NNNN-*.md` — one per architectural decision; created when made
- `NOTES_FOR_HUMAN.md` — at repo root; running list of "things I noticed but didn't fix"
- `docs/SETUP.md` — kept current
- `docs/RUNBOOK.md` — operational procedures (starts in Phase 13)
- `docs/SECURITY.md` — threat model + mitigations (starts in Phase 8)

---

## 🤖 INSTRUCTIONS TO THE AI EXECUTING THIS PLAN

You are about to begin a long, multi-phase project. Read these instructions carefully:

1. **You will execute Phase 0 first.** Do not skip ahead.
2. **Within Phase 0, do task 0.1 first.** Run its acceptance test. Only then go to 0.2.
3. **Use the Acceptance Test as the definition of done.** Not "looks right" — actually run the command.
4. **When a task says "Do not X" — do not do X.** Even if it would be slightly more convenient to do X. The plan is deliberate.
5. **At every ✋ HUMAN CHECKPOINT, fully stop.** Output the phase summary. Wait. Do not start the next phase even if the human seems silent.
6. **If the plan is ambiguous, ask.** Don't fill in the blank. Examples of good questions:
   - "The plan says to use Guardian or Joken. Which?"
   - "Phase 2 task 3 doesn't specify whether display_name is required. Required or optional?"
7. **If the plan contradicts itself or contradicts existing code, stop and ask.**
8. **Keep `NOTES_FOR_HUMAN.md` updated.** Every time you notice something out of scope ("the dependabot config probably wants security updates daily"), append a note instead of fixing it.
9. **Never silently change a locked decision.** If you think Postgres is wrong and we should use MySQL, write an ADR proposal in `NOTES_FOR_HUMAN.md` — don't just switch.
10. **Honest summaries only.** "I implemented auth but the OTP rate limit isn't actually hooked up" is correct. "Auth complete ✅" when rate limiting is missing is a lie.

Begin with Phase 0, Task 0.1. After each task: run its acceptance test, report the result, then proceed to the next task. After Phase 0 task 0.8: stop at the human checkpoint.

---

_End of master plan. Total length is intentional — clarity beats brevity for an instruction document an AI will execute._
