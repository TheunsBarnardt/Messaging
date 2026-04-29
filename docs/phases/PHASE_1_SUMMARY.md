# Phase 1 Summary — Local Dev Infrastructure

## What Was Implemented

### Task 1.1 — Docker Compose

- `infra/docker/docker-compose.dev.yml` with four services on the `messaging-dev` network:
  - **postgres** — `postgres:16-alpine`, port 5432, healthcheck via `pg_isready`, named volume `pgdata`
  - **redis** — `redis:7-alpine`, port 6379, healthcheck via `redis-cli ping`, named volume `redisdata`
  - **minio** — `minio/minio:RELEASE.2024-02-26T09-33-48Z`, ports 9000/9001, healthcheck via `mc ready local`, named volume `miniodata`
  - **mailhog** — `mailhog/mailhog:v1.0.1`, ports 1025/8025 (no healthcheck — image lacks tooling)
- `infra/docker/.env.dev` with dev-only credentials (committed; clearly marked as such)

### Task 1.2 — Make targets

- `make dev.infra` — start all services
- `make dev.infra.down` — stop and remove
- `make dev.infra.logs` — tail logs from all services

### Task 1.3 — Bootstrap script

- `scripts/setup.sh` — idempotent first-time setup
  - Verifies pnpm, docker, docker compose; warns about missing asdf/mise
  - Auto-enables Corepack if pnpm is not in PATH
  - Runs `asdf install` or `mise install` if available
  - Runs `pnpm install --frozen-lockfile`
  - Brings up local infrastructure
- `make setup` calls the script
- `docs/SETUP.md` updated to describe the new flow

### Task 1.4 — MinIO bucket seeding

- `infra/docker/init-minio.sh` — creates `media-dev`, `backups-dev`, `avatars-dev` buckets and makes `avatars-dev` publicly readable
- One-shot `minio-init` container in compose, depends on minio being healthy, uses `minio/mc:RELEASE.2024-03-03T00-13-08Z`
- Idempotent: existing buckets are detected and skipped

## Deviations from Plan

| Deviation                                                                    | Reason                                                                                                                                          |
| ---------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------- |
| MinIO healthcheck uses `mc ready local` instead of `curl /minio/health/live` | The pinned MinIO image does not include `curl` or `wget`. `mc` is bundled in the image and is the official MinIO healthcheck tool.              |
| Setup logic in `scripts/setup.sh` instead of inline in Makefile              | Make is poor at conditional shell logic; a bash script is more readable and testable. The Makefile target is a one-liner that calls the script. |

## What Was Deferred

| Item                                              | Phase               |
| ------------------------------------------------- | ------------------- |
| ScyllaDB                                          | Phase 13 (per plan) |
| LiveKit                                           | Phase 11 (per plan) |
| Database migrations / `db.migrate` implementation | Phase 2             |

## Known Issues / Tech Debt

- MinIO image is pinned to a 2-year-old release. The image emits a warning on startup. Upgrade is straightforward but should be a deliberate decision since the on-disk format may differ.
- The `.env.dev` file is committed. Credentials are intentionally public for local dev only. Production credentials will live in AWS Secrets Manager (Phase 13).
- `make setup` requires bash (not just make). On Windows, this means Git Bash or WSL2.

## Verification

All acceptance tests pass:

- 1.1 — `docker compose up -d` brings up 3 healthy services + mailhog
- 1.2 — `make dev.infra && make dev.infra.down` succeeds
- 1.3 — `make setup` runs cleanly on a developer machine, idempotent on re-run
- 1.4 — `mc ls local/` shows `avatars-dev`, `backups-dev`, `media-dev`
