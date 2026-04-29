# 1. Record Architecture Decisions

Date: 2025-04-29

## Status

Accepted

## Context

We need to record the architectural decisions made on this project so that future contributors (and AI agents) can understand the reasoning behind choices without re-litigating settled decisions.

## Decision

We will use Architecture Decision Records (ADRs), as described by Michael Nygard in his [blog post](https://cognitect.com/blog/2011/11/15/documenting-architecture-decisions).

ADRs are stored in `docs/adr/` and numbered sequentially (`NNNN-short-title.md`). Each ADR contains:

- **Title** — descriptive, numbered
- **Date** — when the decision was made
- **Status** — Proposed, Accepted, Deprecated, or Superseded
- **Context** — the forces at play
- **Decision** — what we decided
- **Consequences** — what happens as a result

## Consequences

- All significant architectural decisions will be documented in this directory.
- Decisions are immutable once accepted — they can be superseded by a new ADR but not edited.
- The `docs/adr/` directory serves as a log of the project's architectural evolution.
