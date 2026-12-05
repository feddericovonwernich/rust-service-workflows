#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
GATE="$ROOT/scripts/quality-gate"
FIXTURE="$ROOT/tests/fixtures/quality-service"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
VALIDATOR=/tmp/omp-tools/check-jsonschema-bin/check-jsonschema
[[ -x $VALIDATOR ]] || { printf '%s\n' 'FAIL: missing pinned validator' >&2; exit 1; }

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
  for command in env bash mkdir git sha256sum date dirname mv rm grep mktemp realpath tee; do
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
  metadata)
    if [[ ${METADATA_MALFORMED-} == 1 ]]; then printf '{}\n'; else
      printf '{"resolve":{"root":"root-id"},"packages":[{"id":"root-id","name":"fixture","version":"0.1.0","manifest_path":"%s/Cargo.toml","publish":%s,"license":null,"license_file":null}]}\n' "$PWD" "${ROOT_PUBLISH-[]}"
    fi
    ;;
  llvm-cov)
    if [[ ${2-} == --version ]]; then
      printf 'cargo-llvm-cov 0.9.2\n'
    else
      [[ -d target/llvm-cov ]] || exit 1
      if [[ ${COVERAGE_OVER_MAX-} == 1 ]]; then
        printf '%s\n' '{"data":[{"totals":{"lines":{"percent":101.0}}}]}' > target/llvm-cov/coverage.json
      elif [[ ${COVERAGE_NESTED_MAX-} == 1 ]]; then
        printf '%s\n' '{"data":[{"totals":{"lines":{"percent":79.0}},"files":[{"lines":{"percent":100.0}}]}]}' > target/llvm-cov/coverage.json
      else
        printf '%s\n' '{"data":[{"totals":{"lines":{"percent":81.0}}}]}' > target/llvm-cov/coverage.json
      fi
    fi
    ;;
  mutants)
    printf '%s\n' 'unexpected cargo mutants invocation' >&2
    exit 97
    ;;
  deny)
    if [[ ${2-} == --version ]]; then
      printf 'cargo-deny 0.22.2\n'
      exit 0
    fi
    config=
    while (($#)); do
      if [[ $1 == --config ]]; then
        config=$2
        shift 2
      else
        shift
      fi
    done
    [[ -z $config || -f $config ]] || exit 1
    if [[ ${DENY_MALFORMED-} == 1 ]]; then printf '{\n' >&2; exit 1; fi
    if [[ -n ${LICENSE_FINDING-} ]] &&
       ! grep -Fq "name = \"${LICENSE_PACKAGE-}\", allow = [\"$LICENSE_FINDING\"]" "$config" &&
       ! grep -Fq "allow = [\"$LICENSE_FINDING\"], name = \"${LICENSE_PACKAGE-}\"" "$config"; then
      printf '%s\n' '{"type":"diagnostic","fields":{"severity":"error","code":"rejected"}}' '{"type":"summary","fields":{"bans":{"errors":0},"licenses":{"errors":1},"sources":{"errors":0}}}' >&2
      exit 1
    fi
    if [[ ${UNLICENSED-} == 1 ]]; then
      printf '%s\n' "{\"type\":\"diagnostic\",\"fields\":{\"severity\":\"error\",\"code\":\"unlicensed\",\"graphs\":[{\"Krate\":{\"name\":\"${UNLICENSED_NAME-fixture}\",\"version\":\"0.1.0\"}}]}}" '{"type":"summary","fields":{"bans":{"errors":0},"licenses":{"errors":1},"sources":{"errors":0}}}' >&2
      if [[ ${DENY_EXTRA_ERROR-} == 1 ]]; then
        printf '%s\n' '{"type":"diagnostic","fields":{"severity":"error","code":"rejected"}}' >&2
      fi
      exit "${DENY_STATUS-4}"
    fi
    printf '%s\n' '{"type":"summary","fields":{"bans":{"errors":0},"licenses":{"errors":0},"sources":{"errors":0}}}' >&2
    ;;
  check)
    if [[ ${FAIL_CARGO_CHECK-} == 1 ]]; then
      printf '%s\n' 'fixture cargo-check diagnostic' >&2
      exit 42
    fi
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
if [[ ${TRIVY_MALFORMED-} == 1 ]]; then
  printf '%s\n' '{}' > "$output"
elif [[ ${TRIVY_HIGH-} == 1 ]]; then
  printf '%s\n' '{"Results":[{"Vulnerabilities":[{"VulnerabilityID":"HIGH-1","Severity":"HIGH"},{"VulnerabilityID":"LOW-1","Severity":"LOW"}]}]}' > "$output"
else
  printf '%s\n' '{"Results":[{"Vulnerabilities":[{"VulnerabilityID":"LOW-1","Severity":"LOW"},{"VulnerabilityID":"MEDIUM-1","Severity":"MEDIUM"}]}]}' > "$output"
fi
EOF
  cat > "$directory/jq" <<'EOF'
#!/usr/bin/env bash
if [[ ${1-} == --version ]]; then
  printf 'jq-1.8.2\n'
  exit 0
fi
exec /usr/bin/jq "$@"
EOF
  ln -s "$VALIDATOR" "$directory/check-jsonschema"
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
  .checks.coverage.line_percent == 81 and (.checks | has("mutation") | not) and
  ([.checks[] | .report] | all(type == "string" and length > 0)) and
  .security.filesystem.findings.Results[0].Vulnerabilities[1].Severity == "MEDIUM"
' "$evidence" >/dev/null || fail 'successful evidence is incomplete'
"$VALIDATOR" --schemafile "$ROOT/schemas/quality-evidence.schema.json" "$evidence" >/dev/null ||
  fail 'successful evidence did not satisfy the real schema'
service=$(setup_service generated-service)
rm -rf "$service/.git"
generated_revision=0123456789abcdef0123456789abcdef01234567
evidence="$TMP/generated-service.json"
run_gate "$tools" "$service" "$evidence" QUALITY_SOURCE_REVISION="$generated_revision"
/usr/bin/jq -e --arg revision "$generated_revision" \
  '.success == true and .source.revision == $revision' "$evidence" >/dev/null ||
  fail 'generated service evidence omitted its caller revision'
"$VALIDATOR" --schemafile "$ROOT/schemas/quality-evidence.schema.json" "$evidence" >/dev/null ||
  fail 'generated service evidence did not satisfy the real schema'
service=$(setup_service invalid-source-revision)
evidence="$TMP/invalid-source-revision.json"
expect_failure run_gate "$tools" "$service" "$evidence" QUALITY_SOURCE_REVISION=invalid
assert_failure_evidence "$evidence"
/usr/bin/jq '.checks.mutation = {status:"passed", report:"target/cargo-mutants/outcomes.json", score:80}' \
  "$evidence" > "$TMP/legacy-evidence.json"
"$VALIDATOR" --schemafile "$ROOT/schemas/quality-evidence.schema.json" \
  "$TMP/legacy-evidence.json" >/dev/null || fail 'legacy mutation evidence was rejected'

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
gate_output="$TMP/failed-command.log"
if run_gate "$tools" "$service" "$evidence" FAIL_CARGO_CHECK=1 > "$gate_output" 2>&1; then
  fail 'expected cargo check to fail'
fi
grep -Fq '[quality-gate] starting cargo_check' "$gate_output" || fail 'missing cargo-check start marker'
grep -Fq 'fixture cargo-check diagnostic' "$gate_output" || fail 'check output was not streamed'
grep -Eq '^\[quality-gate\] passed format \([0-9]+s\)$' "$gate_output" || fail 'missing check completion timing'
grep -Eq '^\[quality-gate\] failed cargo_check \([0-9]+s, exit 42\)$' "$gate_output" ||
  fail 'missing failed-check timing and exit status'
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

service=$(setup_service aggregate-coverage)
evidence="$TMP/aggregate-coverage.json"
expect_failure run_gate "$tools" "$service" "$evidence" COVERAGE_NESTED_MAX=1
assert_failure_evidence "$evidence"

service=$(setup_service widened-license)
printf '%s\n' '[licenses]' 'allow = ["GPL-3.0-only"]' > "$service/deny.toml"
evidence="$TMP/widened-license.json"
expect_failure run_gate "$tools" "$service" "$evidence" LICENSE_FINDING=GPL-3.0-only LICENSE_PACKAGE=bad-license
assert_failure_evidence "$evidence"

service=$(setup_service private-root)
run_gate "$tools" "$service" "$TMP/private-root.json" UNLICENSED=1
for scenario in dependency publishable malformed-metadata malformed-deny extra-error abnormal-status; do
  service=$(setup_service "$scenario")
  case $scenario in
    dependency) args=(UNLICENSED=1 UNLICENSED_NAME=dependency) ;;
    publishable) args=(UNLICENSED=1 ROOT_PUBLISH=null) ;;
    malformed-metadata) args=(UNLICENSED=1 METADATA_MALFORMED=1) ;;
    malformed-deny) args=(DENY_MALFORMED=1) ;;
    extra-error) args=(UNLICENSED=1 DENY_EXTRA_ERROR=1) ;;
    abnormal-status) args=(UNLICENSED=1 DENY_STATUS=1) ;;
  esac
  expect_failure run_gate "$tools" "$service" "$TMP/$scenario.json" "${args[@]}"
done
service=$(setup_service cdla-allowed)
run_gate "$tools" "$service" "$TMP/cdla-allowed.json" LICENSE_FINDING=CDLA-Permissive-2.0 LICENSE_PACKAGE=webpki-root-certs
service=$(setup_service cdla-denied)
expect_failure run_gate "$tools" "$service" "$TMP/cdla-denied.json" LICENSE_FINDING=CDLA-Permissive-2.0 LICENSE_PACKAGE=other

service=$(setup_service exact-license-exception)
printf '%s\n' '[{"package_or_component":"bad-license","license_or_advisory_id":"GPL-3.0-only","reason":"fixture","approving_owner":"owner","compensating_controls":"not applicable","expiry":"2999-01-01"}]' > "$service/.quality-exceptions.json"
evidence="$TMP/exact-license-exception.json"
run_gate "$tools" "$service" "$evidence" LICENSE_FINDING=GPL-3.0-only LICENSE_PACKAGE=bad-license

service=$(setup_service mismatched-license-exception)
printf '%s\n' '[{"package_or_component":"bad-license","license_or_advisory_id":"MIT","reason":"fixture","approving_owner":"owner","compensating_controls":"not applicable","expiry":"2999-01-01"}]' > "$service/.quality-exceptions.json"
evidence="$TMP/mismatched-license-exception.json"
expect_failure run_gate "$tools" "$service" "$evidence" LICENSE_FINDING=GPL-3.0-only LICENSE_PACKAGE=bad-license
assert_failure_evidence "$evidence"

service=$(setup_service high-trivy)
evidence="$TMP/high-trivy.json"
expect_failure run_gate "$tools" "$service" "$evidence" TRIVY_HIGH=1
/usr/bin/jq -e '
  .success == false and .security.filesystem.status == "failed" and
  [.security.filesystem.findings.Results[0].Vulnerabilities[].Severity] == ["HIGH", "LOW"]
' "$evidence" >/dev/null || fail 'Trivy findings were not preserved'

service=$(setup_service malformed-trivy)
evidence="$TMP/malformed-trivy.json"
expect_failure run_gate "$tools" "$service" "$evidence" TRIVY_MALFORMED=1
assert_failure_evidence "$evidence"

service=$(setup_service symlinked-artifact)
mkdir -p "$service/target/quality"
ln -s /etc/passwd "$service/target/quality/contracts.out"
printf '%s\n' '#!/usr/bin/env bash' 'mkdir -p target/quality' 'printf "%s\n" "{\"status\":\"passed\",\"summary\":\"fixture\",\"artifacts\":[\"target/quality/contracts.out\"]}" > target/quality/contracts.json' > "$service/scripts/quality-contracts"
chmod +x "$service/scripts/quality-contracts"
evidence="$TMP/symlinked-artifact.json"
expect_failure run_gate "$tools" "$service" "$evidence"
assert_failure_evidence "$evidence"

service=$(setup_service report-alias)
printf '%s\n' '#!/usr/bin/env bash' 'mkdir -p target/quality' 'printf "%s\n" "{\"status\":\"passed\",\"summary\":\"fixture\",\"artifacts\":[\"target/quality/./contracts.json\"]}" > target/quality/contracts.json' > "$service/scripts/quality-contracts"
chmod +x "$service/scripts/quality-contracts"
evidence="$TMP/report-alias.json"
expect_failure run_gate "$tools" "$service" "$evidence"
assert_failure_evidence "$evidence"

service=$(setup_service status-only-report)
printf '%s\n' '#!/usr/bin/env bash' 'mkdir -p target/quality' 'printf "%s\n" "{\"status\":\"passed\"}" > target/quality/contracts.json' > "$service/scripts/quality-contracts"
chmod +x "$service/scripts/quality-contracts"
evidence="$TMP/status-only-report.json"
expect_failure run_gate "$tools" "$service" "$evidence"
assert_failure_evidence "$evidence"

service=$(setup_service malformed-report)
printf '%s\n' '#!/usr/bin/env bash' 'mkdir -p target/quality' 'printf "%s\n" "{" > target/quality/contracts.json' > "$service/scripts/quality-contracts"
chmod +x "$service/scripts/quality-contracts"
evidence="$TMP/malformed-report.json"
expect_failure run_gate "$tools" "$service" "$evidence"
assert_failure_evidence "$evidence"

service=$(setup_service missing-validator)
missing_validator="$TMP/tools-no-validator"
cp -a "$tools" "$missing_validator"
rm "$missing_validator/check-jsonschema"
evidence="$TMP/missing-validator.json"
expect_failure run_gate "$missing_validator" "$service" "$evidence"
assert_failure_evidence "$evidence"

service=$(setup_service invalid-schema-evidence)
evidence="$TMP/invalid-schema-evidence.json"
expect_failure run_gate "$tools" "$service" "$evidence" COVERAGE_OVER_MAX=1
assert_failure_evidence "$evidence"

printf 'quality-gate tests passed\n'
