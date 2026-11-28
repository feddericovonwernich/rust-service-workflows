#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
WORKFLOW="$ROOT/.github/workflows/publish-image.yml"
TAGS="$ROOT/scripts/image-tags"
SHA=0123456789abcdef0123456789abcdef01234567

require() {
  grep -Fq -- "$1" "$WORKFLOW" || {
    printf 'missing workflow contract: %s\n' "$1" >&2
    exit 1
  }
}

main_tags=$("$TAGS" push refs/heads/main "$SHA")
dispatch_tags=$("$TAGS" workflow_dispatch refs/heads/release "$SHA")
[[ $main_tags == $'main\nsha-'* ]] || exit 1
[[ $dispatch_tags != *main* ]] || exit 1
if "$TAGS" pull_request refs/pull/1/merge "$SHA" >/dev/null 2>&1; then
  printf '%s\n' 'pull request event must be rejected before quality' >&2
  exit 1
fi

require 'workflow_call:'
require 'github.event_name'
require 'github.ref'
require 'github.sha'
require "central/scripts/image-tags \"\$SOURCE_EVENT\" \"\$SOURCE_REF\" \"\$SOURCE_SHA\""
require 'uses: ./.github/workflows/quality.yml'
require 'needs: validate'
require 'needs: [validate, quality]'
require 'needs: build'
require "docker buildx imagetools inspect --format '{{.Manifest.Digest}}' \"\$REGISTRY_IMAGE:sha-\$SOURCE_SHA\""
require 'sha256sum --check image.tar.sha256'
require "[[ \$digest =~ ^sha256:[0-9a-f]{64}$ ]]"
require 'check-jsonschema --schemafile central/schemas/quality-evidence.schema.json quality/quality-evidence.json'

if grep -Fq 'inputs:' "$WORKFLOW" || grep -Fq 'source_event' "$WORKFLOW" || grep -Fq 'source_ref' "$WORKFLOW" || grep -Fq '.RepoDigests' "$WORKFLOW"; then
  printf '%s\n' 'workflow must derive source identity and query GHCR manifest digest' >&2
  exit 1
fi

[[ $(grep -Fc 'packages: write' "$WORKFLOW") == 1 ]] || {
  printf '%s\n' 'package write permission must be limited to publish' >&2
  exit 1
}

printf '%s\n' 'publish-image tests passed'
