# Notes for Human

Running list of observations made during development that are out of scope for the current task.

## Phase 0

- **GNU Make on Windows:** Installed via `winget install GnuWin32.Make` (v3.81). The binary is at `C:\Program Files (x86)\GnuWin32\bin\make.exe`. You may need to add this to your system PATH permanently. Chocolatey install failed due to a stale lock file at `C:\ProgramData\chocolatey\lib\995c915eb7cf3c8b25f2235e513ef8ca0c75c3e7` — removing that file and running `choco install make` from an elevated shell would install a newer version.

- **Dependabot config:** Consider enabling `security-updates` with daily interval for critical packages. Currently set to weekly for all ecosystems.

- **ESLint config references uninstalled packages:** `eslint.config.mjs` imports `@eslint/js` and `typescript-eslint` which aren't installed yet. This is intentional (config-only in Phase 0), but running `eslint` directly will fail until those deps are added.

- **pnpm version gap:** System Node.js is 20.19.5 but `.tool-versions` pins 20.11.1. Corepack handles pnpm version correctly, but Node version alignment should happen before Phase 5 (mobile client).

## Phase 2

- **Argon2 → PBKDF2 swap:** The plan recommends `argon2_elixir` for OTP code hashing. Argon2 ships as a C NIF that needs MSVC build tools (multi-GB, admin install) or gcc. Neither is on this Windows host, so we substituted `pbkdf2_elixir` (pure Elixir, security-equivalent for slow KDF use cases). Production deploys on Linux can switch back to Argon2 by changing the dep in `mix.exs` and the two `Pbkdf2.hash_pwd_salt/1` and `Pbkdf2.verify_pass/2` call sites in `lib/messaging/accounts.ex`.

- **Elixir/OTP version drift:** Plan pinned Elixir 1.16.2 + OTP 26.2.2; we're on 1.19.5 + OTP 28.5 (latest). Winget doesn't carry the pinned versions on Windows. Should be fine for the foreseeable future, but if you ever want to roll back, install via [Erlang Solutions binaries](https://www.erlang-solutions.com/downloads/) or run mix in a Docker container based on `hexpm/elixir:1.16.2-erlang-26.2.2-alpine-3.18.4`.

- **Erlang+Elixir not in PATH by default:** I installed Erlang to `C:\Program Files\Erlang OTP\bin` (winget) and Elixir to `%USERPROFILE%\.local\elixir\bin` (precompiled zip). For mix commands to work in fresh terminals, add both to your system PATH permanently. Right now I prefix every command with `export PATH="$PATH:/c/Program Files/Erlang OTP/bin:$HOME/.local/elixir/bin"`.

- **OpenAPI spec deferred:** Plan asks for `/api/openapi.json` exposure via `open_api_spex`. The dep is installed but not wired into the router. Doing it properly means defining schemas for every request/response. Considered scope creep for Phase 2; should fit naturally into Phase 3 alongside Channel payload schemas.

- **Prometheus metrics endpoint deferred:** Plan asks for `/metrics` with IP allowlist. We emit telemetry events and have summary/counter metrics defined in `MessagingWeb.Telemetry`, but no Prometheus reporter is attached. Add `telemetry_metrics_prometheus` and forward to `Plug.Telemetry.MetricsPrometheus` in Phase 14 (observability).

- **Hammer in production:** Currently using ETS backend (single-node only). For multi-node prod, switch to `Hammer.Backend.Redis` in `runtime.exs` once Phase 13 brings up the prod Redis cluster.

- **Test phone number:** `+15551234567` is **not** a valid number per `ex_phone_number` (NANP rules forbid 555 NPA). Tests use `+14155552671`. Future phase 3+ tests should reuse this.
