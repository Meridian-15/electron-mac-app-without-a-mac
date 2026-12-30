#!/bin/bash
# Installs Node.js dependencies using the repository's detected package manager (npm, pnpm, yarn, or bun).
# Supports single-package repos and monorepos via APP_DIR.
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"

pm="$(detect_pkg_manager)"
root="$(install_root_dir)"
echo "Installing dependencies with $pm in $root"

cd "$root"
case "$pm" in
  pnpm)
    if ! command -v pnpm >/dev/null 2>&1; then
      if command -v corepack >/dev/null 2>&1; then
        corepack enable pnpm || npm install -g pnpm
      else
        npm install -g pnpm
      fi
    fi
    if [ -f pnpm-lock.yaml ]; then
      pnpm install --frozen-lockfile
    else
      pnpm install
    fi
    ;;
  yarn)
    if [ -f .yarnrc.yml ] && command -v corepack >/dev/null 2>&1; then
      corepack enable yarn || true
    fi
    if yarn --version 2>/dev/null | grep -q '^1\.'; then
      if [ -f yarn.lock ]; then
        yarn install --frozen-lockfile
      else
        yarn install
      fi
    else
      if [ -f yarn.lock ]; then
        yarn install --immutable
      else
        yarn install
      fi
    fi
    ;;
  bun)
    if ! command -v bun >/dev/null 2>&1; then
      npm install -g bun
    fi
    if [ -f bun.lock ] || [ -f bun.lockb ]; then
      bun install --frozen-lockfile
    else
      bun install
    fi
    ;;
  *)
    if [ -f package-lock.json ]; then
      npm ci --no-audit --no-fund
    else
      npm install --no-audit --no-fund
    fi
    ;;
esac
