# Developer Setup

## Prerequisites

Install the following tools before getting started:

| Tool           | Version       | Purpose                                 |
| -------------- | ------------- | --------------------------------------- |
| Node.js        | 20.11.1       | JavaScript runtime                      |
| pnpm           | 8.15.4        | Package manager (enforced via Corepack) |
| Elixir         | 1.19.5-otp-28 | Backend runtime                         |
| Erlang         | 28.x          | Elixir VM                               |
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

## Installing Elixir on Windows

Erlang OTP and Elixir are installed via two separate steps on Windows:

```powershell
# 1. Erlang OTP (winget package id: Erlang.ErlangOTP)
winget install --id Erlang.ErlangOTP --silent --accept-package-agreements --accept-source-agreements

# 2. Elixir precompiled (no winget package — download release zip)
mkdir -Force $env:USERPROFILE\.local\elixir
Invoke-WebRequest "https://github.com/elixir-lang/elixir/releases/download/v1.19.5/elixir-otp-28.zip" -OutFile $env:USERPROFILE\.local\elixir.zip
Expand-Archive -Path $env:USERPROFILE\.local\elixir.zip -DestinationPath $env:USERPROFILE\.local\elixir -Force
```

Add to your PATH (System or User environment variables):

- `C:\Program Files\Erlang OTP\bin`
- `%USERPROFILE%\.local\elixir\bin`

Then in a fresh terminal:

```bash
mix local.hex --force
mix local.rebar --force
mix archive.install hex phx_new 1.7.21
```

## Windows-Specific Notes

- Use Git Bash or WSL2 for shell commands
- GNU Make can be installed via `winget install GnuWin32.Make` or `choco install make`
- Ensure `core.autocrlf` is set to `input`: `git config core.autocrlf input`
- The `.husky/pre-commit` hook is tracked as executable in git (100755) even though NTFS doesn't support Unix file permissions
