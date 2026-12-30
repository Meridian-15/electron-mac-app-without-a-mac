#!/bin/bash
# Prepares ci-out before a job and removes temporary signing/notarization files afterward.
#   ci/clean.sh before
#   ci/clean.sh after
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"

mode="${1:-after}"
rm -f "$NOTARIZE_KEY_FILE"

if [ "$mode" = "before" ]; then
  rm -rf "$CI_OUT_DIR"
  mkdir -p "$CI_OUT_DIR"
fi
