# Separate Mutation Testing Workflow Design

## Status

Approved in chat on 2026-12-05, including the cargo-mutants exit-code clarification.

## Problem

The central `scripts/quality-gate` runs the full `cargo-mutants` analysis. Both the reusable PR quality workflow and the template's pre-commit hook invoke that same script, so routine checks pay the cost of mutation testing. The central quality workflow also installs `cargo-mutants` on every run, and the quality evidence schema currently requires a mutation result.

## Goals

- Keep pull-request and pre-commit quality checks useful without running or installing `cargo-mutants`.
- Make mutation testing explicitly triggerable for a selected service revision through GitHub Actions.
- Preserve the pinned Rust and `cargo-mutants` versions and the existing minimum 80% production mutation score.
- Retain machine-readable mutation outcomes as a downloadable workflow artifact.

## Non-goals

- Do not lower or remove the mutation-score threshold.
- Do not schedule mutation testing or make it a required PR check.
- Do not change other quality checks, image publishing, or service behavior.
- Do not change `importaciones-os`.

## Design

### Fast quality gate

The central reusable `.github/workflows/quality.yml` continues to run on callers' PR events. Remove `cargo-mutants` installation and version verification from its setup. The shared `scripts/quality-gate` no longer requires the tool, executes mutation analysis, or emits mutation results. The template pre-commit hook continues to fetch and run that same central script, so local pre-commit also becomes mutation-free without a separate hook implementation.

The version-1 quality-evidence schema will make the `mutation` check optional by removing it from the success-required check list. Keep the optional mutation property and its definition so existing version-1 evidence containing a valid mutation result remains schema-valid. A normal quality run omits that property.

### Manual mutation workflow

Add a central reusable `.github/workflows/mutation.yml` (`workflow_call`) that checks out the caller service at the calling run's revision and the central workflows repository at `main`. Install only the pinned Rust 1.100.0 toolchain, `cargo-mutants` 27.1.0, and checksum-verified `jq` 1.8.2, then invoke a new `scripts/mutation-gate` against the caller service. Treat cargo-mutants exit codes 0, 2 (missed mutants), and 3 (timeouts) as report-bearing outcomes; compute the production mutation score and fail below 80%. Fail when status 4 reports a broken baseline, on invalid or missing reports, and on every other cargo-mutants exit code. Upload the outcomes report and log as workflow artifacts, including when the gate fails after producing them.

Add `.github/workflows/mutation.yml` to the Rust service template with only `workflow_dispatch`; it calls the central reusable mutation workflow at `@main`. The Actions branch selector chooses the service revision. The workflow has read-only repository permissions and does not publish images or run on pull requests.

### Evidence and failure behavior

The regular quality artifact records only checks actually run by the fast gate. Mutation outcomes are a separate artifact attached to the manual workflow run; that run's commit SHA identifies the analyzed source revision. A successful manual run means the report was valid and the existing 80% threshold passed. Missed mutants and timeouts are scored from the report; baseline failures, invalid/missing reports, and unexpected cargo-mutants errors fail the manual workflow.

### Files and tests

Central workflows repository:

- Modify `.github/workflows/quality.yml`, `scripts/quality-gate`, `schemas/quality-evidence.schema.json`, `docs/QUALITY-POLICY.md`, and `tests/quality-gate.sh`.
- Add `.github/workflows/mutation.yml`, `scripts/mutation-gate`, and `tests/mutation-gate.sh`.
- Update central workflow lint/security checks as needed; existing CI runs shell tests, actionlint, and zizmor.

Rust service template:

- Add `.github/workflows/mutation.yml` as the manual caller.
- Update `README.md` and `docs/DESIGN.md` to distinguish the PR/pre-commit quality gate from manual mutation testing.
- Extend `tests/template-packaging.sh` to verify the manual workflow is included in generated services.

Behavioral tests must prove that the fast gate succeeds without invoking or requiring the `cargo mutants` subcommand and omits mutation evidence. Mutation-gate tests must prove that exit codes 0, 2, and 3 are evaluated using their reports and the 80% threshold, while exit code 4, unexpected exit codes, invalid reports, and missing reports fail. Template packaging and central workflow lint/security checks must cover both caller and reusable workflow definitions.

## Consequences

Routine PR and pre-commit checks avoid mutation-test runtime and tool installation. Mutation score remains enforced when explicitly requested, but it no longer blocks or automatically evaluates every PR. Teams must run the manual workflow when they need mutation-quality evidence for a revision.
