#!/bin/bash
# Materializes APPLE_API_KEY into a chmod-600 temp .p8 file for electron-builder 26.x / @electron/notarize 2.5.0.
# Accepts either raw .p8 PEM text or single-line base64-encoded .p8 content.
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"

if [ -z "${APPLE_API_KEY:-}" ]; then
  stop "Missing APPLE_API_KEY" "Set APPLE_API_KEY to your App Store Connect .p8 private key text (or single-line base64) before running ci/notarize-key.sh."
fi

umask 077
mkdir -p "$(dirname "$NOTARIZE_KEY_FILE")"

node - "$NOTARIZE_KEY_FILE" <<'NODE'
const fs = require('node:fs');
const outPath = process.argv[2];
const raw = (process.env.APPLE_API_KEY || '').trim();
let text = raw;
if (!text.includes('BEGIN PRIVATE KEY')) {
  const compact = text.replace(/\s+/g, '');
  text = Buffer.from(compact, 'base64').toString('utf8').trim();
}
if (!text.includes('-----BEGIN PRIVATE KEY-----') || !text.includes('-----END PRIVATE KEY-----')) {
  console.error('APPLE_API_KEY does not look like a PEM .p8 private key (raw or base64).');
  process.exit(1);
}
fs.writeFileSync(outPath, `${text}\n`, { mode: 0o600 });
fs.chmodSync(outPath, 0o600);
NODE

tell APPLE_API_KEY_FILE "$NOTARIZE_KEY_FILE"
echo "Prepared temporary App Store Connect API key file."
