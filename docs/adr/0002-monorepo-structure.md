# 2. Monorepo Structure

Date: 2025-04-29

## Status

Accepted

## Context

The project spans multiple languages and runtimes:

- **Elixir/Phoenix** for the real-time backend
- **TypeScript/React Native** for the mobile client
- **TypeScript/Next.js** for the web client
- **Rust** for cryptographic bindings (MLS/openmls)

We need to decide whether to use a monorepo or multiple repositories.

## Decision

Use a single monorepo with pnpm workspaces for JavaScript/TypeScript packages. The repo structure is:

```
/apps       — deployable applications (api, mobile, web, desktop)
/packages   — shared libraries (protocol, crypto, ui)
/infra      — infrastructure configs (terraform, k8s, docker)
/docs       — documentation, ADRs, runbooks
```

Non-JS projects (Elixir, Rust) live in the same repo but are managed by their own build tools (Mix, Cargo).

## Consequences

- **Positive:** Atomic cross-package changes, single CI pipeline, shared tooling and linting, easier dependency management between packages.
- **Positive:** Shared protocol types between client and server via `packages/protocol`.
- **Negative:** Repo size will grow; need disciplined use of `.gitignore` and build caching.
- **Negative:** CI must be smart about which jobs to run based on changed files (optimization for later phases).
