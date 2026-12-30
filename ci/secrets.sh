#!/bin/bash
# Checks that signing (and optionally notarization) secrets exist before booking a Mac.
#   ci/secrets.sh             checks code-signing secrets (CSC_LINK, CSC_KEY_PASSWORD)
#   ci/secrets.sh notarize    also checks App Store Connect API secrets for notarytool
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"

missing='' how=''
need() {
  if [ -n "${!1:-}" ]; then return; fi
  missing="$missing${missing:+, }$1"
  how="$how
- **$1**: $2"
}

need CSC_LINK "Your Developer ID Application certificate and private key as a single-line base64 .p12 file (\`base64 < developer-id.p12 | tr -d '\\r\\n' | gh secret set CSC_LINK\`)."
need CSC_KEY_PASSWORD "The password you set when exporting developer-id.p12 (\`gh secret set CSC_KEY_PASSWORD\`)."

if [ "${1:-}" = "notarize" ]; then
  need APPLE_API_KEY "The raw text (or single-line base64) of your App Store Connect API private key .p8 file (\`gh secret set APPLE_API_KEY < AuthKey_XXXXXXXXXX.p8\`)."
  need APPLE_API_KEY_ID "The 10-character key ID from the AuthKey_XXXXXXXXXX.p8 filename (\`gh secret set APPLE_API_KEY_ID\`)."
  need APPLE_API_ISSUER "The Issuer ID shown above the list of API keys in App Store Connect (\`gh secret set APPLE_API_ISSUER\`)."
fi

if [ -n "$missing" ]; then
  stop "Missing signing secrets: $missing" "Your Electron code is not the problem. Add these secrets in Settings, Secrets and variables, Actions (fork pull requests never receive secrets):
$how

See README.md for how to create the Developer ID .p12 and API key on Windows or Linux without a Mac."
fi

echo "All required secrets are present."
