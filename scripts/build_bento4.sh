#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Native Linux build of the pinned Bento4 tools.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib.sh
source "${ROOT}/scripts/lib.sh"

if [[ "${1-}" == "-h" || "${1-}" == "--help" ]]; then
  echo "Usage: scripts/build_bento4.sh <linux/amd64|linux/arm64> [output-dir]"
  exit 0
fi
[[ $# -ge 1 && $# -le 2 ]] || die "Usage: scripts/build_bento4.sh <linux/amd64|linux/arm64> [output-dir]"

PLATFORM="$1"
need_cmd cmake; need_cmd gcc; need_cmd g++; need_cmd strip
need_cmd python3; need_cmd install; need_cmd nproc; need_cmd git; need_cmd readelf
load_bento4_pin
require_native_linux "$PLATFORM"

OUTDIR="${2:-${ROOT}/out/$(platform_outdir_name "$PLATFORM")}"
SOURCES="${SOURCES:-${ROOT}/work/sources/bento4}"
WORKDIR="${WORKDIR:-${ROOT}/work/$(platform_outdir_name "$PLATFORM")}"
SRC="${SOURCES}/src"
BUILD="${WORKDIR}/cmake"
CMAKE_FLAGS=(-DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBRARY=OFF -DBUILD_APPS=ON
  -DCMAKE_EXE_LINKER_FLAGS="-static-libgcc -static-libstdc++")

# Always re-fetch and recheck: never reuse an extracted tree without verification.
bash "${ROOT}/scripts/fetch_sources.sh" "$SOURCES"
[[ -d "$SRC" ]] || die "extracted Bento4 source missing: $SRC"

rm -rf "$WORKDIR" "$OUTDIR"
mkdir -p "$BUILD" "${OUTDIR}/bin" "${OUTDIR}/utils" "${OUTDIR}/licenses"
export CC=gcc CXX=g++

cmake -S "$SRC" -B "$BUILD" "${CMAKE_FLAGS[@]}"
cmake --build "$BUILD" --config Release -j"$(nproc)"

mapfile -t TOOLS < <(bento4_compiled_tools)
[[ "${#TOOLS[@]}" -eq 26 ]] || die "expected 26 compiled tools"
for tool in "${TOOLS[@]}"; do
  [[ -f "${BUILD}/${tool}" ]] || die "missing built tool: ${BUILD}/${tool}"
  install -m 0755 "${BUILD}/${tool}" "${OUTDIR}/bin/${tool}"
  strip "${OUTDIR}/bin/${tool}"
done

for wrapper in mp4dash mp4dashclone mp4hls; do
  cp "${SRC}/Source/Python/wrappers/${wrapper}" "${OUTDIR}/bin/${wrapper}"
  chmod 0755 "${OUTDIR}/bin/${wrapper}"
done
compgen -G "${OUTDIR}/bin/*.bat" >/dev/null && die "Windows .bat wrappers must not be copied"

shopt -s nullglob
utils=( "${SRC}/Source/Python/utils/"*.py )
shopt -u nullglob
[[ "${#utils[@]}" -gt 0 ]] || die "no Python utils found"
for util in "${utils[@]}"; do
  cp "$util" "${OUTDIR}/utils/$(basename "$util")"
done
chmod 0755 "${OUTDIR}/utils/mp4-hls.py"
strip_python_bytecode "$OUTDIR"

install -m 0644 "${SRC}/Documents/LICENSE.txt" "${OUTDIR}/licenses/LICENSE.txt"
python3 - "${SRC}/Source/C++/Crypto/Ap4AesBlockCipher.cpp" \
  "${OUTDIR}/licenses/AES-Brian-Gladman.txt" \
  "${OUTDIR}/licenses/GCC-RUNTIME-LIBRARY-EXCEPTION.txt" \
  "$OUTDIR" "$PLATFORM" "$BENTO4_COMMIT" "$BENTO4_SHA256" "$BUILD_NUMBER" \
  "$(git -C "$ROOT" rev-parse HEAD)" "$(g++ --version | head -n 1)" \
  "${CMAKE_FLAGS[*]}" "${GITHUB_RUN_ID:-local}" <<'PY'
import glob, json, os, re, subprocess, sys
aes_src, aes_dst, gcc_dst, outdir, platform, commit, sha256, build_number, repo, compiler, flags, run_id = sys.argv[1:]
text = open(aes_src, encoding="utf-8", errors="replace").read()
start = text.find("Copyright (c) 2001, Dr Brian Gladman")
end = text.find("Issue Date:", start)
if start < 0 or end < 0:
    raise SystemExit("Brian Gladman AES notice not found")
open(aes_dst, "w", encoding="utf-8").write(text[start:text.find("\n", end)].strip() + "\n")

gcc_text = ""
for path in sorted(glob.glob("/usr/share/doc/gcc-*-base/copyright")) + sorted(glob.glob("/usr/share/doc/libstdc++*/copyright")):
    body = open(path, encoding="utf-8", errors="replace").read()
    marker = "GCC RUNTIME LIBRARY EXCEPTION"
    idx = body.find(marker)
    if idx >= 0:
        rest = body[idx:]
        stop = rest.find("\n\nlibquadmath/")
        gcc_text = rest[:stop if stop > 0 else None].strip() + "\n"
        break
if "GCC RUNTIME LIBRARY EXCEPTION" not in gcc_text:
    raise SystemExit("GCC Runtime Library Exception notice not found on the build host")
open(gcc_dst, "w", encoding="utf-8").write(gcc_text)

versions = set()
bindir = os.path.join(outdir, "bin")
for name in os.listdir(bindir):
    path = os.path.join(bindir, name)
    info = subprocess.run(["file", "-b", path], check=True, capture_output=True, text=True).stdout
    if "ELF" not in info:
        continue
    dump = subprocess.check_output(["readelf", "--version-info", path], text=True)
    versions.update(re.findall(r"GLIBC_([0-9]+(?:\.[0-9]+)+)", dump))
glibc = max(versions, key=lambda v: tuple(int(p) for p in v.split("."))) if versions else "none"
payload = {
    "bento4_commit": commit,
    "source_sha256": sha256,
    "build_number": int(build_number),
    "platform": platform,
    "build_repo_commit": repo,
    "compiler_version": compiler,
    "cmake_flags": flags,
    "glibc_requirement": glibc,
    "run_id": run_id,
}
with open(os.path.join(outdir, "BUILDINFO.json"), "w", encoding="utf-8") as fh:
    json.dump(payload, fh, indent=2)
    fh.write("\n")
PY

printf 'Built Bento4 %s for %s in %s\n' "$BENTO4_VERSION" "$PLATFORM" "$OUTDIR"
