#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
GATE="$ROOT/scripts/quality-gate"
FIXTURE="$ROOT/tests/fixtures/quality-service"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

expect_failure() {
  if "$@"; then
    fail "expected failure: $*"
  fi
}

setup_service() {
  local name=$1 service
  service="$TMP/$name"
  cp -R "$FIXTURE" "$service"
  git -C "$service" init -q
  git -C "$service" config user.email fixture@example.invalid
  git -C "$service" config user.name fixture
  git -C "$service" add .
  git -C "$service" commit -qm fixture
  printf '%s\n' "$service"
}

make_tools() {
  local directory=$1
  mkdir -p "$directory"
  for command in env bash mkdir git sha256sum date dirname mv rm; do
    ln -s "$(type -P "$command")" "$directory/$command"
  done

  cat > "$directory/cargo" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ ${1-} != +1.100.0 ]]; then exit 1; fi
shift
case ${1-} in
  --version)
    printf 'cargo 1.100.0\n'
    ;;
  llvm-cov)
    if [[ ${2-} == --version ]]; then
      printf 'cargo-llvm-cov 0.9.2\n'
    else
      mkdir -p target/llvm-cov
      printf '%s\n' '{"data":[{"totals":{"lines":{"percent":81.0}}}]}' > target/llvm-cov/coverage.json
    fi
    ;;
  mutants)
    if [[ ${2-} == --version ]]; then
      printf 'cargo-mutants 27.1.0\n'
    else
      mkdir -p target/cargo-mutants
      printf '%s\n' '{"mutation_score":80}' > target/cargo-mutants/outcomes.json
    fi
    ;;
  deny)
    if [[ ${2-} == --version ]]; then
      printf 'cargo-deny 0.22.2\n'
    fi
    ;;
  check)
    [[ ${FAIL_CARGO_CHECK-} != 1 ]]
    ;;
  fmt|build|clippy|test)
    ;;
  *) exit 1 ;;
esac
EOF
  cat > "$directory/rustc" <<'EOF'
#!/usr/bin/env bash
[[ ${1-} == +1.100.0 && ${2-} == --version ]] || exit 1
printf 'rustc 1.100.0\n'
EOF
  cat > "$directory/trivy" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ ${1-} == --version ]]; then
  printf 'Version: 0.76.2\n'
  exit 0
fi
output=
while (($#)); do
  if [[ $1 == --output ]]; then
    output=$2
    shift 2
  else
    shift
  fi
done
[[ -n $output ]] || exit 1
mkdir -p "$(dirname "$output")"
printf '%s\n' '{"Results":[{"Vulnerabilities":[{"VulnerabilityID":"LOW-1","Severity":"LOW"}]}]}' > "$output"
EOF
  cat > "$directory/jq" <<'EOF'
#!/usr/bin/env bash
if [[ ${1-} == --version ]]; then
  printf 'jq-1.8.2\n'
  exit 0
fi
exec /usr/bin/jq "$@"
EOF
  chmod +x "$directory/cargo" "$directory/rustc" "$directory/trivy" "$directory/jq"
}

run_gate() {
  local tools=$1 service=$2 output=$3
  shift 3
  env PATH="$tools" "$@" "$GATE" "$service" "$output"
}

assert_failure_evidence() {
  local evidence=$1
  /usr/bin/jq -e '.success == false and (.failure | type == "string")' "$evidence" >/dev/null \
    || fail "missing valid failure evidence: $evidence"
}

tools="$TMP/tools"
make_tools "$tools"

service=$(setup_service success)
evidence="$TMP/success.json"
run_gate "$tools" "$service" "$evidence"
revision=$(git -C "$service" rev-parse HEAD)
/usr/bin/jq -e --arg revision "$revision" '
  .success == true and .source.revision == $revision and
  .checks.coverage.line_percent == 81 and .checks.mutation.score == 80 and
  .security.filesystem.findings.Results[0].Vulnerabilities[0].Severity == "LOW"
' "$evidence" >/dev/null || fail 'successful evidence is incomplete'

missing_evidence="$TMP/missing-checkout.json"
expect_failure run_gate "$tools" "$TMP/no-such-service" "$missing_evidence"
assert_failure_evidence "$missing_evidence"

service=$(setup_service missing-tool)
missing_tool="$TMP/tools-no-trivy"
cp -a "$tools" "$missing_tool"
rm "$missing_tool/trivy"
evidence="$TMP/missing-tool.json"
expect_failure run_gate "$missing_tool" "$service" "$evidence"
assert_failure_evidence "$evidence"

service=$(setup_service failed-command)
evidence="$TMP/failed-command.json"
expect_failure run_gate "$tools" "$service" "$evidence" FAIL_CARGO_CHECK=1
assert_failure_evidence "$evidence"

service=$(setup_service invalid-exception)
printf '%s\n' '[{}]' > "$service/.quality-exceptions.json"
evidence="$TMP/invalid-exception.json"
expect_failure run_gate "$tools" "$service" "$evidence"
assert_failure_evidence "$evidence"

service=$(setup_service expired-exception)
printf '%s\n' '[{"package_or_component":"pkg","license_or_advisory_id":"ADV-1","reason":"fixture","approving_owner":"owner","compensating_controls":"not applicable","expiry":"2000-01-01"}]' > "$service/.quality-exceptions.json"
evidence="$TMP/expired-exception.json"
expect_failure run_gate "$tools" "$service" "$evidence"
assert_failure_evidence "$evidence"

service=$(setup_service absent-evidence)
printf '%s\n' '#!/usr/bin/env bash' 'exit 0' > "$service/scripts/quality-architecture"
chmod +x "$service/scripts/quality-architecture"
evidence="$TMP/absent-evidence.json"
expect_failure run_gate "$tools" "$service" "$evidence"
assert_failure_evidence "$evidence"

printf 'quality-gate tests passed\n'
