#!/bin/bash
# Starts the packed Apple silicon .app bundle, proves it opens a window and exits with code 0,
# and verifies the PNG captured by Electron's own webContents.capturePage().
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"

product_name="$(pkg_meta productName)"
out_dir="$(pkg_meta outputDir)"
out_png="${CI_SMOKE_PNG:-ci-out/window.png}"
timeout_sec="${CI_SMOKE_TIMEOUT:-60}"

app_bundle="${CI_APP_PATH:-$(find_app_bundle "$out_dir/mac-arm64" "$product_name" || true)}"
if [ -z "$app_bundle" ] || [ ! -d "$app_bundle" ]; then
  stop "Missing packed Apple silicon app" "Run ci/build-unsigned.sh before ci/smoke-test.sh (looked in $out_dir/mac-arm64)."
fi

exec_name="$product_name"
if [ -f "$app_bundle/Contents/Info.plist" ] && command -v plutil >/dev/null 2>&1; then
  plist_exec="$(plutil -extract CFBundleExecutable raw "$app_bundle/Contents/Info.plist" 2>/dev/null || true)"
  if [ -n "$plist_exec" ]; then
    exec_name="$plist_exec"
  fi
fi

app_bin="$app_bundle/Contents/MacOS/$exec_name"
if [ ! -x "$app_bin" ]; then
  stop "Packed app executable not found" "Expected executable at $app_bin."
fi

mkdir -p "$(dirname "$out_png")"
rm -f "$out_png"

run_attempt() {
  local label="$1"
  shift
  rm -f "$out_png"
  echo "Smoke test ($label): $app_bin $*"
  if ELECTRON_SMOKE_OUT="$out_png" run_with_timeout "$timeout_sec" "$app_bin" "$@"; then
    if verify_png "$out_png"; then
      return 0
    fi
  fi
  return 1
}

if run_attempt "default GPU"; then
  exit 0
fi

echo "First launch attempt failed; retrying once with --disable-gpu." >&2
if run_attempt "software fallback" --disable-gpu; then
  exit 0
fi

stop "Packed Electron app failed smoke test" "Launching $app_bin did not exit 0 with a valid capturePage() PNG at $out_png."
