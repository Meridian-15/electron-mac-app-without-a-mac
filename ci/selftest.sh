#!/bin/bash
# Fast offline checks for scripts, JS syntax, sandbox-safe preload, unit tests, metadata and
# package-manager detection, artifact staging, entitlements, secret checks, .p8 materialization,
# mocked signing/smoke-test runs, OpenSSL -legacy .p12 export, and workflow permissions.
# Needs no Electron install and no Apple account.
set -euo pipefail

cd "$(dirname "$0")/.."
passed=0

ok() {
  passed=$((passed + 1))
  printf 'PASS: %s\n' "$1"
}

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# 1. Shell syntax check on every script.
for s in ci/*.sh; do
  bash -n "$s" || fail "bash -n $s"
done
ok "bash -n on all ci/*.sh scripts"

# 2. JavaScript syntax, sandbox-safe preload contract, and unit tests.
for f in src/logic.js src/main.js src/preload.js test/logic.test.js; do
  node --check "$f" || fail "node --check $f"
done
node - <<'NODE'
const fs = require('node:fs');
const preload = fs.readFileSync('src/preload.js', 'utf8');
const requires = [...preload.matchAll(/require\s*\(\s*['"]([^'"]+)['"]\s*\)/g)].map((m) => m[1]);
if (requires.length === 0 || requires.some((r) => r !== 'electron' && r !== 'electron/renderer' && r !== 'electron/common')) {
  console.error('Sandboxed preload may only require electron:', requires);
  process.exit(1);
}
const main = fs.readFileSync('src/main.js', 'utf8');
if (!main.includes('sandbox: true') || !main.includes('starter-info:get')) {
  console.error('src/main.js missing sandbox: true or starter-info:get IPC handler');
  process.exit(1);
}
NODE
node --test test/logic.test.js >/dev/null
ok "JavaScript syntax, sandbox-safe preload, and unit tests"

# 3. package.json, electron-builder.json/.yml fallback, and monorepo APP_DIR resolution.
# shellcheck source=ci/common.sh
. ci/common.sh
[ "$(pkg_meta name)" = "electron-mac-starter" ] || fail "name mismatch"
[ "$(pkg_meta version)" = "0.1.0" ] || fail "version mismatch"
[ "$(pkg_meta productName)" = "Electron Mac Starter" ] || fail "productName mismatch"
[ "$(pkg_meta appId)" = "com.example.electronmacstarter" ] || fail "appId mismatch"
[ "$(pkg_meta outputDir)" = "dist" ] || fail "outputDir mismatch"

mkdir -p "$tmp/yaml-app"
cat > "$tmp/yaml-app/package.json" <<'JSON'
{ "name": "yaml-starter", "version": "1.2.0" }
JSON
cat > "$tmp/yaml-app/electron-builder.yml" <<'YAML'
appId: org.example.yamlstarter
productName: "YAML Starter"
directories:
  output: release
YAML
[ "$(CI_PACKAGE_JSON="$tmp/yaml-app/package.json" pkg_meta productName)" = "YAML Starter" ] || fail "yml productName mismatch"
[ "$(CI_PACKAGE_JSON="$tmp/yaml-app/package.json" pkg_meta appId)" = "org.example.yamlstarter" ] || fail "yml appId mismatch"
[ "$(CI_PACKAGE_JSON="$tmp/yaml-app/package.json" pkg_meta outputDir)" = "release" ] || fail "yml outputDir mismatch"

mkdir -p "$tmp/mono/apps/desktop"
cat > "$tmp/mono/pnpm-lock.yaml" <<'LOCK'
lockfileVersion: '9.0'
LOCK
cat > "$tmp/mono/apps/desktop/package.json" <<'JSON'
{ "name": "mono-desktop", "version": "0.5.0", "build": { "productName": "Mono App", "directories": { "output": "out" } } }
JSON
mono_pm="$(CI_REPO_ROOT="$tmp/mono" APP_DIR="apps/desktop" bash -c '. ci/common.sh; detect_pkg_manager')"
mono_root="$(CI_REPO_ROOT="$tmp/mono" APP_DIR="apps/desktop" bash -c '. ci/common.sh; install_root_dir')"
mono_out="$(CI_REPO_ROOT="$tmp/mono" APP_DIR="apps/desktop" bash -c '. ci/common.sh; resolved_output_dir')"
[ "$mono_pm" = "pnpm" ] || fail "monorepo pnpm detection failed: $mono_pm"
[ "$mono_root" = "$tmp/mono" ] || fail "monorepo install_root_dir failed: $mono_root"
[ "$mono_out" = "$tmp/mono/apps/desktop/out" ] || fail "monorepo output dir failed: $mono_out"

for pair in "yarn.lock:yarn" "bun.lock:bun" "package-lock.json:npm"; do
  lf="${pair%%:*}"
  want="${pair##*:}"
  d="$tmp/pm-$want"
  mkdir -p "$d"
  : > "$d/$lf"
  echo '{}' > "$d/package.json"
  got="$(CI_REPO_ROOT="$d" APP_DIR="." bash -c '. ci/common.sh; detect_pkg_manager')"
  [ "$got" = "$want" ] || fail "detect_pkg_manager $lf -> $got (wanted $want)"
done
ok "package.json, electron-builder.yml, monorepo, and package-manager detection"

# 4. Artifact staging supports both explicit *-arm64/-x64 names and electron-builder defaults.
mkdir -p "$tmp/out-explicit" "$tmp/stage-explicit"
for f in app-0.1.0-arm64.dmg app-0.1.0-arm64.zip app-0.1.0-x64.dmg app-0.1.0-x64.zip; do
  echo "data" > "$tmp/out-explicit/$f"
done
stage_mac_artifacts "$tmp/out-explicit" "$tmp/stage-explicit" >/dev/null
[ -s "$tmp/stage-explicit/arm64/app-0.1.0-arm64.dmg" ] || fail "explicit arm64 dmg missing"
[ -s "$tmp/stage-explicit/arm64/app-0.1.0-arm64.zip" ] || fail "explicit arm64 zip missing"
[ -s "$tmp/stage-explicit/x64/app-0.1.0-x64.dmg" ] || fail "explicit x64 dmg missing"
[ -s "$tmp/stage-explicit/x64/app-0.1.0-x64.zip" ] || fail "explicit x64 zip missing"

mkdir -p "$tmp/out-default" "$tmp/stage-default"
for f in "My App-1.0.0-arm64.dmg" "My App-1.0.0-arm64-mac.zip" "My App-1.0.0.dmg" "My App-1.0.0-mac.zip"; do
  echo "data" > "$tmp/out-default/$f"
done
stage_mac_artifacts "$tmp/out-default" "$tmp/stage-default" >/dev/null
[ -s "$tmp/stage-default/arm64/My App-1.0.0-arm64.dmg" ] || fail "default arm64 dmg missing"
[ -s "$tmp/stage-default/arm64/My App-1.0.0-arm64-mac.zip" ] || fail "default arm64 zip missing"
[ -s "$tmp/stage-default/x64/My App-1.0.0.dmg" ] || fail "default x64 dmg missing"
[ -s "$tmp/stage-default/x64/My App-1.0.0-mac.zip" ] || fail "default x64 zip missing"
ok "artifact staging for explicit and default electron-builder filenames"

# 5. Entitlements plist syntax and required Hardened Runtime keys.
for plist in build/entitlements.mac.plist build/entitlements.mac.inherit.plist; do
  if command -v plutil >/dev/null 2>&1; then
    plutil -lint "$plist" >/dev/null || fail "plutil -lint $plist"
  fi
  python3 - "$plist" <<'PY'
import plistlib, sys
with open(sys.argv[1], "rb") as f:
    data = plistlib.load(f)
assert data.get("com.apple.security.cs.allow-jit") is True, data
assert data.get("com.apple.security.cs.allow-unsigned-executable-memory") is True, data
assert data.get("com.apple.security.cs.disable-library-validation") is True, data
PY
done
ok "macOS entitlements plist syntax and Hardened Runtime keys"

# 6. ci/secrets.sh fails clearly when secrets are missing and never echoes values.
out="$(env -i PATH="$PATH" HOME="$HOME" bash ci/secrets.sh 2>&1 || true)"
case "$out" in
  *"CSC_LINK"*"CSC_KEY_PASSWORD"*) ;;
  *) fail "ci/secrets.sh did not name both signing secrets: $out" ;;
esac
out_not="$(env -i PATH="$PATH" HOME="$HOME" CSC_LINK=x CSC_KEY_PASSWORD=supersecret-val bash ci/secrets.sh notarize 2>&1 || true)"
case "$out_not" in
  *"APPLE_API_KEY"*"APPLE_API_KEY_ID"*"APPLE_API_ISSUER"*) ;;
  *) fail "ci/secrets.sh notarize did not name all 3 notarization secrets: $out_not" ;;
esac
case "$out_not" in
  *"supersecret-val"*) fail "ci/secrets.sh echoed a secret value" ;;
esac
env -i PATH="$PATH" HOME="$HOME" CSC_LINK=a CSC_KEY_PASSWORD=b APPLE_API_KEY=c APPLE_API_KEY_ID=d APPLE_API_ISSUER=e bash ci/secrets.sh notarize >/dev/null
ok "ci/secrets.sh missing-secret checks and zero secret leakage"

# 7. ci/notarize-key.sh handles raw PEM and base64 inputs, rejects invalid input, and cleans up.
fake_pem="$(printf -- '-----BEGIN PRIVATE KEY-----\nMIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgfakekeydata\n-----END PRIVATE KEY-----')"
fake_b64="$(printf '%s' "$fake_pem" | base64 | tr -d '\r\n')"

RUNNER_TEMP="$tmp" GITHUB_RUN_ID="selfraw" GITHUB_RUN_ATTEMPT="1" GITHUB_JOB="job" \
  APPLE_API_KEY="$fake_pem" bash ci/notarize-key.sh >/dev/null
key_raw="$tmp/electron-notarize-selfraw-1-job.p8"
[ -f "$key_raw" ] || fail "ci/notarize-key.sh did not write raw PEM file"
grep -q '^-----BEGIN PRIVATE KEY-----$' "$key_raw" || fail "raw PEM header missing"
RUNNER_TEMP="$tmp" GITHUB_RUN_ID="selfraw" GITHUB_RUN_ATTEMPT="1" GITHUB_JOB="job" bash ci/clean.sh after
[ ! -e "$key_raw" ] || fail "ci/clean.sh after did not remove temporary .p8 file"

RUNNER_TEMP="$tmp" GITHUB_RUN_ID="selfb64" GITHUB_RUN_ATTEMPT="1" GITHUB_JOB="job" \
  APPLE_API_KEY="$fake_b64" bash ci/notarize-key.sh >/dev/null
key_b64="$tmp/electron-notarize-selfb64-1-job.p8"
[ -f "$key_b64" ] || fail "ci/notarize-key.sh did not write decoded base64 PEM file"
grep -q '^-----END PRIVATE KEY-----$' "$key_b64" || fail "decoded PEM footer missing"
RUNNER_TEMP="$tmp" GITHUB_RUN_ID="selfb64" GITHUB_RUN_ATTEMPT="1" GITHUB_JOB="job" bash ci/clean.sh after
[ ! -e "$key_b64" ] || fail "ci/clean.sh after did not remove base64 temp .p8 file"

if RUNNER_TEMP="$tmp" GITHUB_RUN_ID="selfbad" APPLE_API_KEY="not-a-key" bash ci/notarize-key.sh >/dev/null 2>&1; then
  fail "ci/notarize-key.sh accepted invalid key text"
fi
ok "ci/notarize-key.sh raw/base64 decoding, validation, and cleanup"

# 8. Mocked ci/build-signed.sh sign-only mode clears APPLE_API_* env vars and stages outputs.
mock_repo="$tmp/sign-repo"
mkdir -p "$mock_repo/node_modules/.bin" "$mock_repo/mock-bin" "$mock_repo/ci-out"
cp package.json "$mock_repo/package.json"
cat > "$mock_repo/node_modules/.bin/electron-builder" <<'MOCK'
#!/bin/bash
set -euo pipefail
if [ -n "${APPLE_API_KEY:-}" ] || [ -n "${APPLE_API_KEY_ID:-}" ] || [ -n "${APPLE_API_ISSUER:-}" ]; then
  echo "APPLE_API_* should be unset in sign-only mode" >&2
  exit 1
fi
mkdir -p "dist/mac-arm64/Electron Mac Starter.app/Contents/MacOS" "dist/mac/Electron Mac Starter.app/Contents/MacOS"
for f in dist/electron-mac-starter-0.1.0-arm64.dmg dist/electron-mac-starter-0.1.0-arm64.zip \
         dist/electron-mac-starter-0.1.0-x64.dmg dist/electron-mac-starter-0.1.0-x64.zip; do
  echo "signed" > "$f"
done
MOCK
cat > "$mock_repo/mock-bin/codesign" <<'MOCK'
#!/bin/bash
exit 0
MOCK
chmod +x "$mock_repo/node_modules/.bin/electron-builder" "$mock_repo/mock-bin/codesign"
PATH="$mock_repo/mock-bin:$PATH" CI_REPO_ROOT="$mock_repo" CI_OUT_DIR="$mock_repo/ci-out" \
  CSC_LINK="ZmFrZQ==" CSC_KEY_PASSWORD="pw" \
  APPLE_API_KEY="raw-key" APPLE_API_KEY_ID="ABC" APPLE_API_ISSUER="DEF" \
  bash ci/build-signed.sh sign >/dev/null
[ -s "$mock_repo/ci-out/arm64/electron-mac-starter-0.1.0-arm64.dmg" ] || fail "mocked sign-only arm64 dmg missing"
[ -s "$mock_repo/ci-out/x64/electron-mac-starter-0.1.0-x64.zip" ] || fail "mocked sign-only x64 zip missing"
ok "ci/build-signed.sh sign-only mode unsets APPLE_API_* and stages outputs"

# 9. Mocked ci/smoke-test.sh: verifies default launch, --disable-gpu fallback, and PNG header check.
mock_app="$tmp/dist/mac-arm64/Electron Mac Starter.app"
mkdir -p "$mock_app/Contents/MacOS"
cat > "$mock_app/Contents/MacOS/Electron Mac Starter" <<'MOCK'
#!/bin/bash
set -euo pipefail
if [ "${MOCK_REQUIRE_DISABLE_GPU:-0}" = "1" ] && [ "${1:-}" != "--disable-gpu" ]; then
  echo "Simulated GPU init failure" >&2
  exit 1
fi
node - "$ELECTRON_SMOKE_OUT" <<'NODE'
const fs = require('node:fs');
const path = require('node:path');
const out = process.argv[2];
fs.mkdirSync(path.dirname(out), { recursive: true });
const png = Buffer.from(
  '89504e470d0a1a0a0000000d4948445200000001000000010802000000907753de0000000c49444154789c63f8cfc000000301010018dd8d' +
  'b00000000049454e44ae426082',
  'hex'
);
fs.writeFileSync(out, png);
NODE
MOCK
chmod +x "$mock_app/Contents/MacOS/Electron Mac Starter"

CI_APP_PATH="$mock_app" CI_SMOKE_PNG="$tmp/smoke1.png" bash ci/smoke-test.sh >/dev/null
[ -s "$tmp/smoke1.png" ] || fail "mocked ci/smoke-test.sh did not create PNG"

MOCK_REQUIRE_DISABLE_GPU=1 CI_APP_PATH="$mock_app" CI_SMOKE_PNG="$tmp/smoke2.png" bash ci/smoke-test.sh >/dev/null 2>&1
[ -s "$tmp/smoke2.png" ] || fail "mocked ci/smoke-test.sh --disable-gpu fallback failed"
ok "ci/smoke-test.sh launch, PNG verification, and --disable-gpu fallback"

# 10. OpenSSL CSR + PKCS#12 round-trip matching README instructions.
if command -v openssl >/dev/null 2>&1; then
  MSYS_NO_PATHCONV=1 openssl req -new -newkey rsa:2048 -nodes \
    -keyout "$tmp/dev.key" -out "$tmp/dev.csr" \
    -subj "/emailAddress=test@example.com/CN=Test Developer/C=US" >/dev/null 2>&1
  openssl x509 -req -in "$tmp/dev.csr" -signkey "$tmp/dev.key" -out "$tmp/dev.pem" -days 1 >/dev/null 2>&1
  if openssl pkcs12 -help 2>&1 | grep -q -- '-legacy'; then
    openssl pkcs12 -export -legacy -inkey "$tmp/dev.key" -in "$tmp/dev.pem" -out "$tmp/dev.p12" -passout pass:testpass >/dev/null 2>&1
  else
    openssl pkcs12 -export -inkey "$tmp/dev.key" -in "$tmp/dev.pem" -out "$tmp/dev.p12" -passout pass:testpass >/dev/null 2>&1
  fi
  b64_p12="$(base64 < "$tmp/dev.p12" | tr -d '\r\n')"
  [ -n "$b64_p12" ] || fail "empty base64 .p12"
  ok "OpenSSL CSR and PKCS#12 export round-trip"
fi

# 11. Workflows pin action versions, enforce minimal permissions, and reference existing scripts.
python3 - <<'PY'
import os, re
for wf in (".github/workflows/mac.yml", ".github/workflows/scripts.yml"):
    with open(wf, encoding="utf-8") as f:
        text = f.read()
    assert "permissions:\n  contents: read" in text, f"{wf} missing minimal contents: read permission"
    for match in re.findall(r"\bci/[a-z0-9_-]+\.sh\b", text):
        assert os.path.isfile(match), f"Workflow {wf} references missing script {match}"
        assert os.access(match, os.X_OK), f"Workflow script {match} is not executable"
PY
ok "workflow permissions and executable script references"

echo "All $passed offline checks passed."
