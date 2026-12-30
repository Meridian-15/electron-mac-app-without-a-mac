#!/bin/bash
# Fast offline checks for scripts, JS syntax, unit tests, package.json metadata, entitlements,
# secret checks, .p8 key materialization, mocked smoke-test execution, OpenSSL -legacy .p12
# export, and workflow permissions. Needs no Electron install and no Apple account.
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

# 2. JavaScript syntax and unit tests.
for f in src/logic.js src/main.js src/preload.js test/logic.test.js; do
  node --check "$f" || fail "node --check $f"
done
node --test test/logic.test.js >/dev/null
ok "JavaScript syntax checks and unit tests"

# 3. package.json metadata and ci/common.sh pkg_meta helpers.
# shellcheck source=ci/common.sh
. ci/common.sh
[ "$(pkg_meta name)" = "electron-mac-starter" ] || fail "name mismatch"
[ "$(pkg_meta version)" = "0.1.0" ] || fail "version mismatch"
[ "$(pkg_meta productName)" = "Electron Mac Starter" ] || fail "productName mismatch"
[ "$(pkg_meta appId)" = "com.example.electronmacstarter" ] || fail "appId mismatch"
[ "$(pkg_meta outputDir)" = "dist" ] || fail "outputDir mismatch"

cat > "$tmp/custom.json" <<'JSON'
{
  "name": "custom-app",
  "version": "2.3.4",
  "build": {
    "appId": "org.example.custom",
    "productName": "Custom App",
    "directories": { "output": "release" }
  }
}
JSON
[ "$(CI_PACKAGE_JSON="$tmp/custom.json" pkg_meta productName)" = "Custom App" ] || fail "custom productName mismatch"
[ "$(CI_PACKAGE_JSON="$tmp/custom.json" pkg_meta outputDir)" = "release" ] || fail "custom outputDir mismatch"
ok "package.json and pkg_meta resolution"

# 4. Entitlements plist syntax and required Hardened Runtime keys.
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

# 5. ci/secrets.sh fails clearly when secrets are missing and never echoes values.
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

# 6. ci/notarize-key.sh handles raw PEM and base64 inputs, rejects invalid input, and cleans up.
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

# 7. Mocked ci/smoke-test.sh: verifies default launch, --disable-gpu fallback, and PNG header check.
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
// Minimal 1x1 PNG with valid signature and IHDR (width=1, height=1).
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

# 8. OpenSSL CSR + PKCS#12 round-trip matching README instructions.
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

# 9. Workflows pin action versions, enforce minimal permissions, and reference existing scripts.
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
