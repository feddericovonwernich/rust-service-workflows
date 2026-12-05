# Central workflow repository plan

## Goal

Build `feddericovonwernich/rust-service-workflows`, the public source of the reusable quality gate and OCI publish workflow consumed by Rust service repositories. The quality-gate script is also the single source fetched by local pre-commit hooks.

## Approved constraints

- Callers reference reusable workflows at `feddericovonwernich/rust-service-workflows/.github/workflows/<workflow>.yml@main`.
- Pull requests run quality only. Pushes to `main` and `workflow_dispatch` on a selected branch run quality again, build, smoke-test, scan, and publish.
- Publishing identity: `ghcr.io/feddericovonwernich/<service-repo>`.
- Main publishes `main` and `sha-<full-sha>`. Branch dispatch publishes `branch-<slug>-<full-sha>` and `sha-<full-sha>`, never `main`.
- Slug: lowercase; replace runs outside `[a-z0-9_.-]` with `-`; trim hyphens; truncate to 50 characters.
- PR and quality jobs have no package-write permission. Only the final package-publish job has `packages: write`.
- Coverage must be strictly greater than 80%; the manually triggered mutation workflow requires a score of at least 80%.
- High/critical dependency or image findings fail; lower severities are reported.
- License allowlist: MIT, Apache-2.0, BSD-2-Clause, BSD-3-Clause, ISC, Zlib, Unicode-3.0. Unknown and strong-copyleft licenses fail unless an explicit, auditable, expiring exception is approved.
- Central `main` requires PRs and central CI checks, but no human approval; direct pushes and force-pushes are disabled. Branch rules live in GitHub settings, not workflow YAML.
- Accepted risk: workflow code and its self-checks share a repository, so a faulty change can weaken its own checks. Static workflow/security analysis and externally configured branch rules reduce but do not eliminate this risk.
- Exact compatible tool/action versions are pinned before implementation and recorded in `QUALITY-POLICY.md`; do not use floating action tags.

The completed policy pinning task fixes the tools and GitHub Action commits, the exception evidence contract, the required central status-check names, and the full-report/high-critical-only vulnerability gate consumed by later tasks.

## Work plan

1. **Pin tools and complete policy (complete).** `QUALITY-POLICY.md` records compatible stable Rust/tool releases, full GitHub Action commit SHAs, required invocations, exception evidence fields, central ruleset check names, and unfiltered dependency/image findings with only HIGH/CRITICAL severity failures.
2. **Implement the shared quality gate.** Add `scripts/quality-gate`, accepting a service checkout path. It runs the repository's formatter, check/build, clippy, tests, Testcontainers integration tests, coverage, contract, architecture, dependency/license/security checks, and emits revision-keyed JSON evidence. Mutation testing is performed by the separate manually triggered workflow, not this gate. Fail closed on missing tools, missing evidence, network failure, or nonzero checks.
3. **Test the quality gate.** Add a small fixture service plus deterministic tests for argument handling, failed checks, missing evidence, and successful evidence. Validate license and security exception expiry behavior.
4. **Add central self-CI.** `.github/workflows/ci.yml` checks shell scripts and workflow YAML, runs fixture behavior tests, validates the JSON schema, and performs static workflow/security analysis. Configure required status-check names in GitHub rulesets.
5. **Add reusable quality workflow.** `.github/workflows/quality.yml` checks out the caller service, fetches the central gate from `main`, and executes it read-only. Declare minimal permissions and no package-write token.
6. **Add reusable image workflow.** `.github/workflows/publish-image.yml` runs quality, builds and smoke-tests the OCI image, scans it and produces an SBOM, transfers image data plus checksum/digest to a separate package-write job, verifies the transfer, then publishes only allowed tags. Branch dispatch must never assign the `main` alias.
7. **Configure branch rules.** Set PR-only `main`, required central CI checks, no required reviewer, no direct/force pushes. Record the settings and accepted risk in this repository's docs.
8. **Verify end to end.** Exercise the workflows against a minimal Rust fixture and a disposable branch dispatch; confirm permissions, evidence, tag names, scan behavior, and that branch dispatch cannot move `main`. Do not publish a business-service image.

## Acceptance

- All plan tasks complete and reviewed.
- Both reusable workflows are callable from another repository at `@main`.
- PR caller runs quality without image publishing or package-write permission.
- Main and branch-dispatch publishing use only their approved tags and isolate write permission to the final job.
- Local pre-commit can fetch and execute the exact central quality-gate script; fetch failure is a hard failure.
- CI evidence is machine-readable, source-revision keyed, and fails when required checks/evidence are missing.
