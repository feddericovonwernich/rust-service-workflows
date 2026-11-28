# rust-service-workflows
Reusable quality and image-publishing workflows for Rust services

This public repository is the shared quality and image-publishing source for Rust service repositories.

## Entry points

- [`docs/PLAN.md`](docs/PLAN.md) — implementation sequence and acceptance criteria.
- [`docs/superpowers/plans/2026-11-28-central-ci-workflows.md`](docs/superpowers/plans/2026-11-28-central-ci-workflows.md) — task-by-task implementation plan.
- `.github/workflows/quality.yml` — reusable quality checks for a caller.
- `.github/workflows/publish-image.yml` — reusable build, scan, and GHCR publishing pipeline.

Callers reference reusable workflows at `feddericovonwernich/rust-service-workflows/.github/workflows/<workflow>.yml@main`.

## Status

Implementation is in progress; use the plan and policy as the source of truth.
