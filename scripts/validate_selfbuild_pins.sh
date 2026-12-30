#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Validate pins/bento4.pin. Used by pull-request checks.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib.sh
source "${ROOT}/scripts/lib.sh"

load_bento4_pin

printf 'bento4 pin ok: %s %s build%s\n' "$BENTO4_VERSION" "$BENTO4_COMMIT" "$BUILD_NUMBER"
printf '  tarball %s\n' "$BENTO4_URL"
printf '  sha256 %s\n' "$BENTO4_SHA256"
printf '  planned tags %s and %s\n' \
  "$(bento4_platform_tag linux/amd64)" \
  "$(bento4_platform_tag linux/amd64 true)"
