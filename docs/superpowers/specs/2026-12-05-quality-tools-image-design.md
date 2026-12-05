# Prebuilt quality-tools image

## Goal and scope

Build a shared, publicly readable GHCR image containing the pinned quality tools so pull-request CI and local pre-commit do not install or compile those tools on every run. The central `rust-service-workflows` repository owns the image, build workflow, digest pin, and wrapper. The service template invokes the central wrapper; `importaciones-os` is unchanged. Mutation testing remains a separate manual workflow and is not part of the regular image or quality gate.

A generic tools image cannot precompile each service's dependencies: services have different lockfiles. Preserve Cargo download caches where practical, but do not introduce cross-service compiled-artifact caching until per-check timing justifies it.

## Image

Include Rust 1.100.0 with rustfmt, Clippy and LLVM tools; cargo-llvm-cov 0.9.2; cargo-deny 0.22.2; arch-lint-cli 0.11.0; cargo-generate 0.26.0; buf 1.76.0; oasdiff 1.41.0; Trivy 0.76.2; jq 1.8.2; and check-jsonschema 0.36.0. Buf 1.76.0 replaces the originally selected 1.75.0 because the latter embeds a vulnerable `golang.org/x/net`. Include the ordinary system tools needed by the gate, template packaging, Git, and service builds. Install Cargo tools with locked dependencies and verify published checksums for downloaded release binaries. Check every pinned version in the built image. Maintain the central quality policy as the authoritative version inventory.

## Execution and security

One central wrapper selects a single immutable GHCR image digest and runs the central quality gate in a container. The reusable quality workflow and local pre-commit both call that wrapper. The hook fetches the central scripts and therefore requires Docker locally. Run template packaging checks and cargo-generate with the image's tools as well; generated services and ordinary service checkouts must both work.

Mount service source, central scripts and the evidence output so the existing gate can find its policy and schemas and the host can upload reports. Run with the invoking user's UID/GID where practical, making generated files writable by the user. Preserve source-revision identity, Git metadata, check exit statuses, live output, elapsed timing, evidence, and failure-log artifacts. Pass only required environment values; do not mount credentials or forward secrets. Mount Cargo download caches separately where practical. Missing Docker, unavailable image, missing tools, and failed checks fail closed; never fall back to host-installed tools.

Integration tests use Testcontainers. Provide access to the host Docker daemon and configure host networking/address discovery so containers started by tests are reachable from the quality container. CI uses an isolated GitHub-hosted runner; locally the developer runs trusted service code against their own daemon. Docker daemon access grants effective control of its host: this wrapper is not a sandbox and must not be represented as one.

## Build, publish and pin

Pull requests changing the image build it, verify all tool versions, run a representative generated-service smoke test including a real Testcontainers-backed integration test, and scan the candidate without publishing it. On merge to central main, a dedicated workflow independently builds, validates and scans the image, produces an SBOM, and publishes to public GHCR; only the publishing job has package-write permission. The image build and publication workflow must not depend on the currently pinned quality-tools image, so an unusable image can be repaired.

The wrapper references an immutable image digest, never a floating tag. After publishing, promote the verified digest in a reviewed central change. Bootstrap the first image by publishing it before switching the wrapper to its digest. Keep the previous digest available for rollback. The reusable workflow and pre-commit hook use the same central pin.

## Verification and rollout

Verify that all pinned tools report the intended versions; wrapper tests preserve successful and failing gate exit statuses, logs, and evidence; generated files are user-writable; and the generated service's real Testcontainers integration test succeeds. Verify that CI and the hook resolve the same immutable digest, and that image scanning and publication succeed. Measure image pull plus setup time against the prior tool-install time, separately from service compilation and gate execution. Maintain the existing coverage, architecture, security and exception policies; no checks are skipped.

Do not rerun the template PR until the image is published and integrated into the central workflow. After integration, rerun the template quality check and investigate any dependency-policy failure using its streamed output and diagnostics artifact.
