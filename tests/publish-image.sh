#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
WORKFLOW=${WORKFLOW:-"$ROOT/.github/workflows/publish-image.yml"}
TAGS="$ROOT/scripts/image-tags"
SHA=0123456789abcdef0123456789abcdef01234567

main_tags=$("$TAGS" push refs/heads/main "$SHA")
dispatch_tags=$("$TAGS" workflow_dispatch refs/heads/release "$SHA")
[[ $main_tags == $'main\nsha-'* ]] || exit 1
[[ $dispatch_tags != *main* ]] || exit 1
if "$TAGS" pull_request refs/pull/1/merge "$SHA" >/dev/null 2>&1; then
  printf '%s\n' 'pull request event must be rejected before quality' >&2
  exit 1
fi

python3 - "$WORKFLOW" <<'PY'
import re
import sys
import yaml

with open(sys.argv[1], encoding="utf-8") as workflow_file:
    workflow = yaml.load(workflow_file, Loader=yaml.BaseLoader)

jobs = workflow["jobs"]

def step(job, name):
    return next(s for s in jobs[job]["steps"] if s.get("name") == name)

def executable_lines(script):
    return [
        line.strip()
        for line in script.splitlines()
        if line.strip() and not line.lstrip().startswith("#")
    ]

def require(condition, message):
    if not condition:
        raise SystemExit(f"publisher workflow contract failed: {message}")

require("inputs" not in workflow["on"]["workflow_call"], "workflow_call has no caller-controlled inputs")
validation = step("validate", "Validate caller event and ref")
require(validation["env"] == {
    "SOURCE_EVENT": "${{ github.event_name }}",
    "SOURCE_REF": "${{ github.ref }}",
    "SOURCE_SHA": "${{ github.sha }}",
}, "validation derives event, ref, and SHA from caller context")
require('central/scripts/image-tags "$SOURCE_EVENT" "$SOURCE_REF" "$SOURCE_SHA" > /dev/null' in executable_lines(validation["run"]),
        "validation rejects unsupported caller context before quality")

quality = jobs["quality"]
require(quality["needs"] == "validate", "quality waits for caller-context validation")
require(quality["uses"] == "./.github/workflows/quality.yml", "quality uses the reusable quality gate")

build = jobs["build"]
require(set(build["needs"]) == {"validate", "quality"}, "build waits for validation and quality")
checkout = step("build", "Check out caller service")
require(checkout["with"]["ref"] == "${{ github.sha }}", "caller service checkout uses exact caller SHA")
derive_tags = step("build", "Derive allowed tags")
require(derive_tags["env"] == validation["env"], "build derives tag identity from caller context")
require('central/scripts/image-tags "$SOURCE_EVENT" "$SOURCE_REF" "$SOURCE_SHA" > "$RUNNER_TEMP/tags.txt"' in executable_lines(derive_tags["run"]),
        "build tags come from the central tag policy")
smoke = executable_lines(step("build", "Smoke test dependency-backed readiness")["run"])
for required_line in (
    'network=$(docker network create image-smoke)',
    'postgres:17.2-alpine',
    'rabbitmq:4.1-alpine',
    'SERVICE_OTLP_ENDPOINT=http://127.0.0.1:4318',
    'SERVICE_DATABASE_URL=postgres://postgres:postgres@smoke-postgres:5432/service',
    'SERVICE_RABBITMQ_URL=amqp://smoke:smoke@smoke-rabbitmq:5672/%2f',
    'curl --fail --silent --show-error "http://127.0.0.1:$service_port/health/ready"',
):
    require(any(required_line in line for line in smoke),
            f"smoke waits for dependency-backed readiness: {required_line}")
archive_load = 'docker load --input "$RUNNER_TEMP/image.tar"'
service_start = 'docker run --detach --name image-smoke --network "$network" --publish 127.0.0.1::8080 \\'
require(archive_load in smoke and service_start in smoke and smoke.index(archive_load) < smoke.index(service_start),
        "smoke loads the OCI archive before starting the service")


publish = jobs["publish"]
require(publish["needs"] == "build", "publish waits for verified build")
def packages_write(permissions):
    return permissions == "write-all" or (
        isinstance(permissions, dict) and permissions.get("packages") == "write"
    )

write_jobs = set()
for name, job in jobs.items():
    permissions = job.get("permissions", workflow.get("permissions", {}))
    if packages_write(permissions):
        write_jobs.add(name)
require(write_jobs == {"publish"}, "only publish has effective package-write permission")

publish_lines = [
    line
    for action in publish["steps"]
    for line in executable_lines(action.get("run", ""))
]
push_lines = [line for line in publish_lines if re.search(r"\bdocker(?:\s+image)?\s+push\b", line)]
require(push_lines == ['docker push "$REGISTRY_IMAGE:$tag"'], "publish has one tag-driven push")
publish_step = executable_lines(step("publish", "Publish verified image")["run"])
require("while IFS= read -r tag; do" in publish_step, "publish iterates build-generated tags")
tag_file_lines = [line for line in publish_lines if "tags.txt" in line]
require(tag_file_lines == ["done < image-transfer/tags.txt"],
        "publish reads only the generated tag file and never overwrites it")
require('digest=$(docker buildx imagetools inspect --format \'{{.Manifest.Digest}}\' "$REGISTRY_IMAGE:sha-$SOURCE_SHA")' in publish_step,
        "publish queries the registry manifest digest")
require("[[ $digest =~ ^sha256:[0-9a-f]{64}$ ]]" in publish_step, "registry digest is validated")
require("printf 'digest=%s\\n' \"$digest\" >> \"$GITHUB_OUTPUT\"" in publish_step,
        "publish exports the queried digest")
evidence_step = step("publish", "Add published image evidence")
require(evidence_step["env"] == {
    "REGISTRY_DIGEST": "${{ steps.registry.outputs.digest }}"
}, "evidence consumes the registry-step digest")
evidence = executable_lines(evidence_step["run"])
require(any(line.startswith('jq --arg digest "$REGISTRY_DIGEST"') for line in evidence) and
        any("digest: $digest" in line and "sbom_reference" in line for line in evidence),
        "evidence records the queried GHCR digest")
require("check-jsonschema --schemafile central/schemas/quality-evidence.schema.json quality/quality-evidence.json" in evidence,
        "published evidence is schema-validated")

print("publish-image workflow contracts passed")
PY

printf '%s\n' 'publish-image tests passed'
