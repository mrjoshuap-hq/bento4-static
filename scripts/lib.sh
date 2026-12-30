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

bento4_platform_tag() {
  local platform="$1" source_pair="${2:-false}" tag
  validate_linux_platform "$platform"
  tag="bento4-${BENTO4_VERSION}-${BENTO4_COMMIT:0:12}-build${BUILD_NUMBER}-linux-$(platform_arch "$platform")"
  [[ "$source_pair" == "true" ]] && tag="${tag}-source"
  printf '%s\n' "$tag"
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
