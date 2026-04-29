# Phase 0 Summary — Repo Bootstrap & Tooling

## What Was Implemented

### Task 0.1 — Repo & Directory Structure

- Initialized git repo with `core.autocrlf input` (Windows CRLF protection)
- Created full monorepo directory tree with `.gitkeep` files:
  - `apps/api`, `apps/mobile`, `apps/web`, `apps/desktop`
  - `packages/protocol`, `packages/crypto`, `packages/ui`
  - `infra/terraform`, `infra/k8s`, `infra/docker`
  - `docs/phases`, `docs/adr`, `docs/runbooks`
- `README.md`, `LICENSE` (MIT), `.gitignore`

### Task 0.2 — Tooling Version Pinning

- `.tool-versions` (asdf format): Node 20.11.1, Elixir 1.16.2-otp-26, Erlang 26.2.2, Rust 1.76.0 (Python removed — see Deviations)
- `.nvmrc`: 20.11.1
- `package.json`: private monorepo root with pnpm@8.15.4 via `packageManager` field
- `pnpm-workspace.yaml`: apps/_ and packages/_

### Task 0.3 — Linters & Formatters Config

- `.editorconfig`: 2-space indent, LF, tab override for Makefile
- `.prettierrc.json`: semi, singleQuote, trailingComma all, printWidth 100
- `.prettierignore`: build outputs and lockfiles
- `eslint.config.mjs`: ESLint 9+ flat config, TS + React rules scoped to JS/TS workspaces

### Task 0.4 — Pre-commit Hooks

- Installed husky 9.1.7, lint-staged 16.4.0, prettier 3.8.3 as devDependencies
- `.husky/pre-commit` runs `pnpm lint-staged`
- lint-staged config in `package.json` for JS/TS, JSON/MD/YAML, Elixir, Rust files

### Task 0.5 — Makefile

- Placeholder targets: help, setup, dev, dev.api, dev.mobile, dev.web, test, lint, format, clean, build, db.migrate, db.reset, db.seed
- `make help` is self-documenting (grep-based)

### Task 0.6 — GitHub Actions CI

- `.github/workflows/ci.yml`: lint, test, build jobs on push/PR to main
- `.github/dependabot.yml`: npm + github-actions weekly updates

### Task 0.7 — Documentation Skeleton

- `docs/SETUP.md`: prerequisites, first-time setup, local infra credentials, Windows notes
- `docs/ARCHITECTURE.md`: locked decisions table and repo layout
- `docs/CONTRIBUTING.md`: phase workflow, branch strategy, testing
- `docs/adr/0001-record-architecture-decisions.md`: meta-ADR
- `docs/adr/0002-monorepo-structure.md`: monorepo decision

## Deviations from Plan

| Deviation                                      | Reason                                                                                                                                                                             |
| ---------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| MIT license instead of BUSL-1.1                | Human requested open source license                                                                                                                                                |
| Added `build` target to Makefile               | Task 0.6 CI references `make build` but Task 0.5 didn't list it                                                                                                                    |
| Installed prettier alongside husky/lint-staged | Prevents pre-commit hook failure at commit time (lint-staged runs prettier on staged files)                                                                                        |
| GNU Make 3.81 (via winget) instead of latest   | Chocolatey install failed due to lock file + admin requirements; winget installed GnuWin32 Make 3.81. `make` must be added to PATH manually: `/c/Program Files (x86)/GnuWin32/bin` |
| Removed Python 3.12.2 from `.tool-versions`    | The plan listed Python but no phase 0–14 has a concrete Python dependency. Removed to avoid misleading contributors. Will add back in the specific phase that introduces it.       |

## What Was Deferred

| Item                                                | Phase                                                  |
| --------------------------------------------------- | ------------------------------------------------------ |
| Elixir `.formatter.exs`                             | Phase 2 (per plan)                                     |
| Rust `rustfmt.toml`                                 | Phase 8 (per plan)                                     |
| ESLint dependencies (typescript-eslint, @eslint/js) | Phase 5+ when JS/TS code is written                    |
| Dependabot for docker, mix, cargo ecosystems        | Later phases when those ecosystems have files to track |

## Known Issues / Tech Debt

- `test -x .husky/pre-commit` fails on Windows/NTFS (filesystem doesn't support Unix executable bits). The git index correctly tracks the file as 100755. Husky v9 works correctly regardless.
- GNU Make 3.81 is quite old (2006). Consider upgrading when tooling stabilizes. The self-documenting `help` target works with 3.81.
- Node.js version on this machine is 20.19.5 but plan pins 20.11.1. Not blocking for Phase 0 (no JS code executes) but should be aligned for Phase 5+.
- pnpm devDependency versions use `^` ranges (pnpm default). Plan rule R7 says "pin all dependency versions exactly" for production deps. These are dev-only deps so `^` is acceptable, but noted for awareness.
