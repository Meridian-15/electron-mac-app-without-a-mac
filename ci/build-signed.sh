#!/bin/bash
# Builds signed (and optionally notarized + stapled) Apple silicon and Intel .dmg and .zip builds.
#   ci/build-signed.sh             sign only (Developer ID Application)
#   ci/build-signed.sh notarize    sign, notarize via xcrun notarytool, and verify stapled ticket
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"

mode="${1:-sign}"
product_name="$(pkg_meta productName)"
out_dir="$(pkg_meta outputDir)"

if [ -z "${CSC_LINK:-}" ] || [ -z "${CSC_KEY_PASSWORD:-}" ]; then
  stop "Missing signing secrets" "Set CSC_LINK and CSC_KEY_PASSWORD before running ci/build-signed.sh."
fi

# Strip accidental newlines from base64 CSC_LINK values copied from Windows or terminals.
clean_csc_link="$(printf '%s' "$CSC_LINK" | tr -d '\r\n')"
export CSC_LINK="$clean_csc_link"

cleanup() {
  rm -f "$NOTARIZE_KEY_FILE"
}
trap cleanup EXIT

extra_args=(-c.forceCodeSigning=true)
if [ "$mode" = "notarize" ]; then
  if [ -z "${APPLE_API_KEY:-}" ] || [ -z "${APPLE_API_KEY_ID:-}" ] || [ -z "${APPLE_API_ISSUER:-}" ]; then
    stop "Missing notarization secrets" "Set APPLE_API_KEY, APPLE_API_KEY_ID, and APPLE_API_ISSUER before running ci/build-signed.sh notarize."
  fi
  "$(dirname "$0")/notarize-key.sh" >/dev/null
  export APPLE_API_KEY="$NOTARIZE_KEY_FILE"
else
  extra_args+=(-c.mac.notarize=false)
fi

rm -rf "$out_dir"
npx electron-builder \
  --mac dmg zip --arm64 --x64 --publish never \
  "${extra_args[@]}"

arm_app="$(find_app_bundle "$out_dir/mac-arm64" "$product_name" || true)"
x64_app="$(find_app_bundle "$out_dir/mac" "$product_name" || true)"
if [ -z "$arm_app" ] || [ -z "$x64_app" ]; then
  stop "Missing signed .app bundle" "Expected signed .app bundles in $out_dir/mac-arm64 and $out_dir/mac."
fi

for app_path in "$arm_app" "$x64_app"; do
  echo "Verifying code signature: $app_path"
  codesign --verify --deep --strict --verbose=2 "$app_path"
  if [ "$mode" = "notarize" ]; then
    echo "Verifying stapled notarization ticket: $app_path"
    xcrun stapler validate "$app_path"
    spctl -a -vvv -t exec "$app_path"
  fi
done

for pattern in "*-arm64.dmg" "*-arm64.zip" "*-x64.dmg" "*-x64.zip"; do
  match="$(find "$out_dir" -maxdepth 1 -type f -name "$pattern" | head -n 1 || true)"
  if [ -z "$match" ] || [ ! -s "$match" ]; then
    stop "Missing signed macOS artifact" "Expected a non-empty file matching $out_dir/$pattern."
  fi
  echo "Built signed artifact: $match ($(wc -c < "$match" | tr -d ' ') bytes)"
done
