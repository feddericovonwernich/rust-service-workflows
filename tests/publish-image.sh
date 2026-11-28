#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
WORKFLOW="$ROOT/.github/workflows/publish-image.yml"

require() {
  grep -Fq -- "$1" "$WORKFLOW" || {
    printf 'missing workflow contract: %s\n' "$1" >&2
    exit 1
  }
}

require 'workflow_call:'
require 'source_ref:'
require 'source_event:'
require 'uses: ./.github/workflows/quality.yml'
require 'needs: quality'
require '"$RUNNER_TEMP/syft" "$LOCAL_IMAGE"'
require 'packages: write'
require 'scripts/image-tags "$SOURCE_EVENT" "$SOURCE_REF" "$SOURCE_SHA"'
require 'sha256sum --check image.tar.sha256'
require '"$RUNNER_TEMP/trivy" image --scanners vuln --format json --output'
require '"$RUNNER_TEMP/syft" "$LOCAL_IMAGE" -o spdx-json="$RUNNER_TEMP/sbom.spdx.json"'
require 'check-jsonschema --schemafile central/schemas/quality-evidence.schema.json quality/quality-evidence.json'

[[ $(grep -Fc 'packages: write' "$WORKFLOW") == 1 ]] || {
  printf '%s\n' 'package write permission must be limited to one final job' >&2
  exit 1
}

printf '%s\n' 'publish-image tests passed'
