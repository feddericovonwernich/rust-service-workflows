#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
central="$TMP/central checkout"
service="$TMP/service checkout"
evidence="$TMP/reports/evidence.json"
mkdir -p "$central/scripts" "$central/schemas" "$service" "$TMP/bin"
cp "$ROOT/scripts/run-quality" "$central/scripts/run-quality"

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
cat > "$TMP/bin/docker" <<'DOCKER'
#!/usr/bin/env bash
set -euo pipefail
if [[ ${1-} == buildx ]]; then
  (( ${DOCKER_BUILD_STATUS:-0} == 0 )) || exit "$DOCKER_BUILD_STATUS"
  for arg in "$@"; do
    if [[ $arg == type=local,dest=* ]]; then
      destination=${arg#type=local,dest=}
      mkdir -p "$destination/target" "$destination/cargo/registry" "$destination/cargo/git"
    fi
  done
  exit 0
fi
if [[ -n ${LOCK_CHECK_DIR:-} ]]; then
  mkdir "$LOCK_CHECK_DIR/active" || exit 99
  sleep 1
  rmdir "$LOCK_CHECK_DIR/active"
  exit 0
fi
printf '%s\n' "$@" > "$DOCKER_ARGS"
printf 'gate output\n'
printf 'gate evidence\n' > "$TEST_EVIDENCE"
exit "${DOCKER_STATUS:-0}"
DOCKER
chmod +x "$TMP/bin/docker"
export PATH="$TMP/bin:$PATH" DOCKER_ARGS="$TMP/docker-args" TEST_EVIDENCE="$evidence"
python3 - "$TMP/docker.sock" <<'PY'
import socket, sys
sock = socket.socket(socket.AF_UNIX)
sock.bind(sys.argv[1])
PY
export DOCKER_HOST="unix://$TMP/docker.sock"
export XDG_CACHE_HOME="$TMP/cache"
export QUALITY_SOURCE_REVISION=0123456789012345678901234567890123456789
export PRIVATE_TOKEN=secret-value

if "$central/scripts/run-quality" "$service" "$evidence" >/dev/null 2>&1; then
  fail 'missing pin was accepted'
fi
printf '%s\n' ghcr.io/example/tools:latest > "$central/scripts/quality-tools-image"
if "$central/scripts/run-quality" "$service" "$evidence" >/dev/null 2>&1; then
  fail 'mutable pin was accepted'
fi
printf 'ghcr.io/example/tools@sha256:%064d\n' 0 > "$central/scripts/quality-tools-image"
output=$("$central/scripts/run-quality" "$service" "$evidence")
[[ $output == *'gate output'* && $(<"$evidence") == 'gate evidence' ]] || fail 'output or evidence lost'
grep -Fxq "$service:$service" "$DOCKER_ARGS" || fail 'service path not preserved'
grep -Fxq "$TMP/reports:$TMP/reports" "$DOCKER_ARGS" || fail 'evidence path not preserved'
grep -Fxq 'CARGO_HOME=/tmp' "$DOCKER_ARGS" || fail 'Cargo home not writable'
grep -Fxq "$central/scripts:$central/scripts:ro" "$DOCKER_ARGS" || fail 'central scripts not mounted'
grep -Fxq "$central/schemas:$central/schemas:ro" "$DOCKER_ARGS" || fail 'central schemas not mounted'
grep -Fxq "$QUALITY_SOURCE_REVISION" "$DOCKER_ARGS" || grep -Fxq "QUALITY_SOURCE_REVISION=$QUALITY_SOURCE_REVISION" "$DOCKER_ARGS" || fail 'revision not propagated'
grep -Fxq "$(id -u):$(id -g)" "$DOCKER_ARGS" || fail 'caller identity not propagated'
grep -Fxq 'host' "$DOCKER_ARGS" || fail 'host networking missing'
grep -Fxq "$TMP/docker.sock:$TMP/docker.sock" "$DOCKER_ARGS" || fail 'docker socket not mounted'
if grep -Fq 'secret-value' "$DOCKER_ARGS"; then fail 'secret forwarded'; fi
set +e
DOCKER_STATUS=42 "$central/scripts/run-quality" "$service" "$evidence" >/dev/null
status=$?
set -e
[[ $status == 42 ]] || fail 'gate status not propagated'
set +e
DOCKER_BUILD_STATUS=42 "$central/scripts/run-quality" "$service" "$evidence" >/dev/null
status=$?
set -e
[[ $status == 42 ]] || fail 'dependency preparation failure not propagated'
jq -e '.success == false and .failure == "quality-initialization-failed"' "$evidence" >/dev/null ||
  fail 'dependency preparation failure left stale evidence'
mkdir -p "$TMP/dependencies/target" "$TMP/dependencies/cargo/registry" "$TMP/dependencies/cargo/git"
printf 'keep\n' > "$TMP/dependencies/target/marker"
set +e
QUALITY_DEPENDENCY_DIR="$TMP/dependencies" DOCKER_STATUS=42 \
  "$central/scripts/run-quality" "$service" "$evidence" >/dev/null
status=$?
set -e
[[ $status == 42 && $(<"$TMP/dependencies/target/marker") == keep ]] || fail 'cached gate did not preserve failure and supplied artifacts'
mkdir "$TMP/lock-check"
LOCK_CHECK_DIR="$TMP/lock-check" "$central/scripts/run-quality" "$service" "$evidence" >/dev/null & first=$!
LOCK_CHECK_DIR="$TMP/lock-check" "$central/scripts/run-quality" "$service" "$evidence" >/dev/null & second=$!
wait "$first" || fail 'first concurrent gate failed'
wait "$second" || fail 'quality gates sharing a cache overlapped'
"$central/scripts/run-quality" --exec "$service" "$TMP/reports" -- printf '%s\n' 'argument with spaces' >/dev/null
grep -Fxq 'argument with spaces' "$DOCKER_ARGS" || fail 'exec arguments not preserved'
grep -Fxq "$service" "$DOCKER_ARGS" || fail 'exec working directory missing'
grep -Fxq "$TMP/cache/rust-service-quality/cargo/registry:/tmp/registry" "$DOCKER_ARGS" || fail 'Cargo registry cache not mounted'
grep -Fxq "$TMP/cache/rust-service-quality/cargo/git:/tmp/git" "$DOCKER_ARGS" || fail 'Cargo git cache not mounted'
git -C "$service" init -q
git -C "$service" -c user.email=fixture@example.invalid -c user.name=fixture commit --allow-empty -qm fixture
git -C "$service" worktree add -q -b linked-fixture "$TMP/linked worktree"
"$central/scripts/run-quality" "$TMP/linked worktree" "$evidence" >/dev/null
grep -Fxq "$service/.git:$service/.git:ro" "$DOCKER_ARGS" || fail 'linked worktree Git metadata not mounted'
destination="$TMP/generated services"
# shellcheck disable=SC2016 # Verify the wrapper passes shell syntax literally.
literal_arg='value=$(touch forbidden)'
"$central/scripts/run-quality" --exec "$service" "$destination" -- cargo generate --name 'service name' --define "$literal_arg" >/dev/null
[[ -d $destination ]] || fail 'execution destination not created'
grep -Fxq "$destination:$destination" "$DOCKER_ARGS" || fail 'execution destination not mounted'
grep -Fxq "$service" "$DOCKER_ARGS" || fail 'execution workdir missing'
grep -Fxq 'USER=template-ci' "$DOCKER_ARGS" || fail 'template user missing'
grep -Fxq 'service name' "$DOCKER_ARGS" || fail 'execution argument split'
grep -Fxq "$literal_arg" "$DOCKER_ARGS" || fail 'execution argument interpreted'
[[ ! -e forbidden ]] || fail 'execution argument evaluated'
if "$central/scripts/run-quality" --exec "$service" "$destination" -- >/dev/null 2>&1; then
  fail 'empty execution command accepted'
fi
printf 'run-quality tests passed\n'
