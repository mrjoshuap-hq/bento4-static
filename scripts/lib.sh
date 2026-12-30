#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Shared helpers for bento4-static scripts. Sourced, not executed.

repo_root() {
  local here
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  printf '%s\n' "$here"
}

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"
}

bento4_pin_file() {
  printf '%s\n' "${BENTO4_PIN_FILE:-$(repo_root)/pins/bento4.pin}"
}

load_bento4_pin() {
  local file key value
  file="$(bento4_pin_file)"
  [[ -f "$file" ]] || die "pin file not found: $file"
  unset BENTO4_VERSION BENTO4_COMMIT BENTO4_TARBALL BENTO4_URL BENTO4_SHA256
  unset BUILD_NUMBER IMAGE_NAME IMAGE_NAME_DEV
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ "$line" =~ ^[[:space:]]*$ ]] && continue
    [[ "$line" =~ ^[[:space:]]*# ]] && continue
    [[ "$line" =~ ^([A-Z0-9_]+)=(.*)$ ]] || die "invalid pin line: $line"
    key="${BASH_REMATCH[1]}"
    value="${BASH_REMATCH[2]}"
    printf -v "$key" '%s' "$value"
  done < "$file"
  validate_bento4_pin
}

is_floating_ref() {
  local value="${1,,}"
  case "$value" in
    master|main|head|trunk|develop|latest) return 0 ;;
  esac
  [[ "$value" == refs/heads/* || "$value" == refs/tags/* ]]
}

validate_bento4_pin() {
  local required=(
    BENTO4_VERSION BENTO4_COMMIT BENTO4_TARBALL BENTO4_URL BENTO4_SHA256
    BUILD_NUMBER IMAGE_NAME IMAGE_NAME_DEV
  )
  local name
  for name in "${required[@]}"; do
    [[ -n "${!name-}" ]] || die "pin is missing $name"
  done
  if is_floating_ref "$BENTO4_COMMIT" || is_floating_ref "$BENTO4_TARBALL"; then
    die "pin must not use a floating ref such as master, HEAD, or a branch name"
  fi
  [[ "$BENTO4_COMMIT" =~ ^[0-9a-f]{40}$ ]] \
    || die "BENTO4_COMMIT must be a 40-character hex commit, got: $BENTO4_COMMIT"
  [[ "$BENTO4_SHA256" =~ ^[0-9a-f]{64}$ ]] || die "BENTO4_SHA256 must be a 64-character hex digest"
  [[ "$BUILD_NUMBER" =~ ^[1-9][0-9]*$ ]] || die "BUILD_NUMBER must be a positive integer"
  [[ "$BENTO4_VERSION" == "1.6.0.0" ]] || die "unexpected BENTO4_VERSION: $BENTO4_VERSION"
  [[ "$BENTO4_TARBALL" == "Bento4-${BENTO4_COMMIT}.tar.gz" ]] || die "unexpected BENTO4_TARBALL"
  [[ "$BENTO4_URL" == "https://codeload.github.com/axiomatic-systems/Bento4/tar.gz/${BENTO4_COMMIT}" ]] \
    || die "BENTO4_URL must be the pinned codeload tarball for BENTO4_COMMIT"
  [[ "$IMAGE_NAME" == "ghcr.io/mrjoshuap-hq/bento4-static" ]] || die "unexpected IMAGE_NAME"
  [[ "$IMAGE_NAME_DEV" == "ghcr.io/mrjoshuap-hq/bento4-static-dev" ]] || die "unexpected IMAGE_NAME_DEV"
}

validate_linux_platform() {
  case "$1" in
    linux/amd64|linux/arm64) ;;
    *) die "unsupported platform '$1' (expected linux/amd64 or linux/arm64)" ;;
  esac
}

platform_arch() {
  case "$1" in
    linux/amd64) printf '%s\n' amd64 ;;
    linux/arm64) printf '%s\n' arm64 ;;
    *) die "unsupported platform '$1'" ;;
  esac
}

platform_uname_m() {
  case "$1" in
    linux/amd64) printf '%s\n' x86_64 ;;
    linux/arm64) printf '%s\n' aarch64 ;;
    *) die "unsupported platform '$1'" ;;
  esac
}

platform_outdir_name() {
  printf '%s\n' "${1//\//-}"
}

require_native_linux() {
  local platform="$1"
  validate_linux_platform "$platform"
  [[ "$(uname -s)" == "Linux" ]] || die "$platform builds must run on Linux"
  [[ "$(uname -m)" == "$(platform_uname_m "$platform")" ]] \
    || die "$platform builds must run on a native $(platform_uname_m "$platform") host"
}

bento4_identity() {
  printf 'bento4-%s-g%s\n' "$BENTO4_VERSION" "${BENTO4_COMMIT:0:8}"
}

bento4_image_name() {
  local dev="${1:-false}"
  if [[ "$dev" == "true" ]]; then
    printf '%s\n' "$IMAGE_NAME_DEV"
  else
    printf '%s\n' "$IMAGE_NAME"
  fi
}

bento4_platform_tag() {
  local platform="$1" source_pair="${2:-false}" dev="${3:-false}" run_id="${4:-}" tag
  validate_linux_platform "$platform"
  if [[ "$dev" == "true" ]]; then
    [[ -n "$run_id" ]] || die "dev tags require a run id"
    tag="$(bento4_identity)-dev.${run_id}-linux-$(platform_arch "$platform")"
  else
    tag="$(bento4_identity)-build${BUILD_NUMBER}-linux-$(platform_arch "$platform")"
  fi
  [[ "$source_pair" == "true" ]] && tag="${tag}-source"
  printf '%s\n' "$tag"
}

# Production GitHub Release / git tag for the current pin, e.g. bento4-1.6.0.0-gebe3afb7-build1.
bento4_release_tag() {
  printf '%s-build%s\n' "$(bento4_identity)" "$BUILD_NUMBER"
}

strip_python_bytecode() {
  local dir="$1"
  [[ -d "$dir" ]] || return 0
  find "$dir" \( -type d -name '__pycache__' -o -name '*.pyc' -o -name '*.pyo' \) -exec rm -rf {} +
}

write_sha256sums() {
  local dir="$1"
  (
    cd "$dir" || die "cannot enter payload directory: $dir"
    mapfile -t files < <(find . -type f ! -name SHA256SUMS ! -name '*.pyc' ! -path '*/__pycache__/*' -printf '%P\n' | LC_ALL=C sort)
    [[ "${#files[@]}" -gt 0 ]] || die "no payload files to checksum in $dir"
    sha256sum "${files[@]}" > SHA256SUMS
  )
}

ghcr_registry_token() {
  local image="${1:-${IMAGE_NAME}}"
  local repo="${image#ghcr.io/}"
  local user token_json token status
  user="${GHCR_USERNAME:-${GITHUB_ACTOR:-x-access-token}}"
  token="${GHCR_TOKEN:-${GITHUB_TOKEN:-${GH_TOKEN:-}}}"
  need_cmd curl
  need_cmd jq
  if [[ -n "$token" ]]; then
    status="$(curl -sS -o /tmp/bento4-static-ghcr-token.json -w '%{http_code}' -u "${user}:${token}" \
      "https://ghcr.io/token?service=ghcr.io&scope=repository:${repo}:pull")"
  else
    status="$(curl -sS -o /tmp/bento4-static-ghcr-token.json -w '%{http_code}' \
      "https://ghcr.io/token?service=ghcr.io&scope=repository:${repo}:pull")"
  fi
  token_json="$(cat /tmp/bento4-static-ghcr-token.json 2>/dev/null || true)"
  token="$(jq -r '.token // empty' <<<"$token_json" 2>/dev/null || true)"
  if [[ "$status" != "200" || -z "$token" ]]; then
    die "unable to obtain a GHCR pull token for ${repo} (HTTP ${status})"
  fi
  printf '%s\n' "$token"
}

ghcr_manifest_status() {
  local image="$1" tag="$2" repo="${1#ghcr.io/}" token status
  token="$(ghcr_registry_token "$image")"
  status="$(curl -sS -o /tmp/bento4-static-ghcr-manifest.json -w '%{http_code}' \
    -H "Authorization: Bearer ${token}" \
    -H "Accept: application/vnd.oci.image.index.v1+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json, application/vnd.docker.distribution.manifest.list.v2+json" \
    "https://ghcr.io/v2/${repo}/manifests/${tag}")"
  printf '%s\n' "$status"
}

# Prints the immutable sha256 digest for an existing GHCR tag. Fails if missing.
ghcr_manifest_digest() {
  local image="$1" tag="$2" repo="${1#ghcr.io/}" token headers status digest
  token="$(ghcr_registry_token "$image")"
  headers="$(mktemp)"
  status="$(curl -sS -D "$headers" -o /tmp/bento4-static-ghcr-manifest.json -w '%{http_code}' \
    -H "Authorization: Bearer ${token}" \
    -H "Accept: application/vnd.oci.image.index.v1+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json, application/vnd.docker.distribution.manifest.list.v2+json" \
    "https://ghcr.io/v2/${repo}/manifests/${tag}")"
  if [[ "$status" != "200" ]]; then
    rm -f "$headers"
    die "GHCR digest lookup failed for ${image}:${tag} (HTTP ${status})"
  fi
  digest="$(awk 'tolower($0) ~ /^docker-content-digest:/ { gsub("\r", "", $2); print $2; exit }' "$headers")"
  rm -f "$headers"
  [[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] \
    || die "missing or invalid GHCR digest for ${image}:${tag}"
  printf '%s\n' "$digest"
}

ghcr_list_tags() {
  local image="$1" repo="${1#ghcr.io/}" token status body
  token="$(ghcr_registry_token "$image")"
  body="$(mktemp)"
  status="$(curl -sS -o "$body" -w '%{http_code}' \
    -H "Authorization: Bearer ${token}" \
    "https://ghcr.io/v2/${repo}/tags/list")"
  case "$status" in
    200) jq -r '.tags[]?' "$body" ;;
    404) ;;
    *)
      cat "$body" >&2 || true
      rm -f "$body"
      die "GHCR tags/list failed with HTTP $status for $repo"
      ;;
  esac
  rm -f "$body"
}

bento4_compiled_tools() {
  printf '%s\n' aac2mp4 avcinfo fixaacsampledescription hevcinfo mp42aac mp42avc \
    mp42hevc mp42hls mp42ts mp4audioclip mp4compact mp4dcfpackager mp4decrypt \
    mp4diff mp4dump mp4edit mp4encrypt mp4extract mp4fragment mp4iframeindex \
    mp4info mp4mux mp4pssh mp4rtphintinfo mp4split mp4tag
}

bento4_wrappers() {
  printf '%s\n' mp4dash mp4dashclone mp4hls
}
