#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
CI="$ROOT/.github/workflows/ci.yml"
QUALITY="$ROOT/.github/workflows/quality.yml"

grep -Fq -- '--output jq-linux-amd64' "$QUALITY"
install_command="install -m 0755 jq-linux-amd64 \"\$RUNNER_TEMP/jq\""
grep -Fq "$install_command" "$QUALITY"

grep -Fq 'https://github.com/koalaman/shellcheck/releases/download/v0.11.0/shellcheck-v0.11.0.linux.x86_64.tar.xz' "$CI"
grep -Fq '8c3be12b05d5c177a04c29e3c78ce89ac86f1595681cab149b65b97c4e227198' "$CI"
grep -Fq 'https://github.com/rhysd/actionlint/releases/download/v1.7.12/actionlint_1.7.12_linux_amd64.tar.gz' "$CI"
grep -Fq 'actionlint_1.7.12_checksums.txt' "$CI"
grep -Fq -- '--output actionlint_1.7.12_linux_amd64.tar.gz' "$CI"
grep -Fq 'tar -xzf actionlint_1.7.12_linux_amd64.tar.gz actionlint' "$CI"
grep -Fq -- '--output trivy_0.76.2_Linux-64bit.tar.gz' "$QUALITY"
grep -Fq "grep '  trivy_0.76.2_Linux-64bit.tar.gz$' trivy.sha256sum | sha256sum --check --status" "$QUALITY"
grep -Fq 'tar -xzf trivy_0.76.2_Linux-64bit.tar.gz trivy' "$QUALITY"
grep -Fq '      generate-template:' "$QUALITY"
grep -Fq '        type: boolean' "$QUALITY"
grep -Fq '        default: false' "$QUALITY"
grep -Fq "if: \${{ inputs.generate-template }}" "$QUALITY"
grep -Fq 'cargo +1.100.0 generate' "$QUALITY"
grep -Fq 'cargo generate 0.26.0' "$QUALITY"
grep -Fq "QUALITY_SOURCE_REVISION=\$GITHUB_SHA" "$QUALITY"
grep -Fq 'quality-diagnostics' "$QUALITY"
grep -Fq 'evidence/quality-logs' "$QUALITY"
grep -Fq 'target/quality' "$QUALITY"

printf 'CI tool release assets passed\n'
