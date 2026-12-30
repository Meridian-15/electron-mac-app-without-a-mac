#!/bin/bash
# Packages unsigned Apple silicon (arm64) and Intel (x64) .dmg and .zip builds with electron-builder.
# Needs no Apple account and no signing secrets.
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"

product_name="$(pkg_meta productName)"
out_dir="$(pkg_meta outputDir)"

rm -rf "$out_dir"
CSC_IDENTITY_AUTO_DISCOVERY=false npx electron-builder \
  --mac dmg zip --arm64 --x64 --publish never \
  -c.mac.identity=null

arm_app="$(find_app_bundle "$out_dir/mac-arm64" "$product_name" || true)"
x64_app="$(find_app_bundle "$out_dir/mac" "$product_name" || true)"

if [ -z "$arm_app" ] || [ -z "$x64_app" ]; then
  stop "Missing packed .app bundle" "Expected packed .app bundles in $out_dir/mac-arm64 and $out_dir/mac."
fi

if command -v lipo >/dev/null 2>&1; then
  arm_bin="$arm_app/Contents/MacOS/$product_name"
  x64_bin="$x64_app/Contents/MacOS/$product_name"
  arm_archs="$(lipo -archs "$arm_bin")"
  x64_archs="$(lipo -archs "$x64_bin")"
  echo "Apple silicon binary architectures: $arm_archs"
  echo "Intel binary architectures: $x64_archs"
  case " $arm_archs " in
    *" arm64 "*) ;;
    *) stop "Unexpected arm64 binary architecture" "Expected arm64 in $arm_bin, found: $arm_archs" ;;
  esac
  case " $x64_archs " in
    *" x86_64 "*) ;;
    *) stop "Unexpected x64 binary architecture" "Expected x86_64 in $x64_bin, found: $x64_archs" ;;
  esac
fi

for pattern in "*-arm64.dmg" "*-arm64.zip" "*-x64.dmg" "*-x64.zip"; do
  match="$(find "$out_dir" -maxdepth 1 -type f -name "$pattern" | head -n 1 || true)"
  if [ -z "$match" ] || [ ! -s "$match" ]; then
    stop "Missing macOS build artifact" "Expected a non-empty file matching $out_dir/$pattern after electron-builder finished."
  fi
  echo "Built: $match ($(wc -c < "$match" | tr -d ' ') bytes)"
done
