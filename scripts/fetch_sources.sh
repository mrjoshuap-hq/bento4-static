#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Download and verify the pinned Bento4 tarball against the commit tree.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib.sh
source "${ROOT}/scripts/lib.sh"

if [[ "${1-}" == "-h" || "${1-}" == "--help" ]]; then
  echo "Usage: scripts/fetch_sources.sh [output-dir]"
  exit 0
fi
[[ $# -le 1 ]] || die "Usage: scripts/fetch_sources.sh [output-dir]"

need_cmd curl
need_cmd sha256sum
need_cmd tar
need_cmd gzip
need_cmd git
need_cmd python3
load_bento4_pin

OUTDIR="${1:-${ROOT}/work/sources/bento4}"
mkdir -p "$OUTDIR"
ARCHIVE="${OUTDIR}/${BENTO4_TARBALL}"
EXTRACT="${OUTDIR}/src"
GITDIR="${OUTDIR}/git"
TARFILE="${OUTDIR}/${BENTO4_TARBALL%.gz}"

printf 'Downloading %s\n' "$BENTO4_URL"
curl -fL --connect-timeout 20 --retry 8 --retry-delay 5 --retry-max-time 180 --retry-all-errors \
  -o "$ARCHIVE" "$BENTO4_URL"
printf '%s  %s\n' "$BENTO4_SHA256" "$ARCHIVE" | sha256sum -c

gzip -dc "$ARCHIVE" > "$TARFILE"
TAR_COMMIT="$(git get-tar-commit-id < "$TARFILE")"
[[ "$TAR_COMMIT" == "$BENTO4_COMMIT" ]] \
  || die "git get-tar-commit-id reported '${TAR_COMMIT:-missing}', expected $BENTO4_COMMIT"

rm -rf "$EXTRACT" "$GITDIR"
mkdir -p "$EXTRACT" "$GITDIR"
tar -xf "$TARFILE" -C "$EXTRACT" --strip-components=1

git -C "$GITDIR" init -q
git -C "$GITDIR" remote add origin https://github.com/axiomatic-systems/Bento4.git
git -C "$GITDIR" fetch --depth 1 origin "$BENTO4_COMMIT"
git -C "$GITDIR" checkout -q --detach FETCH_HEAD
GIT_HEAD="$(git -C "$GITDIR" rev-parse HEAD)"
[[ "$GIT_HEAD" == "$BENTO4_COMMIT" ]] \
  || die "git rev-parse HEAD reported '$GIT_HEAD', expected $BENTO4_COMMIT"

python3 - "$EXTRACT" "$GITDIR" <<'PY'
import hashlib, os, subprocess, sys
extract, gitdir = sys.argv[1], sys.argv[2]
tracked = [p.decode() for p in subprocess.check_output(["git", "-C", gitdir, "ls-files", "-z"]).split(b"\0") if p]
if not tracked:
    raise SystemExit("git tracked tree is empty")

def digest(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()

extracted = set()
for root, dirs, files in os.walk(extract):
    dirs[:] = [d for d in dirs if d != ".git"]
    for name in files:
        extracted.add(os.path.relpath(os.path.join(root, name), extract).replace(os.sep, "/"))
missing = [p for p in tracked if p not in extracted]
extra = sorted(extracted.difference(tracked))
if missing or extra:
    raise SystemExit(f"extracted tree mismatch: missing={missing[:8]} extra={extra[:8]}")
bad = [rel for rel in tracked if digest(os.path.join(extract, rel)) != digest(os.path.join(gitdir, rel))]
if bad:
    raise SystemExit("extracted files differ from the pinned commit: " + ", ".join(bad[:8]))
print(f"extracted tree matches {len(tracked)} tracked files")
PY

rm -f "$TARFILE"
printf 'Pinned Bento4 sources downloaded and verified in %s\n' "$OUTDIR"
