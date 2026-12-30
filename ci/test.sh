#!/bin/bash
# Runs the app's test script using the detected package manager (skips if no test script is defined).
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"

run_tests
