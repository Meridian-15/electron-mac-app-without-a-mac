# shellcheck shell=bash disable=SC2034
# Shared helpers for the Electron macOS CI scripts. Works with macOS bash 3.2 and Linux bash.

TEMP="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
TEMP="${TEMP%/}"
RUN="${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-1}-${GITHUB_JOB:-job}"
NOTARIZE_KEY_FILE="$TEMP/electron-notarize-$RUN.p8"

stop() {
  local title="$1" text="$2"
  echo "::error title=$title::${text%%$'\n'*}"
  printf '\n%s\n\n%s\n' "$title" "$text" >&2
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    printf '### %s\n\n%s\n' "$title" "$text" >> "$GITHUB_STEP_SUMMARY"
  fi
  exit 1
}

tell() {
  if [ -n "${GITHUB_ENV:-}" ]; then
    echo "$1=$2" >> "$GITHUB_ENV"
  else
    echo "$1=$2"
  fi
}

# Reads metadata from package.json using Node.js.
# Field: name | version | productName | appId | outputDir
pkg_meta() {
  local field="$1"
  local pkg_file="${CI_PACKAGE_JSON:-package.json}"
  if [ ! -f "$pkg_file" ]; then
    return 1
  fi
  node - "$pkg_file" "$field" <<'NODE'
const fs = require('node:fs');
const [pkgPath, field] = process.argv.slice(2);
const pkg = JSON.parse(fs.readFileSync(pkgPath, 'utf8'));
const build = pkg.build || {};
const dirs = build.directories || {};
const values = {
  name: pkg.name || '',
  version: pkg.version || '',
  productName: build.productName || pkg.name || '',
  appId: build.appId || '',
  outputDir: dirs.output || 'dist',
};
const val = values[field];
if (!val) process.exit(1);
process.stdout.write(String(val));
NODE
}

# Finds a single .app bundle inside a directory (handles spaces in productName).
find_app_bundle() {
  local dir="$1" preferred="${2:-}" found='' count=0 candidate=''
  if [ -n "$preferred" ] && [ -d "$dir/$preferred.app" ]; then
    printf '%s' "$dir/$preferred.app"
    return 0
  fi
  if [ ! -d "$dir" ]; then
    return 1
  fi
  while IFS= read -r candidate; do
    [ -n "$candidate" ] || continue
    found="$candidate"
    count=$((count + 1))
  done < <(find "$dir" -maxdepth 1 -mindepth 1 -type d -name '*.app' | sort)
  if [ "$count" -eq 1 ]; then
    printf '%s' "$found"
    return 0
  fi
  return 1
}

# Runs a command with a wall-clock timeout using Node.js (macOS has no GNU timeout by default).
run_with_timeout() {
  local seconds="$1"
  shift
  node - "$seconds" "$@" <<'NODE'
const { spawn } = require('node:child_process');
const seconds = Number(process.argv[2]);
const cmd = process.argv[3];
const args = process.argv.slice(4);
const child = spawn(cmd, args, { stdio: 'inherit' });
let timedOut = false;
const timer = setTimeout(() => {
  timedOut = true;
  child.kill('SIGTERM');
  setTimeout(() => {
    try { child.kill('SIGKILL'); } catch (_) {}
  }, 3000).unref();
}, Math.max(1, seconds) * 1000);
timer.unref();
child.on('error', (err) => {
  clearTimeout(timer);
  console.error(err.message);
  process.exit(127);
});
child.on('exit', (code, signal) => {
  clearTimeout(timer);
  if (timedOut) {
    console.error(`Command timed out after ${seconds}s: ${cmd}`);
    process.exit(124);
  }
  if (signal) {
    console.error(`Command terminated by signal ${signal}: ${cmd}`);
    process.exit(128);
  }
  process.exit(code == null ? 1 : code);
});
NODE
}

# Verifies that a file exists, has PNG magic bytes, and reports non-zero IHDR width and height.
verify_png() {
  local png_path="$1"
  node - "$png_path" <<'NODE'
const fs = require('node:fs');
const pngPath = process.argv[2];
if (!fs.existsSync(pngPath)) {
  console.error(`Missing PNG: ${pngPath}`);
  process.exit(1);
}
const buf = fs.readFileSync(pngPath);
const sig = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
if (buf.length < 24 || !buf.subarray(0, 8).equals(sig)) {
  console.error(`Invalid PNG header: ${pngPath} (${buf.length} bytes)`);
  process.exit(1);
}
const width = buf.readUInt32BE(16);
const height = buf.readUInt32BE(20);
if (width <= 0 || height <= 0) {
  console.error(`Invalid PNG dimensions: ${width}x${height}`);
  process.exit(1);
}
console.log(`PNG verified: ${pngPath} (${width}x${height}, ${buf.length} bytes)`);
NODE
}
