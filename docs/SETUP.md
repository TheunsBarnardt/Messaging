# Developer Setup

## Prerequisites

Install the following tools before getting started:

| Tool           | Version       | Purpose                                 |
| -------------- | ------------- | --------------------------------------- |
| Node.js        | 20.11.1       | JavaScript runtime                      |
| pnpm           | 8.15.4        | Package manager (enforced via Corepack) |
| Elixir         | 1.16.2-otp-26 | Backend runtime                         |
| Erlang         | 26.2.2        | Elixir VM                               |
| Rust           | 1.76.0        | Crypto/MLS bindings                     |
| Docker         | Latest        | Local infrastructure                    |
| Docker Compose | v2+           | Service orchestration                   |
| GNU Make       | 3.81+         | Task runner                             |

Recommended: use [asdf](https://asdf-vm.com/) or [mise](https://mise.jdx.dev/) with the `.tool-versions` file at the repo root to manage language versions.

## First-Time Setup

```bash
# 1. Clone the repo
git clone <repo-url> && cd messaging

# 2. Run the bootstrap script — idempotent, safe to re-run
make setup
```

`make setup` will:

- Verify required tools are installed (pnpm, docker, docker compose; warns if asdf/mise are absent)
- Enable Corepack if pnpm is not on PATH
- Install language versions from `.tool-versions` (when asdf or mise is present)
- Run `pnpm install`
- Start local infrastructure via `docker compose`

Subsequent commands (when implemented in later phases):

```bash
make db.migrate    # run database migrations (Phase 2+)
make dev           # start all dev services
```

To stop local infrastructure: `make dev.infra.down`.
To tail logs: `make dev.infra.logs`.

## Local Infrastructure

Local dev services are managed via Docker Compose. See `infra/docker/docker-compose.dev.yml` (created in Phase 1).

| Service    | Port                       | Credentials                       |
| ---------- | -------------------------- | --------------------------------- |
| PostgreSQL | 5432                       | `messaging_dev` / `messaging_dev` |
| Redis      | 6379                       | No auth (dev only)                |
| MinIO      | 9000 (API), 9001 (Console) | `minioadmin` / `minioadmin`       |
| Mailhog    | 1025 (SMTP), 8025 (Web UI) | No auth                           |

## Windows-Specific Notes

- Use Git Bash or WSL2 for shell commands
- GNU Make can be installed via `winget install GnuWin32.Make` or `choco install make`
- Ensure `core.autocrlf` is set to `input`: `git config core.autocrlf input`
- The `.husky/pre-commit` hook is tracked as executable in git (100755) even though NTFS doesn't support Unix file permissions
