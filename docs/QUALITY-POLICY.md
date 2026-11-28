# Quality policy

This file is the versioned policy consumed by the reusable quality workflow and the local pre-commit bootstrap. Tool versions and workflow action SHAs must be pinned here or in the relevant lock/config file before implementation.

## Required checks

- `cargo fmt --all -- --check`
- `cargo check --locked`
- `cargo build --locked --release`
- `cargo clippy --all-targets --locked -- -D warnings`
- `cargo test --locked`
- Line coverage over production Rust code: strictly greater than 80%.
- Mutation score for production crates: at least 80%.
- PostgreSQL and RabbitMQ integration tests using Testcontainers, including duplicate delivery, recovery, dead-letter, and redrive paths.
- OpenAPI and Protobuf schema validation plus backward-compatibility checks.
- Hexagonal/DDD dependency-boundary analysis; violations and analyzer failures fail the gate.
- Dependency advisory and image scans; HIGH/CRITICAL findings fail, lower severities are reported.
- SBOM and machine-readable evidence keyed by source revision and, for images, image digest.

## License policy

Allow MIT, Apache-2.0, BSD-2-Clause, BSD-3-Clause, ISC, Zlib, and Unicode-3.0. Block unknown and strong-copyleft licenses unless an explicit exception is approved. Exceptions must include the affected package/component, license or advisory identifier, reason, approving owner, compensating controls where relevant, and an expiry date. Expired or malformed exceptions fail the gate; exceptions never silently suppress findings.

## Workflow permissions and publication

- Pull-request workflows run quality only and have no package-write permission.
- Only the final image publication job receives `packages: write`.
- Main image tags: `main`, `sha-<full-sha>`.
- Selected-branch dispatch tags: `branch-<slug>-<full-sha>`, `sha-<full-sha>`; never publish `main` from a branch dispatch.
- Branch slug: lowercase; replace runs outside `[a-z0-9_.-]` with `-`; trim hyphens; truncate to 50 characters.
- Branch-dispatch artifacts are unreviewed development builds, not releases.

## Governance

Central `main` requires a pull request and required CI status checks. No human approval is required; direct pushes and force-pushes are disabled. The ruleset is configured outside this repository. A required check in this repository can be weakened with its workflow code, so central workflow changes carry accepted residual risk; CI includes static workflow/security analysis and fixture tests.
