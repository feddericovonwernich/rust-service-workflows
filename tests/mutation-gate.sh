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

printf 'mutation-gate tests passed\n'
