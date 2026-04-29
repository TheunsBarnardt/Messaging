#!/usr/bin/env bash
# First-time setup script. Idempotent — safe to run repeatedly.
set -euo pipefail

YELLOW=$'\033[1;33m'
GREEN=$'\033[1;32m'
RED=$'\033[1;31m'
RESET=$'\033[0m'

info()  { echo "${GREEN}[setup]${RESET} $*"; }
warn()  { echo "${YELLOW}[setup]${RESET} $*"; }
fail()  { echo "${RED}[setup]${RESET} $*" >&2; exit 1; }

# 1. Check required tools
info "Checking required tools..."

missing=0

if ! command -v pnpm >/dev/null 2>&1; then
  if command -v corepack >/dev/null 2>&1; then
    info "pnpm not in PATH; enabling Corepack"
    corepack enable
  else
    warn "pnpm not found. Install via: corepack enable, or 'npm install -g pnpm@8.15.4'"
    missing=1
  fi
fi

if ! command -v docker >/dev/null 2>&1; then
  warn "docker not found. Install Docker Desktop: https://docs.docker.com/get-docker/"
  missing=1
fi

if ! docker compose version >/dev/null 2>&1; then
  warn "docker compose v2 not found. Update Docker Desktop or install the compose plugin."
  missing=1
fi

# Version manager — asdf or mise — optional but recommended
if command -v asdf >/dev/null 2>&1; then
  VERSION_MANAGER=asdf
elif command -v mise >/dev/null 2>&1; then
  VERSION_MANAGER=mise
else
  VERSION_MANAGER=""
  warn "No version manager (asdf or mise) found. Language versions in .tool-versions will not be enforced."
  warn "  asdf: https://asdf-vm.com/  |  mise: https://mise.jdx.dev/"
fi

if [ "$missing" -eq 1 ]; then
  fail "One or more required tools are missing. Install them and re-run 'make setup'."
fi

# 2. Run version manager install
if [ -n "$VERSION_MANAGER" ]; then
  info "Installing language versions via $VERSION_MANAGER..."
  if [ "$VERSION_MANAGER" = "asdf" ]; then
    asdf install
  else
    mise install
  fi
fi

# 3. pnpm install
info "Installing JS dependencies (pnpm install)..."
pnpm install --frozen-lockfile || pnpm install

# 4. Bring up local infrastructure
info "Starting local infrastructure (docker compose)..."
docker compose -f infra/docker/docker-compose.dev.yml --env-file infra/docker/.env.dev up -d

info "Setup complete. Next: see docs/SETUP.md"
