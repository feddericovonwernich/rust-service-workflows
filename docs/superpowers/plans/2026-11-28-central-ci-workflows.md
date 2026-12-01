# Central CI Workflows Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox syntax for tracking.

**Goal:** Deliver the public reusable quality gate and GHCR publication workflows used by the Rust service template.

**Architecture:** A single central shell quality-gate script runs against a caller checkout and emits source-revision-keyed evidence. Reusable GitHub workflows call that gate; the publish workflow builds and scans before handing the image to a separate least-privilege package-write job.

**Tech Stack:** GitHub Actions reusable workflows, Bash, pinned Rust quality tools, OCI tooling, JSON Schema, GitHub Container Registry.

**Spec:** `../../PLAN.md` and `../../QUALITY-POLICY.md`.

## Global Constraints

- Callers reference this repository's reusable workflows at `feddericovonwernich/rust-service-workflows/.github/workflows/<workflow>.yml@main`.
- PRs run quality only; main pushes and selected-branch `workflow_dispatch` run quality, build, smoke-test, scan, and publish.
- Image name: `ghcr.io/feddericovonwernich/<service-repo>`.
- Main tags are `main` and `sha-<full-sha>`; branch dispatch tags are `branch-<slug>-<full-sha>` and `sha-<full-sha>`, never `main`.
- Slug normalization: lowercase; replace runs outside `[a-z0-9_.-]` with `-`; trim hyphens; truncate to 50 characters.
- Coverage strictly above 80%; mutation score at least 80%.
- HIGH/CRITICAL dependency or image findings fail; lower severities are reported.
- License allowlist is MIT, Apache-2.0, BSD-2-Clause, BSD-3-Clause, ISC, Zlib, Unicode-3.0; unknown and strong-copyleft fail absent an auditable expiring exception.
- PR/quality jobs have no package-write permission; only final publishing job has `packages: write`.
- Central `main` requires PRs and CI checks, no human approval, no direct pushes or force pushes. Rules are configured in GitHub, outside workflow YAML.
- Use full commit SHAs for GitHub Actions; pin all tool versions in `QUALITY-POLICY.md` or checked-in lock/config files.
- Central repo self-checks are mutable alongside workflow code; this residual risk is accepted and documented in `QUALITY-POLICY.md`.

---

### Task 1: Pin quality tools and policy details

**Files:**
- Modify: `docs/QUALITY-POLICY.md`
- Modify: `docs/PLAN.md`

**Interfaces:**
- Produces: exact tool/action versions, required check names, and exception record fields consumed by all later tasks.

- [ ] Review current stable versions and compatibility of the Rust toolchain, coverage/mutation tools, dependency/license scanners, image scanner/SBOM tool, actionlint, shellcheck, and GitHub Actions used by the workflow.
- [ ] Pin actions by full commit SHA and tools by exact version; record source/version and invocation in `QUALITY-POLICY.md`.
- [ ] Define the exception record as package/component, license or advisory ID, reason, approving owner, compensating controls, and expiry; reject malformed/expired records.
- [ ] Define stable required status-check names for central ruleset configuration.
- [ ] Review `docs/QUALITY-POLICY.md` against the global constraints and remove any conflicting or unselected defaults.

**Verification:**
- Read the policy file and confirm every selected threshold, tag, permission, license, exception field, and pinned version is explicit; no runtime tests apply to this documentation-only task.

---

### Task 2: Implement the shared quality gate and evidence schema

**Files:**
- Create: `scripts/quality-gate`
- Create: `schemas/quality-evidence.schema.json`
- Create: `tests/quality-gate.sh`
- Create: `tests/fixtures/quality-service/` minimal service fixture
- Modify: `.github/workflows/ci.yml` in Task 3 only; do not create it here.

**Interfaces:**
- Consumes: policy and exact tool pins from Task 1.
- Produces: executable `scripts/quality-gate <service-checkout>`; nonzero on any required check/evidence failure. JSON evidence records source revision, lockfile/toolchain identity, check results, test/coverage/mutation outputs, contract/architecture results, security findings, and SBOM reference.

- [ ] Write fixture behavior tests first: successful gate emits valid revision-keyed evidence; missing checkout/tool, failing command, invalid exception, expired exception, and absent required evidence all fail nonzero.
- [ ] Run `bash tests/quality-gate.sh`; confirm the behavior tests fail before the gate exists.
- [ ] Implement the smallest fail-closed Bash gate that runs the commands in `QUALITY-POLICY.md` against the passed checkout and writes evidence to a caller-selected output path.
- [ ] Validate output with the checked-in JSON Schema; do not count absent reports as successful checks.
- [ ] Run `bash -n scripts/quality-gate`, ShellCheck at its pinned version, and `bash tests/quality-gate.sh`; all pass.
- [ ] Keep secrets out of evidence and logs; do not grant or request package-write permissions from this script.

---

### Task 3: Add self-CI, tag logic, and reusable quality workflow

**Files:**
- Create: `.github/workflows/ci.yml`
- Create: `.github/workflows/quality.yml`
- Create: `scripts/image-tags`
- Create: `tests/image-tags.sh`
- Modify: `README.md`
- Modify: `docs/QUALITY-POLICY.md`
- Create: `scripts/check-exception-review`
- Create: `tests/check-exception-review.sh`

**Interfaces:**
- Consumes: gate command/evidence schema from Task 2.
- Produces: deterministic `scripts/image-tags <event> <ref> <full-sha>`; reusable quality workflow with read-only `contents`/`pull-requests` access, no GHCR write, and PR-only maintainer approval enforcement for exception-file changes.

- [ ] Write image-tag tests for `main`, punctuation/Unicode branch names, slug truncation, and branch dispatch; assert no branch case returns the `main` alias. Write exception-review tests for no changed file, no approval, stale-head approval, non-owner approval, and valid owner approval on the latest PR head.
- [ ] Run `bash tests/image-tags.sh` and `bash tests/check-exception-review.sh`; confirm the behavior tests fail before implementation.
- [ ] Implement the tag function exactly as the global constraints specify and run its tests.
- [ ] Add central self-CI that runs Bash syntax checks, ShellCheck, all fixture test scripts, JSON Schema validation, actionlint, and workflow/security static analysis.
- [ ] Add reusable `quality.yml` using `workflow_call`; check out caller service source and the full central repository at `main` into a separate path so the gate's script, JSON Schema, and central deny policy are available together; invoke `scripts/quality-gate` with the caller checkout and evidence path. On PR events, invoke `scripts/check-exception-review` with read-only GitHub API access only when `.quality-exceptions.json` changed; require the repository owner's APPROVED review on the current PR head and match each record's `approving_owner`; fail closed on API errors. Ordinary code changes require no reviewer.
- [ ] Pin every action by full commit SHA; ensure caller PR jobs have only `contents: read` and `pull-requests: read`, cannot publish images, and receive no `packages: write`.
- [ ] Run all central self-CI commands locally and verify workflow YAML with actionlint.

---

### Task 4: Add least-privilege image build, scan, and publish workflow

**Files:**
- Create: `.github/workflows/publish-image.yml`
- Create: `tests/publish-image.sh`
- Modify: `docs/QUALITY-POLICY.md`
- Modify: `README.md`

**Interfaces:**
- Consumes: `quality.yml` and `scripts/image-tags` from Task 3.
- Produces: reusable `workflow_call` publisher that derives event/ref/SHA exclusively from the caller's GitHub context, with no caller-controlled source-identity inputs; rejects unsupported events/refs before quality or publishing. Only the final package-write job receives `packages: write`.

- [x] Build the caller's OCI image after quality passes, smoke-test it, scan for HIGH/CRITICAL findings, and generate an SBOM.
- [x] Transfer image archive plus SHA-256 and expected loaded-image ID from the build job; the publish job verifies both before push, then queries the GHCR manifest digest and records it in evidence.
- [x] Restrict publish tags to the output of `scripts/image-tags`; main event is the only path that can set `main`.
- [x] Configure the central workflow to rerun quality before any build/publish; accept only push to `main` or `workflow_dispatch` on a branch. Template callers trigger it on main pushes or `workflow_dispatch`; PRs must not call the publisher.
- [x] Grant `packages: write` only to the final publishing job; all other jobs use minimum read permissions.
- [x] Run actionlint and behavior tests; assert PR/ref mismatches fail before quality, exact tags come from `scripts/image-tags`, only publish has package-write, and the digest comes from a validated GHCR manifest query.

---

### Task 5: Configure GitHub rules and verify end to end

**Files:**
- Modify: `docs/QUALITY-POLICY.md`
- Modify: `README.md`
- GitHub settings: `feddericovonwernich/rust-service-workflows` ruleset

**Interfaces:**
- Consumes: stable required check names from Task 1 and workflows from Tasks 3–4.
- Produces: protected central `main` and recorded verification evidence.

- [x] Configure `main` to require PRs and the central CI status checks, with no approval requirement, no direct push, and no force push.
- [x] Verify the actual GitHub ruleset settings; document that self-checks remain mutable alongside workflows and that this residual risk was accepted.
- [ ] Run the quality workflow against a minimal Rust fixture and inspect the evidence artifact. (Deferred with user approval until the template contains a service caller.)
- [x] Use fixture contract tests to verify branch-dispatch tags, publish-only package-write permission, and GHCR query-to-evidence digest flow; do not perform a live GHCR publication in this central-repository task.
- [x] Update this plan's checkboxes and `docs/QUALITY-POLICY.md` with verified results; do not claim an end-to-end workflow run without observed GitHub output.
