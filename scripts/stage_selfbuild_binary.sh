#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Stage a verified binary payload for Dockerfile.binary.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib.sh
source "${ROOT}/scripts/lib.sh"

usage() {
  echo "Usage: scripts/stage_selfbuild_binary.sh <linux/amd64|linux/arm64> <dev:true|false> <reason> [run_id] [build-dir] [output-dir]"
}

if [[ "${1-}" == "-h" || "${1-}" == "--help" ]]; then
  usage
  exit 0
fi
[[ $# -ge 3 && $# -le 6 ]] || { usage >&2; exit 1; }

need_cmd python3
need_cmd sha256sum
need_cmd install
load_bento4_pin

PLATFORM="$1"
DEV="$2"
REASON="$3"
RUN_ID="${4:-}"
BUILDDIR="${5:-${ROOT}/out/$(platform_outdir_name "$PLATFORM")}"
OUTDIR="${6:-${ROOT}/dist/$(platform_outdir_name "$PLATFORM")/binary}"

validate_linux_platform "$PLATFORM"
[[ -n "$REASON" ]] || die "reason is required and is written to BUILDINFO.json"
[[ "$REASON" != *$'\n'* ]] || die "reason must be a single line"
[[ "$DEV" == "true" || "$DEV" == "false" ]] || die "dev must be true or false"
[[ -d "${BUILDDIR}/bin" && -d "${BUILDDIR}/utils" && -d "${BUILDDIR}/licenses" ]] \
  || die "verified build output is incomplete: $BUILDDIR"

TAG="$(bento4_platform_tag "$PLATFORM" false "$DEV" "$RUN_ID")"
IMAGE="$(bento4_image_name "$DEV")"

rm -rf "$OUTDIR"
mkdir -p "$OUTDIR"
cp -a "${BUILDDIR}/bin" "${BUILDDIR}/utils" "${BUILDDIR}/licenses" "${BUILDDIR}/BUILDINFO.json" "$OUTDIR/"
strip_python_bytecode "$OUTDIR"
install -m 0644 "${ROOT}/LICENSE" "${OUTDIR}/LICENSE"
install -m 0644 "${ROOT}/NOTICE" "${OUTDIR}/NOTICE"

python3 - "$OUTDIR/BUILDINFO.json" "$PLATFORM" "$DEV" "$REASON" "$RUN_ID" "$TAG" "$IMAGE" \
  "$BENTO4_COMMIT" "$BUILD_NUMBER" <<'PY'
import json, sys
path, platform, dev, reason, run_id, tag, image, commit, build_number = sys.argv[1:]
info = json.load(open(path, encoding="utf-8"))
if info.get("bento4_commit") != commit or int(info.get("build_number")) != int(build_number):
    raise SystemExit("BUILDINFO.json does not match the current pin")
if info.get("platform") != platform:
    raise SystemExit("BUILDINFO.json platform mismatch")
info.update({
    "dev": dev == "true",
    "reason": reason,
    "run_id": run_id or info.get("run_id"),
    "image_name": image,
    "image_tag": tag,
})
with open(path, "w", encoding="utf-8") as fh:
    json.dump(info, fh, indent=2, sort_keys=True)
    fh.write("\n")
PY

[[ -d "${OUTDIR}/bin" && -d "${OUTDIR}/utils" && -d "${OUTDIR}/licenses" ]] || die "binary payload layout is incomplete"
[[ -f "${OUTDIR}/BUILDINFO.json" && -f "${OUTDIR}/LICENSE" && -f "${OUTDIR}/NOTICE" ]] \
  || die "binary payload is missing BUILDINFO.json, LICENSE, or NOTICE"
if find "$OUTDIR" \( -name '*.pyc' -o -name '__pycache__' \) | grep -q .; then
  die "binary payload must not contain Python bytecode"
fi
write_sha256sums "$OUTDIR"
printf 'Staged binary payload for %s (%s) in %s\n' "$PLATFORM" "$TAG" "$OUTDIR"
