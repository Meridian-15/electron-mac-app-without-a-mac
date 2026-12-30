#!/bin/bash
# Installs Node.js dependencies using npm ci when package-lock.json is committed,
# or npm install when running directly from the lockfile-free starter template.
set -euo pipefail

if [ -f package-lock.json ]; then
  npm ci --no-audit --no-fund
else
  npm install --no-audit --no-fund
fi
