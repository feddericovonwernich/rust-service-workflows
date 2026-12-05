# Separate Mutation Testing Workflow Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Remove mutation testing from PR and pre-commit gates while preserving the 80% threshold in an explicitly triggered workflow.

**Architecture:** Keep the current central quality gate as the fast shared path. Extract mutation analysis and score enforcement into a central script called by a reusable `workflow_call`; the template adds a `workflow_dispatch` caller so a user selects the service branch to analyze.

**Tech Stack:** Bash, GitHub Actions, JSON Schema, jq 1.8.2, Rust 1.100.0, cargo-mutants 27.1.0, cargo-generate.

**Spec:** `docs/superpowers/specs/2026-12-05-separate-mutation-workflow-design.md`

## Global Constraints

- No mutation execution or cargo-mutants installation in PR quality or pre-commit checks.
- Manual mutation analysis keeps the production mutation score threshold at 80% or higher.
- Pin Rust 1.100.0, cargo-mutants 27.1.0, and checksum-verified jq 1.8.2.
- Keep reusable workflow references at `@main`, action references SHA-pinned, and permissions read-only.
- Preserve existing tool/error behavior for the fast quality checks; do not change image publishing.
- Make changes only in `rust-service-workflows` and `rust-service-template`; never edit `importaciones-os`.

---

### Task 1: Make the shared quality gate mutation-free

**Files:**
- Modify central `tests/quality-gate.sh`
- Modify central `scripts/quality-gate`
- Modify central `schemas/quality-evidence.schema.json`
- Modify central `.github/workflows/quality.yml`
- Modify central `docs/QUALITY-POLICY.md`

**Produces:** The existing quality gate succeeds without the `cargo mutants` subcommand and emits valid evidence without a mutation result. The schema still accepts old valid evidence containing the optional `mutation` property.

- [ ] **Step 1: Write the failing quality-gate fixture assertion**

In `tests/quality-gate.sh`, make the fake Cargo command fail if the quality gate invokes `mutants`:

```bash
  mutants)
    printf '%s\n' 'unexpected cargo mutants invocation' >&2
    exit 97
    ;;
```

Update the successful-evidence assertion to require coverage and no mutation result:

```bash
.checks.coverage.line_percent == 81 and
(.checks | has("mutation") | not) and
```

Keep the existing real-schema validation. Also validate legacy version-1 evidence with the optional mutation field:

```bash
jq '.checks.mutation = {status:"passed", report:"target/cargo-mutants/outcomes.json", score:80}' \
  "$evidence" > "$TMP/legacy-evidence.json"
"$VALIDATOR" --schemafile "$ROOT/schemas/quality-evidence.schema.json" \
  "$TMP/legacy-evidence.json" >/dev/null || fail 'legacy mutation evidence was rejected'
```

- [ ] **Step 2: Run the test and observe the expected failure**

Run: `bash tests/quality-gate.sh`
Expected: FAIL because the current central gate calls `cargo mutants --version` and the fixture rejects the invocation.

- [ ] **Step 3: Remove mutation execution from the shared gate**

In `scripts/quality-gate`, remove the mutation score helper if no longer used, the cargo-mutants version requirement, the `cargo mutants` run/report/threshold checks, and the mutation key from emitted evidence. Keep all other checks and failure evidence unchanged.

In `schemas/quality-evidence.schema.json`, remove `mutation` from the success-required checks array while retaining the optional `mutation` property and its existing definition.

In `.github/workflows/quality.yml`, remove only cargo-mutants installation and version verification. Keep jq, coverage, dependency, architecture, contract, and security tools installed.

Update `docs/QUALITY-POLICY.md`: keep the cargo-mutants pin and 80% threshold, but state that mutation is run through the separate manual workflow rather than the fast quality gate.

- [ ] **Step 4: Run the quality-gate test**

Run: `bash tests/quality-gate.sh`
Expected: PASS; the fixture's `mutants` branch is never called, emitted evidence has no `checks.mutation`, and both evidence shapes validate against schema version 1.

---

### Task 2: Extract the dedicated mutation gate

**Files:**
- Add central `scripts/mutation-gate`
- Add central `tests/mutation-gate.sh`

**Produces:** One script that validates the service checkout, runs the pinned Cargo mutation command, validates its report, and fails below the existing threshold.

- [ ] **Step 1: Write fixture tests before the script**

Add `tests/mutation-gate.sh`; create `$tools` and a fresh temporary service checkout for each scenario. The fake Cargo executable accepts only `+1.100.0`, returns exact versions for `--version` and `mutants --version`, writes reports for statuses 0, 2, and 3, returns 4 without a report for a broken baseline, and returns 1 for an unexpected command failure:

```bash
#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
GATE="$ROOT/scripts/mutation-gate"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
expect_failure() { if "$@"; then fail "expected failure: $*"; fi; }
setup_service() {
  service="$TMP/$1"
  mkdir -p "$service"
  : > "$service/Cargo.toml"
  : > "$service/Cargo.lock"
}
tools="$TMP/tools"
mkdir -p "$tools"
cat > "$tools/cargo" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[[ ${1-} == +1.100.0 ]] || exit 90
shift
case ${1-} in
  --version) printf 'cargo 1.100.0\n' ;;
  mutants)
    shift
    if [[ ${1-} == --version ]]; then
      printf 'cargo-mutants 27.1.0\n'
    elif [[ ${MUTATION_BASELINE_FAILED-} == 1 ]]; then
      exit 4
    elif [[ ${MUTATION_COMMAND_FAIL-} == 1 ]]; then
      exit 1
    elif [[ ${MUTATION_MISSING_REPORT-} == 1 ]]; then
      mkdir -p target/cargo-mutants
    elif [[ ${MUTATION_MALFORMED_REPORT-} == 1 ]]; then
      mkdir -p target/cargo-mutants
      printf '{' > target/cargo-mutants/outcomes.json
    else
      mkdir -p target/cargo-mutants
      printf '{"mutation_score":%s}\n' "${MUTATION_SCORE:-80}" > target/cargo-mutants/outcomes.json
      if [[ ${MUTATION_TIMEOUT-} == 1 ]]; then exit 3; fi
      if [[ ${MUTATION_SURVIVORS-} == 1 ]]; then exit 2; fi
    fi
    ;;
  *) exit 92 ;;
esac
EOF
cat > "$tools/rustc" <<'EOF'
#!/usr/bin/env bash
[[ ${1-} == +1.100.0 && ${2-} == --version ]] || exit 1
printf 'rustc 1.100.0\n'
EOF
cat > "$tools/jq" <<'EOF'
#!/usr/bin/env bash
if [[ ${1-} == --version ]]; then printf 'jq-1.8.2\n'; else exec /usr/bin/jq "$@"; fi
EOF
chmod +x "$tools/cargo" "$tools/rustc" "$tools/jq"
run_gate() { env PATH="$tools:/usr/bin:/bin" "$@" "$GATE" "$service"; }
```

Run each scenario against a fresh service directory:

```bash
setup_service caught
run_gate MUTATION_SCORE=80
setup_service survivors
run_gate MUTATION_SURVIVORS=1 MUTATION_SCORE=80
setup_service timeout
run_gate MUTATION_TIMEOUT=1 MUTATION_SCORE=80
setup_service low-score
if output=$(run_gate MUTATION_SURVIVORS=1 MUTATION_SCORE=79 2>&1); then fail '79% mutation score passed'; fi
grep -Fq 'mutation-threshold' <<< "$output" || fail 'low score failed for the wrong reason'
setup_service baseline-failure
expect_failure run_gate MUTATION_BASELINE_FAILED=1
setup_service command-failure
expect_failure run_gate MUTATION_COMMAND_FAIL=1
setup_service malformed-report
expect_failure run_gate MUTATION_MALFORMED_REPORT=1
setup_service missing-report
expect_failure run_gate MUTATION_MISSING_REPORT=1
```

Statuses 0, 2, and 3 at score 80 must succeed; status 2 below threshold and statuses 1 and 4 must fail. Invalid and missing reports must fail. The test must not invoke real Cargo mutation analysis.


- [ ] **Step 2: Run the new test and observe the expected failure**

Run: `bash tests/mutation-gate.sh`
Expected: FAIL because `scripts/mutation-gate` does not exist yet.

- [ ] **Step 3: Implement the minimum mutation-gate script**

Implement `scripts/mutation-gate <service-checkout>` using the pinned Cargo/Rust and jq checks, writing the cargo-mutants report under `target/cargo-mutants` and its log under `target/quality`. Require `Cargo.toml` and `Cargo.lock`; run the same workspace/all-features command used by the old gate and capture its status. Accept statuses 0, 2, and 3 as report-bearing outcomes; treat status 4 as baseline failure and every other nonzero status as a command failure. Require a valid outcomes report, parse the production mutation score, and accept only score `>= 80`. Keep the script independent of `scripts/quality-gate` so callers can run it without the full suite.

- [ ] **Step 4: Run mutation-gate tests**

Run: `bash tests/mutation-gate.sh`
Expected: PASS when score is 80 for statuses 0, 2, and 3; expected failures are asserted for score 79, status 4, unexpected status 1, and invalid/missing reports.

---

### Task 3: Add the central reusable mutation workflow

**Files:**
- Add central `.github/workflows/mutation.yml`
- Modify central `.github/workflows/ci.yml`
- Modify central `docs/QUALITY-POLICY.md`

**Produces:** A reusable workflow that can run only mutation analysis against the caller service revision.

- [ ] **Step 1: Add the reusable workflow**

Create `.github/workflows/mutation.yml` with `on: workflow_call`, `permissions: contents: read`, and a single Ubuntu job. Pin checkout and upload-artifact actions to the repository's existing SHA pins. Check out the caller repository at `${{ github.sha }}` into `service` and this repository at `main` into `central`. Install jq 1.8.2 with its published checksum, Rust 1.100.0, and cargo-mutants 27.1.0; validate each exact version. Run `central/scripts/mutation-gate "$GITHUB_WORKSPACE/service"`. Upload `service/target/cargo-mutants` and `service/target/quality/mutation.log` as an artifact with `if: always()` and `if-no-files-found: warn`.

- [ ] **Step 2: Include the new script in central shell checks**

In `ci.yml`, add `scripts/mutation-gate` to the `find` predicate that collects extensionless executable scripts for `bash -n` and ShellCheck. The existing `find tests -name '*.sh'` already includes `tests/mutation-gate.sh`. Update the ShellCheck tool list in `docs/QUALITY-POLICY.md` to include `scripts/mutation-gate` and `tests/mutation-gate.sh`.

- [ ] **Step 3: Run central workflow static checks**

Run `actionlint -color` and `zizmor --pedantic .github/workflows` with the pinned versions. Expected: both pass, including the new reusable workflow.

---

### Task 4: Add the template's manual workflow and document the split

**Files:**
- Add template `.github/workflows/mutation.yml`
- Modify template `tests/template-packaging.sh`
- Modify template `README.md`
- Modify template `docs/DESIGN.md`

**Produces:** Generated services expose a manual Actions workflow; routine PR checks and pre-commit remain mutation-free.

- [ ] **Step 1: Add a generated-output packaging assertion**

Extend `tests/template-packaging.sh` to generate a fixture with the same arguments as `scripts/verify-template`:

```bash
mkdir -p "$TMP/generated"
cargo generate --path "$ROOT" --destination "$TMP/generated" --name inventory-api \
  --define service_name=inventory-api \
  --define service_slug=inventory-api \
  --define repository_owner=feddericovonwernich
generated="$TMP/generated/inventory-api"
[[ -f "$generated/.github/workflows/mutation.yml" ]] ||
  fail 'generated service omitted the manual mutation workflow'
grep -Fq 'workflow_dispatch:' "$generated/.github/workflows/mutation.yml" ||
  fail 'generated mutation workflow is not manually triggered'
grep -Fq 'rust-service-workflows/.github/workflows/mutation.yml@main' \
  "$generated/.github/workflows/mutation.yml" ||
  fail 'generated mutation workflow does not call central workflow main'
```

- [ ] **Step 2: Run the packaging test and observe the expected failure**

Run: `bash tests/template-packaging.sh`
Expected: FAIL because the template does not yet contain the manual mutation workflow.

- [ ] **Step 3: Add the manual caller workflow**

Create template `.github/workflows/mutation.yml` with only `workflow_dispatch`, `permissions: contents: read`, and a job using `feddericovonwernich/rust-service-workflows/.github/workflows/mutation.yml@main` with `contents: read`. Do not add a `pull_request` trigger.

- [ ] **Step 4: Update maintainer documentation**

In `README.md`, explain that PR and pre-commit checks omit mutations and that maintainers can select the `mutation` workflow in Actions and choose a branch to run it. In `docs/DESIGN.md`, keep the pinned tool versions and threshold but distinguish mutation evidence from required fast-gate evidence.

- [ ] **Step 5: Run the template packaging test**

Run: `bash tests/template-packaging.sh`
Expected: PASS; generated output contains the dispatch-only caller workflow and central reusable-workflow reference.

---

### Task 5: Verify both repositories without running real mutation analysis

**Files:** No further changes unless a check fails.

Before running `tests/quality-gate.sh`, install the pinned validator exactly as central CI does:

```bash
python3 -m pip install --disable-pip-version-check check-jsonschema==0.36.0 PyYAML==6.0.2
mkdir -p /tmp/omp-tools/check-jsonschema-bin
ln -sf "$(command -v check-jsonschema)" /tmp/omp-tools/check-jsonschema-bin/check-jsonschema
```

- [ ] Run all central fixture tests: `for test in tests/*.sh; do bash "$test"; done` from the central worktree. Expected: all pass; the test fakes exercise mutation-gate edge cases without running cargo-mutants.
- [ ] Run central ShellCheck, `actionlint -color`, and `zizmor --pedantic .github/workflows` with the pinned versions. Expected: no shell or workflow errors.
- [ ] Run `bash tests/template-packaging.sh` and `actionlint -color .github/workflows/mutation.yml` from the template worktree. Expected: both pass.
- [ ] Confirm the active PR run remains canceled; do not dispatch the new mutation workflow during verification.
