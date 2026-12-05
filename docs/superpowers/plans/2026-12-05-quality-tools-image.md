# Quality Tools Image Implementation Plan

> **For agentic workers:** Use the approved spec and execute the tasks in order. Keep the template rerun paused until the published digest is integrated.

**Goal:** Replace repeated installation of quality tools with a shared, digest-pinned image for CI and pre-commit.

**Architecture:** The central repository builds and verifies an image independently of its own published image; a central Docker wrapper runs the existing gate against mounted service files. The template hook and reusable quality workflow invoke that wrapper.

**Tech Stack:** Bash, Docker, GitHub Actions, GHCR, Rust 1.100.0.

**Spec:** `docs/superpowers/specs/2026-12-05-quality-tools-image-design.md`.

## Global constraints

- Keep existing quality policies, evidence, diagnostics, and integration tests; mutation testing remains separate.
- Exact tool versions and checksum requirements are in the spec and `docs/QUALITY-POLICY.md`.
- PR builds never publish; only the publication job gets package-write access.
- Runtime uses a reviewed immutable GHCR digest; missing Docker or image is an error, not a host fallback.
- Host Docker access is necessary for Testcontainers and gives code control of the host; use isolated CI runners and document the local trust boundary.
- Never change `importaciones-os`; do not rerun the template until integration is complete.

## Task 1: Candidate image and independent publication

**Files:** create `Dockerfile.quality-tools`, `.github/workflows/quality-tools-image.yml` and a focused image smoke script; update central CI asset tests and quality policy.

**Contract:** The candidate image provides all spec-pinned versions and system dependencies. CI builds it on PR, checks versions, runs generated-service/Testcontainers smoke coverage, scans it and retains an SBOM. A main push builds and validates independently, transfers the verified image to a package-write-only job, publishes to GHCR, and records its registry digest. Preserve image identity between verification and publication, following `.github/workflows/publish-image.yml`.

- [ ] Add a failing focused check that invokes each required tool's version command inside the candidate and reports mismatches. Use the version commands already in `.github/workflows/quality.yml`, plus `cargo +1.100.0 generate --version`.
- [ ] Build a Dockerfile using the existing pinned installation commands and checksum checks; compile the Cargo tools once at build time. Supply writable Cargo and HOME locations for arbitrary host UID/GID.
- [ ] Add an independent image workflow using pinned Actions. In PR runs execute the version check, a generated template smoke with real Docker-backed integration, Trivy severity gate, and SBOM generation; do not publish.
- [ ] On main, publish only the verified image from a separate least-privilege job. Record the registry manifest digest for promotion; ensure failure cannot publish an unverified image.
- [ ] Run the focused image/version and integration smoke checks and Actionlint/ShellCheck. Record actual duration and errors.

## Task 2: Digest-pinned shared wrapper

**Files:** create `scripts/run-quality` and `tests/run-quality.sh`; modify `scripts/quality-gate` only if necessary to preserve its existing interface.

**Contract:** `scripts/run-quality <service> <evidence>` runs the gate with central policies, checkout, Git identity, output and logs mounted; propagates gate status, source revision and live output; uses a single checked-in image digest; exposes the Docker daemon for Testcontainers; makes output writable to the caller. It never forwards credentials or falls back to host tools.

- [ ] Write focused shell tests using a fake `docker` executable that capture invocation and assert the digest, service and evidence mounts, UID/GID, explicit Docker access, source-revision forwarding, and failure exit propagation. Assert a missing Docker command fails.
- [ ] Implement the wrapper and necessary container paths. Preserve paths used by Testcontainers for host daemon bind mounts; support network/address discovery for the runner and local Docker. Restrict forwarded environment values and mount policy files read-only.
- [ ] Run `bash tests/run-quality.sh`, `bash tests/quality-gate.sh`, ShellCheck and a real generated-service integration through the candidate image. Verify caller-owned output and an actual failing gate log.

## Task 3: Promote digest and integrate callers

**Files:** modify `.github/workflows/quality.yml`, central tests and `docs/QUALITY-POLICY.md`; modify the template's `.githooks/pre-commit` and its relevant hook tests, plus `scripts/verify-template` if it invokes the changed interface.

**Contract:** CI and hook fetch the same central wrapper and immutable digest. Template packaging and generation use the prebuilt image. Existing exception-review, evidence and diagnostic artifact behavior remain intact. The caller is never required to install or compile the quality tools.

- [ ] Publish the verified bootstrap image using Task 1; obtain its actual GHCR manifest digest. Verify the package is public and the digest is pullable without registry credentials.
- [ ] Add regression tests for normal-service and generated-template CI flows and the template hook, including generation, source-revision identity, exception-review behavior, failure artifacts, and use of the central wrapper.
- [ ] Set the wrapper's pin to that verified digest. Replace quality workflow tool installation with wrapper-based execution; move template packaging and generation into the image, preserving artifact paths. Update the template hook and all direct quality-gate callers for a clean cutover.
- [ ] Run the focused wrapper, workflow and template tests, static linting, and a real generated-service Testcontainers smoke. Measure image pull plus setup separately from gate time.
- [ ] After the central changes are merged and the template uses the merged workflow, rerun the template PR. If `dependency_policy` fails, inspect the streamed output and uploaded diagnostics and fix the actual cause without weakening the policy.
