# Contributing

## How This Project Works

This project is built in **phases** (see [BUILD_PLAN.md](../BUILD_PLAN.md)). Each phase has numbered tasks executed in order, with acceptance tests for each task and a human checkpoint at the end.

### Rules

1. Execute one phase at a time. Do not skip ahead.
2. Within a phase, execute tasks in order. Run the acceptance test after each.
3. No scope creep — only implement what the current task specifies.
4. No fake code — every function is either fully implemented or marked `TODO(phase-X)`.
5. Test before claiming done.

## Development Workflow

### Branch Strategy

- `main` — stable, all acceptance tests pass
- `phase-N` — work-in-progress for phase N (merged to main at checkpoint)
- Feature branches off `phase-N` for individual tasks if needed

### Running Tests

```bash
make test
```

### Linting & Formatting

```bash
make lint
make format
```

Pre-commit hooks (Husky + lint-staged) run automatically on `git commit`.

### Adding Dependencies

- All dependency versions must be pinned exactly
- No `^` or `~` ranges for production dependencies
- Verify library APIs exist before using them

## Architecture Decision Records

Significant decisions are recorded in `docs/adr/`. Use the template in `docs/adr/0001-record-architecture-decisions.md`.

## Setup

See [docs/SETUP.md](SETUP.md) for first-time developer setup.
