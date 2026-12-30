#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Verify a native Linux Bento4 build: layout, ELF linkage, glibc ceiling, smoke tests.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib.sh
source "${ROOT}/scripts/lib.sh"

if [[ "${1-}" == "-h" || "${1-}" == "--help" ]]; then
  echo "Usage: scripts/verify_bento4.sh <linux/amd64|linux/arm64> [output-dir]"
  exit 0
fi
[[ $# -ge 1 && $# -le 2 ]] || die "Usage: scripts/verify_bento4.sh <linux/amd64|linux/arm64> [output-dir]"

PLATFORM="$1"
load_bento4_pin
require_native_linux "$PLATFORM"
OUTDIR="${2:-${ROOT}/out/$(platform_outdir_name "$PLATFORM")}"
BINDIR="${OUTDIR}/bin"
UTILDIR="${OUTDIR}/utils"
MAX_GLIBC_VERSION="2.39"

need_cmd file; need_cmd readelf; need_cmd ldd; need_cmd python3; need_cmd ffmpeg; need_cmd docker
WORKDIR=""
cleanup_verify() {
  strip_python_bytecode "$OUTDIR" || true
  if [[ -n "${WORKDIR}" ]]; then
    rm -rf "$WORKDIR"
  fi
}
trap cleanup_verify EXIT
strip_python_bytecode "$OUTDIR"
[[ -d "$BINDIR" && -d "$UTILDIR" && -f "${OUTDIR}/BUILDINFO.json" ]] || die "incomplete build output"
[[ -f "${OUTDIR}/licenses/LICENSE.txt" && -f "${OUTDIR}/licenses/AES-Brian-Gladman.txt" \
  && -f "${OUTDIR}/licenses/GCC-RUNTIME-LIBRARY-EXCEPTION.txt" ]] || die "missing license files"
grep -q 'Dr Brian Gladman' "${OUTDIR}/licenses/AES-Brian-Gladman.txt" || die "AES notice missing Gladman"
grep -q 'GCC RUNTIME LIBRARY EXCEPTION' "${OUTDIR}/licenses/GCC-RUNTIME-LIBRARY-EXCEPTION.txt" \
  || die "GCC Runtime Library Exception notice is incomplete"
if find "$OUTDIR" \( -name '*.h' -o -name '*.a' -o -name '*.so' -o -name '*.bat' -o -name '*.pyc' -o -name '__pycache__' \) | grep -q .; then
  die "build output must not contain headers, libraries, .bat files, or Python bytecode"
fi
[[ ! -d "${OUTDIR}/docs" && ! -d "${OUTDIR}/include" && ! -d "${OUTDIR}/lib" ]] \
  || die "build output must not contain docs, headers, or lib directories"

mapfile -t TOOLS < <(bento4_compiled_tools)
mapfile -t WRAPPERS < <(bento4_wrappers)
[[ "${#TOOLS[@]}" -eq 26 && "${#WRAPPERS[@]}" -eq 3 ]] || die "unexpected tool list"
for tool in "${TOOLS[@]}"; do [[ -x "${BINDIR}/${tool}" ]] || die "missing compiled tool: $tool"; done
for wrapper in "${WRAPPERS[@]}"; do
  [[ -x "${BINDIR}/${wrapper}" ]] || die "missing wrapper: $wrapper"
  shebang="$(head -n 1 "${BINDIR}/${wrapper}")"
  [[ "$shebang" =~ ^#![[:space:]]*/bin/bash([[:space:]]|$) || "$shebang" =~ ^#![[:space:]]*/usr/bin/env[[:space:]]+bash([[:space:]]|$) ]] \
    || die "$wrapper is not a bash script: $shebang"
  file -b "${BINDIR}/${wrapper}" | grep -qi 'shell script' || die "$wrapper is not a shell script"
done
SOURCES="${SOURCES:-${ROOT}/work/sources/bento4}"
SRC="${SOURCES}/src"
[[ -d "${SRC}/Source/Python/utils" ]] || bash "${ROOT}/scripts/fetch_sources.sh" "$SOURCES"
shopt -s nullglob
expected_utils=( "${SRC}/Source/Python/utils/"*.py )
utils=( "${UTILDIR}/"*.py )
bin_entries=( "${BINDIR}/"* )
shopt -u nullglob
[[ "${#expected_utils[@]}" -gt 0 ]] || die "pinned source has no Python utils"
[[ "${#utils[@]}" -eq "${#expected_utils[@]}" ]] \
  || die "utils/ has ${#utils[@]} Python files, expected ${#expected_utils[@]}"
for util in "${expected_utils[@]}"; do
  name="$(basename "$util")"
  [[ -f "${UTILDIR}/${name}" ]] || die "missing Python utility: $name"
done
[[ -x "${UTILDIR}/mp4-hls.py" ]] || die "utils/mp4-hls.py is missing or not executable"
[[ "${#bin_entries[@]}" -eq 29 ]] || die "bin/ has ${#bin_entries[@]} entries, expected 29"

python3 - "${OUTDIR}/BUILDINFO.json" "$BENTO4_COMMIT" "$BENTO4_SHA256" "$BUILD_NUMBER" "$PLATFORM" <<'PY'
import json, sys
info = json.load(open(sys.argv[1], encoding="utf-8"))
need = ["bento4_commit","source_sha256","build_number","platform","build_repo_commit","compiler_version","cmake_flags","glibc_requirement","run_id"]
missing = [k for k in need if k not in info]
if missing:
    raise SystemExit("BUILDINFO.json missing keys: " + ", ".join(missing))
commit, sha256, build_number, platform = sys.argv[2:]
if info["bento4_commit"] != commit or info["source_sha256"] != sha256:
    raise SystemExit("BUILDINFO.json source identity mismatch")
if int(info["build_number"]) != int(build_number) or info["platform"] != platform:
    raise SystemExit("BUILDINFO.json build identity mismatch")
PY

is_allowed_needed() {
  case "$1" in
    libc.so.*|libm.so.*|libmvec.so.*|libdl.so.*|libpthread.so.*|librt.so.*|ld-linux-*.so.*) return 0 ;;
    *) return 1 ;;
  esac
}

glibc_version_gt() {
  local -a left_parts=() right_parts=()
  local i max_parts
  IFS=. read -r -a left_parts <<< "$1"
  IFS=. read -r -a right_parts <<< "$2"
  max_parts=${#left_parts[@]}
  ((${#right_parts[@]} > max_parts)) && max_parts=${#right_parts[@]}
  for ((i = 0; i < max_parts; i++)); do
    ((10#${left_parts[i]:-0} > 10#${right_parts[i]:-0})) && return 0
    ((10#${left_parts[i]:-0} < 10#${right_parts[i]:-0})) && return 1
  done
  return 1
}

expected_arch="x86-64"
[[ "$PLATFORM" == "linux/arm64" ]] && expected_arch="aarch64"

for tool in "${TOOLS[@]}"; do
  bin="${BINDIR}/${tool}"
  info="$(file -b "$bin")"
  [[ "$info" == *"ELF 64-bit"* && "$info" == *"$expected_arch"* ]] || die "$bin arch mismatch: $info"
  dyn="$(readelf -d "$bin")"
  printf '%s\n' "$dyn" | grep -Eq 'RPATH|RUNPATH' && die "$bin has RPATH or RUNPATH"
  needed=()
  bad=()
  while IFS= read -r lib; do
    [[ -n "$lib" ]] || continue
    needed+=("$lib")
    is_allowed_needed "$lib" || bad+=("$lib")
  done < <(printf '%s\n' "$dyn" | awk '/\(NEEDED\)/ { gsub(/[][]/, "", $NF); print $NF }')
  ((${#bad[@]} == 0)) || die "$bin has unexpected DT_NEEDED: ${bad[*]}"
  ldd_out="$(ldd "$bin")"
  printf '%s\n' "$ldd_out" | grep -q 'not found' && die "$bin has unresolved ldd libraries"
  ldd_bad=()
  while IFS= read -r lib; do
    [[ -n "$lib" ]] || continue
    is_allowed_needed "$lib" || ldd_bad+=("$lib")
  done < <(printf '%s\n' "$ldd_out" | awk '
    /linux-vdso/ { next }
    /=>/ { print $1; next }
    /^\// { n=$1; sub(".*/", "", n); print n }
  ')
  ((${#ldd_bad[@]} == 0)) || die "$bin ldd reported libraries outside the readelf allowlist: ${ldd_bad[*]}"
  for lib in "${needed[@]}"; do
    printf '%s\n' "$ldd_out" | grep -q "$lib" || die "$bin DT_NEEDED $lib is missing from ldd output"
  done
  too_new=()
  while IFS= read -r version; do
    [[ -n "$version" ]] || continue
    glibc_version_gt "$version" "$MAX_GLIBC_VERSION" && too_new+=("$version")
  done < <(readelf --version-info "$bin" | grep -oE 'GLIBC_[0-9]+(\.[0-9]+)+' | sed 's/^GLIBC_//' | sort -u || true)
  ((${#too_new[@]} == 0)) || die "$bin requires GLIBC newer than ${MAX_GLIBC_VERSION}: ${too_new[*]}"
done

check_cmd() {
  local expect_status="$1" needle1="$2" needle2="$3"
  shift 3
  local status=0 output
  output="$("$@" 2>&1)" || status=$?
  printf '%s\n' "$output"
  [[ "$status" -eq "$expect_status" ]] || die "$* exited ${status}, expected ${expect_status}"
  [[ -z "$needle1" ]] || printf '%s\n' "$output" | grep -q "$needle1" || die "$* missing: $needle1"
  [[ -z "$needle2" ]] || printf '%s\n' "$output" | grep -q "$needle2" || die "$* missing: $needle2"
}

check_cmd 1 'Bento4 Version 1.6.0.0' 'usage: mp4info' "${BINDIR}/mp4info"
check_cmd 0 'Version 2.0.0 r641' '' "${BINDIR}/mp4dash" --help
check_cmd 0 '' '' "${BINDIR}/mp4hls" --help

WORKDIR="$(mktemp -d)"
ffmpeg -hide_banner -y -f lavfi -i "testsrc=duration=8:size=320x240:rate=25" \
  -f lavfi -i "sine=frequency=1000:duration=8" -c:v libx264 -pix_fmt yuv420p -c:a aac -shortest \
  "${WORKDIR}/smoke.mp4"
"${BINDIR}/mp4info" "${WORKDIR}/smoke.mp4" >/dev/null
"${BINDIR}/mp4dump" "${WORKDIR}/smoke.mp4" >/dev/null
"${BINDIR}/mp4hls" --segment-duration=4 --output-dir="${WORKDIR}/hls" "${WORKDIR}/smoke.mp4"
[[ -s "${WORKDIR}/hls/master.m3u8" ]] || die "mp4hls did not produce a non-empty master.m3u8"
"${BINDIR}/mp4fragment" "${WORKDIR}/smoke.mp4" "${WORKDIR}/frag.mp4"
"${BINDIR}/mp4dash" --output-dir="${WORKDIR}/dash" "${WORKDIR}/frag.mp4"
mpd="$(find "${WORKDIR}/dash" -name '*.mpd' -print -quit)"
[[ -n "$mpd" && -s "$mpd" ]] || die "mp4dash did not produce a non-empty MPD"

docker run --rm -v "${OUTDIR}:/bento4:ro" -w /bento4 python:3.13.16-slim-trixie@sha256:cf50a4f6ac4f026458b08d5222023d700ac806410dff5e9ca8728fa44f2b850f bash -lc '
  set +e
  out="$(bin/mp4info 2>&1)"; status=$?
  printf "%s\n" "$out"
  [ "$status" -eq 1 ] || exit 1
  printf "%s\n" "$out" | grep -q "Bento4 Version 1.6.0.0" || exit 1
  printf "%s\n" "$out" | grep -q "usage: mp4info" || exit 1
  bin/mp4hls --help >/dev/null
'

strip_python_bytecode "$OUTDIR"
printf 'Verified %s Bento4 build in %s\n' "$PLATFORM" "$OUTDIR"
