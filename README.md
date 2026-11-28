# rust-service-workflows
Reusable quality and image-publishing workflows for Rust services

This public repository is the shared quality and image-publishing source for Rust service repositories.

## Entry points

- [`docs/PLAN.md`](docs/PLAN.md) — implementation sequence and acceptance criteria.
- [`docs/superpowers/plans/2026-11-28-central-ci-workflows.md`](docs/superpowers/plans/2026-11-28-central-ci-workflows.md) — task-by-task implementation plan.
- [`.github/workflows/ci.yml`](.github/workflows/ci.yml) — central repository self-CI for shell, fixture, schema, and workflow-security checks.
- [`.github/workflows/quality.yml`](.github/workflows/quality.yml) — reusable service quality gate.

Callers use the reusable quality workflow from a job with read-only repository access:

```yaml
jobs:
  quality:
    permissions:
      contents: read
      pull-requests: read
    uses: feddericovonwernich/rust-service-workflows/.github/workflows/quality.yml@main
```

## Status

Implementation is in progress; use the plan and policy as the source of truth.
