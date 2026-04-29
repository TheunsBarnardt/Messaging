#!/usr/bin/env bash
# Wrapper used by lint-staged to format staged Elixir files.
# Skips silently if `mix` is not on PATH (common on Windows hosts that don't
# have Erlang/Elixir installed). The CI lint job is responsible for
# enforcing formatting in those cases.
set -euo pipefail

if ! command -v mix >/dev/null 2>&1; then
  # Try common Windows install paths before giving up.
  for cand in \
    "/c/Program Files/Erlang OTP/bin" \
    "$HOME/.local/elixir/bin"; do
    if [ -d "$cand" ]; then
      PATH="$PATH:$cand"
    fi
  done
fi

if ! command -v mix >/dev/null 2>&1; then
  echo "[mix-format-staged] mix not found; skipping" >&2
  exit 0
fi

# Run mix format scoped to apps/api so the project's .formatter.exs is used.
# Translate absolute Windows paths back to repo-relative for mix.
repo_root="$(git rev-parse --show-toplevel)"
files=()
for raw in "$@"; do
  rel="${raw#$repo_root/}"
  rel="${rel#$repo_root\\}"
  files+=("$rel")
done

# Group files under apps/api/ and run mix format from there.
api_files=()
for f in "${files[@]}"; do
  case "$f" in
    apps/api/*)
      api_files+=("${f#apps/api/}")
      ;;
  esac
done

if [ ${#api_files[@]} -gt 0 ]; then
  ( cd apps/api && mix format "${api_files[@]}" )
fi
