#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Assemble corresponding source. Fail closed: never emit an incomplete payload.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib.sh
source "${ROOT}/scripts/lib.sh"

usage() {
  echo "Usage: scripts/make_source_bundle.sh <linux/amd64|linux/arm64> <dev:true|false> <reason> [run_id] [output-dir] [binary-dir]"
}

if [[ "${1-}" == "-h" || "${1-}" == "--help" ]]; then
  usage
  exit 0
fi
[[ $# -ge 3 && $# -le 6 ]] || { usage >&2; exit 1; }

fail_closed() {
  local outdir="$1"
  shift
  printf '\nFAIL-CLOSED: complete corresponding source cannot be assembled.\n' >&2
  printf '%s\n' "$@" >&2
  if [[ -d "$outdir" ]]; then
    find "$outdir" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
  fi
  printf 'No source payload was written to %s.\n' "$outdir" >&2
  exit 1
}

need_cmd sha256sum
need_cmd python3
need_cmd tar
need_cmd install
need_cmd find
load_bento4_pin

PLATFORM="$1"
DEV="$2"
REASON="$3"
RUN_ID="${4:-}"
OUTDIR="${5:-${ROOT}/dist/$(platform_outdir_name "$PLATFORM")/source}"
BINDIR="${6:-${ROOT}/dist/$(platform_outdir_name "$PLATFORM")/binary}"
SOURCES="${SOURCES:-${ROOT}/work/sources/bento4}"

validate_linux_platform "$PLATFORM"
[[ -n "$REASON" ]] || fail_closed "$OUTDIR" "reason is required for BUILDINFO.json"
[[ "$DEV" == "true" || "$DEV" == "false" ]] || fail_closed "$OUTDIR" "dev must be true or false"

TAG="$(bento4_platform_tag "$PLATFORM" false "$DEV" "$RUN_ID")"
IMAGE="$(bento4_image_name "$DEV")"
ARCHIVE="${SOURCES}/${BENTO4_TARBALL}"

if [[ -d "$OUTDIR" ]]; then
  find "$OUTDIR" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
fi
mkdir -p "$OUTDIR/sources/bento4" "$OUTDIR/licenses" "$OUTDIR/repo"

if [[ ! -f "$ARCHIVE" ]]; then
  bash "${ROOT}/scripts/fetch_sources.sh" "$SOURCES" \
    || fail_closed "$OUTDIR" "Unable to fetch and verify pinned sources."
fi
[[ -f "$ARCHIVE" ]] || fail_closed "$OUTDIR" "Missing Bento4 archive ${BENTO4_TARBALL}"
printf '%s  %s\n' "$BENTO4_SHA256" "$ARCHIVE" | sha256sum -c \
  || fail_closed "$OUTDIR" "Bento4 archive checksum mismatch"
install -m 0644 "$ARCHIVE" "${OUTDIR}/sources/bento4/${BENTO4_TARBALL}"
printf '%s  %s\n' "$BENTO4_SHA256" "${OUTDIR}/sources/bento4/${BENTO4_TARBALL}" | sha256sum -c \
  || fail_closed "$OUTDIR" "Copied Bento4 archive checksum mismatch"

for path in LICENSE NOTICE README.md Dockerfile.binary Dockerfile.source pins scripts docs .github; do
  [[ -e "${ROOT}/${path}" ]] || fail_closed "$OUTDIR" "Missing repository path: ${path}"
done
tar -C "$ROOT" -cf - LICENSE NOTICE README.md Dockerfile.binary Dockerfile.source pins scripts docs .github \
  | tar -C "${OUTDIR}/repo" -xf -
strip_python_bytecode "${OUTDIR}/repo"

[[ -d "${BINDIR}/licenses" && -f "${BINDIR}/BUILDINFO.json" ]] \
  || fail_closed "$OUTDIR" "Staged binary payload is missing licenses or BUILDINFO.json"
cp -a "${BINDIR}/licenses/." "${OUTDIR}/licenses/"
install -m 0644 "${ROOT}/LICENSE" "${OUTDIR}/LICENSE"
install -m 0644 "${ROOT}/NOTICE" "${OUTDIR}/NOTICE"

python3 - "$OUTDIR/BUILDINFO.json" "$BINDIR/BUILDINFO.json" "$PLATFORM" "$DEV" "$REASON" \
  "$RUN_ID" "$TAG" "$IMAGE" "$BENTO4_COMMIT" "$BENTO4_SHA256" "$BUILD_NUMBER" <<'PY'
import json, sys
out, binary_path, platform, dev, reason, run_id, tag, image, commit, sha256, build_number = sys.argv[1:]
binary = json.load(open(binary_path, encoding="utf-8"))
for key, expected in (("bento4_commit", commit), ("platform", platform), ("source_sha256", sha256)):
    if binary.get(key) != expected:
        raise SystemExit(f"binary BUILDINFO.json {key} mismatch")
if int(binary.get("build_number")) != int(build_number):
    raise SystemExit("binary BUILDINFO.json build_number mismatch")
info = {
    "bento4_commit": commit,
    "source_sha256": sha256,
    "build_number": int(build_number),
    "platform": platform,
    "build_repo_commit": binary.get("build_repo_commit"),
    "compiler_version": binary.get("compiler_version"),
    "cmake_flags": binary.get("cmake_flags"),
    "glibc_requirement": binary.get("glibc_requirement"),
    "dev": dev == "true",
    "reason": reason,
    "run_id": run_id or binary.get("run_id"),
    "image_name": image,
    "image_tag": tag + "-source",
    "paired_binary_tag": tag,
}
with open(out, "w", encoding="utf-8") as fh:
    json.dump(info, fh, indent=2, sort_keys=True)
    fh.write("\n")
for key in ("bento4_commit", "build_number", "platform", "compiler_version", "cmake_flags", "glibc_requirement"):
    if not binary.get(key) and binary.get(key) != 0:
        raise SystemExit(f"binary BUILDINFO.json missing {key}")
    if info[key] != binary[key]:
        raise SystemExit(f"paired BUILDINFO.json disagree on {key}")
PY

required=(
  BUILDINFO.json LICENSE NOTICE SHA256SUMS
  licenses/LICENSE.txt licenses/AES-Brian-Gladman.txt licenses/GCC-RUNTIME-LIBRARY-EXCEPTION.txt
  "sources/bento4/${BENTO4_TARBALL}"
  repo/README.md repo/Dockerfile.binary repo/Dockerfile.source
  repo/pins/bento4.pin repo/scripts/lib.sh repo/docs/retention.md repo/docs/rebuild-policy.md
  repo/.github/workflows/build.yml repo/.github/workflows/pr-checks.yml
)
write_sha256sums "$OUTDIR"
for path in "${required[@]}"; do
  [[ -e "${OUTDIR}/${path}" ]] || fail_closed "$OUTDIR" "Source payload is missing ${path}"
done
if find "$OUTDIR" \( -name '*.pyc' -o -name '__pycache__' \) | grep -q .; then
  fail_closed "$OUTDIR" "Source payload must not contain Python bytecode"
fi
printf 'Assembled corresponding source for %s (%s-source) in %s\n' "$PLATFORM" "$TAG" "$OUTDIR"
