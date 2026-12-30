#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Dry-run report of unpaired GHCR tags. Never deletes anything.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib.sh
source "${ROOT}/scripts/lib.sh"

usage() {
  echo "Usage: scripts/check_pairs.sh [--tags-file <file>] [image]"
  echo "Dry-run report of unpaired tags. Never deletes anything."
}

if [[ "${1-}" == "-h" || "${1-}" == "--help" ]]; then
  usage
  exit 0
fi

TAGS_FILE=""
if [[ "${1-}" == "--tags-file" ]]; then
  [[ $# -ge 2 && $# -le 3 ]] || { usage >&2; exit 1; }
  TAGS_FILE="$2"
  shift 2
fi
[[ $# -le 1 ]] || { usage >&2; exit 1; }

for arg in "$@"; do
  case "$arg" in
    --delete|--prune|--gc|--force) die "check_pairs.sh is dry-run only and will not delete anything" ;;
  esac
done

load_bento4_pin
IMAGE="${1:-$IMAGE_NAME}"

if [[ -n "$TAGS_FILE" ]]; then
  [[ -f "$TAGS_FILE" ]] || die "tags file not found: $TAGS_FILE"
  mapfile -t TAGS < <(grep -vE '^[[:space:]]*(#|$)' "$TAGS_FILE" | sort -u)
else
  need_cmd curl
  need_cmd jq
  mapfile -t TAGS < <(ghcr_list_tags "$IMAGE" | sort -u)
fi

printf 'Dry-run pair report for %s\n' "$IMAGE"
printf 'This report never deletes anything.\n'

if [[ ${#TAGS[@]} -eq 0 ]]; then
  printf 'No tags found.\n'
  exit 0
fi

declare -A PRESENT=()
for tag in "${TAGS[@]}"; do
  [[ -n "$tag" ]] || continue
  PRESENT["$tag"]=1
done

missing_source=0
missing_binary=0
printf '\nBinary tags missing their -source pair:\n'
for tag in "${TAGS[@]}"; do
  [[ "$tag" == *-source ]] && continue
  if [[ -z "${PRESENT[${tag}-source]-}" ]]; then
    printf '  %s (missing %s-source)\n' "$tag" "$tag"
    missing_source=1
  fi
done
[[ "$missing_source" -eq 0 ]] && printf '  none\n'

printf '\nSource tags missing their binary pair:\n'
for tag in "${TAGS[@]}"; do
  [[ "$tag" == *-source ]] || continue
  binary="${tag%-source}"
  if [[ -z "${PRESENT[$binary]-}" ]]; then
    printf '  %s (missing %s)\n' "$tag" "$binary"
    missing_binary=1
  fi
done
[[ "$missing_binary" -eq 0 ]] && printf '  none\n'
printf '\nTags inspected: %s\n' "${#TAGS[@]}"
if [[ "$missing_source" -ne 0 || "$missing_binary" -ne 0 ]]; then
  die "unpaired GHCR tags found; nothing was deleted"
fi
exit 0
