# rust-service-workflows
Reusable quality and image-publishing workflows for Rust services

This public repository is the shared quality and image-publishing source for Rust service repositories.

## Entry points

- [`docs/PLAN.md`](docs/PLAN.md) — implementation sequence and acceptance criteria.
- [`docs/superpowers/plans/2026-11-28-central-ci-workflows.md`](docs/superpowers/plans/2026-11-28-central-ci-workflows.md) — task-by-task implementation plan.
- [`.github/workflows/ci.yml`](.github/workflows/ci.yml) — central repository self-CI for shell, fixture, schema, and workflow-security checks.
- [`.github/workflows/quality.yml`](.github/workflows/quality.yml) — reusable service quality gate.
- [`.github/workflows/publish-image.yml`](.github/workflows/publish-image.yml) — reusable build, scan, and GHCR publisher.

Callers use the reusable quality workflow from a job with read-only repository access:

```yaml
jobs:
  quality:
    permissions:
      contents: read
      pull-requests: read
    uses: feddericovonwernich/rust-service-workflows/.github/workflows/quality.yml@main
```

Call the publisher only from `push` on `main` or `workflow_dispatch`. It derives the caller event, ref, and SHA from GitHub context; the final publisher job needs package write access:

```yaml
jobs:
  publish-image:
    permissions:
      contents: read
      packages: write
    uses: feddericovonwernich/rust-service-workflows/.github/workflows/publish-image.yml@main
```

## Status

Implementation is in progress; use the plan and policy as the source of truth. Central `main` is protected by repository ruleset `28484672`. The real reusable-workflow fixture run is deferred until the service template contains a caller; no GHCR image has been published.
