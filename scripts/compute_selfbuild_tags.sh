#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Print the immutable image name and tags for one architecture.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib.sh
source "${ROOT}/scripts/lib.sh"

usage() {
  cat <<'EOF'
Usage: scripts/compute_selfbuild_tags.sh <linux/amd64|linux/arm64> <dev:true|false> [run_id]

Prints:
  IMAGE_NAME=...
  BINARY_TAG=...
  SOURCE_TAG=...
EOF
}

if [[ "${1-}" == "-h" || "${1-}" == "--help" ]]; then
  usage
  exit 0
fi
[[ $# -ge 2 && $# -le 3 ]] || { usage >&2; exit 1; }

load_bento4_pin
PLATFORM="$1"
DEV="$2"
RUN_ID="${3:-}"
validate_linux_platform "$PLATFORM"
[[ "$DEV" == "true" || "$DEV" == "false" ]] || die "dev must be true or false"

printf 'IMAGE_NAME=%s\n' "$(bento4_image_name "$DEV")"
printf 'BINARY_TAG=%s\n' "$(bento4_platform_tag "$PLATFORM" false "$DEV" "$RUN_ID")"
printf 'SOURCE_TAG=%s\n' "$(bento4_platform_tag "$PLATFORM" true "$DEV" "$RUN_ID")"
