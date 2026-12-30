# shellcheck shell=bash disable=SC2034
# Shared helpers for the Electron macOS CI scripts. Works with macOS bash 3.2 and Linux bash.

REPO_ROOT="${CI_REPO_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
APP_DIR="${APP_DIR:-.}"
case "$APP_DIR" in
  /*) APP_PATH="$APP_DIR" ;;
  .) APP_PATH="$REPO_ROOT" ;;
  *) APP_PATH="$REPO_ROOT/${APP_DIR#./}" ;;
esac

CI_OUT_DIR="${CI_OUT_DIR:-$REPO_ROOT/ci-out}"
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

# Reads metadata from package.json, falling back to electron-builder.json or electron-builder.yml/.yaml.
# Field: name | version | productName | appId | outputDir
pkg_meta() {
  local field="$1"
  local pkg_file="${CI_PACKAGE_JSON:-$APP_PATH/package.json}"
  if [ ! -f "$pkg_file" ]; then
    return 1
  fi
  node - "$pkg_file" "$field" <<'NODE'
const fs = require('node:fs');
const path = require('node:path');

const [pkgPath, field] = process.argv.slice(2);
const pkgDir = path.dirname(pkgPath);
const pkg = JSON.parse(fs.readFileSync(pkgPath, 'utf8'));

function readSimpleYaml(filePath) {
  const out = {};
  const lines = fs.readFileSync(filePath, 'utf8').split(/\r?\n/);
  let section = '';
  for (const raw of lines) {
    const line = raw.replace(/\s+#.*$/, '');
    if (!line.trim() || /^\s*#/.test(line)) continue;
    const topMatch = /^([A-Za-z0-9_-]+):\s*(.*)$/.exec(line);
    if (topMatch) {
      const key = topMatch[1];
      const val = topMatch[2].trim().replace(/^['"]|['"]$/g, '');
      if (val) {
        out[key] = val;
        section = '';
      } else {
        section = key;
        if (!out[section]) out[section] = {};
      }
      continue;
    }
    const nestedMatch = /^\s+([A-Za-z0-9_-]+):\s*(.+)$/.exec(line);
    if (section && nestedMatch && typeof out[section] === 'object') {
      out[section][nestedMatch[1]] = nestedMatch[2].trim().replace(/^['"]|['"]$/g, '');
    }
  }
  return out;
}

let build = pkg.build && typeof pkg.build === 'object' ? pkg.build : null;
if (!build) {
  const jsonCfg = path.join(pkgDir, 'electron-builder.json');
  const ymlCfg = path.join(pkgDir, 'electron-builder.yml');
  const yamlCfg = path.join(pkgDir, 'electron-builder.yaml');
  if (fs.existsSync(jsonCfg)) {
    build = JSON.parse(fs.readFileSync(jsonCfg, 'utf8'));
  } else if (fs.existsSync(ymlCfg)) {
    build = readSimpleYaml(ymlCfg);
  } else if (fs.existsSync(yamlCfg)) {
    build = readSimpleYaml(yamlCfg);
  } else {
    build = {};
  }
}

const dirs = build.directories && typeof build.directories === 'object' ? build.directories : {};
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

# Resolves the electron-builder output directory relative to APP_PATH.
resolved_output_dir() {
  local out_dir
  out_dir="$(pkg_meta outputDir)"
  case "$out_dir" in
    /*) printf '%s' "$out_dir" ;;
    *) printf '%s' "$APP_PATH/${out_dir#./}" ;;
  esac
}

# Detects the package manager from lockfiles or package.json packageManager.
# Prints: pnpm | yarn | bun | npm
detect_pkg_manager() {
  local dir=''
  for dir in "$APP_PATH" "$REPO_ROOT"; do
    if [ -f "$dir/pnpm-lock.yaml" ]; then
      printf 'pnpm'
      return 0
    fi
    if [ -f "$dir/yarn.lock" ]; then
      printf 'yarn'
      return 0
    fi
    if [ -f "$dir/bun.lock" ] || [ -f "$dir/bun.lockb" ]; then
      printf 'bun'
      return 0
    fi
    if [ -f "$dir/package-lock.json" ]; then
      printf 'npm'
      return 0
    fi
  done

  for dir in "$APP_PATH" "$REPO_ROOT"; do
    if [ -f "$dir/package.json" ]; then
      local pm
      pm="$(node - "$dir/package.json" <<'NODE'
const fs = require('node:fs');
const pkg = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const pm = typeof pkg.packageManager === 'string' ? pkg.packageManager.split('@')[0].trim() : '';
if (['pnpm', 'yarn', 'bun', 'npm'].includes(pm)) process.stdout.write(pm);
NODE
)"
      if [ -n "$pm" ]; then
        printf '%s' "$pm"
        return 0
      fi
    fi
  done

  printf 'npm'
}

# Finds the directory where dependencies should be installed (lockfile root for monorepos, else APP_PATH).
install_root_dir() {
  if [ "$APP_PATH" != "$REPO_ROOT" ]; then
    if [ -f "$REPO_ROOT/pnpm-lock.yaml" ] || [ -f "$REPO_ROOT/yarn.lock" ] || \
       [ -f "$REPO_ROOT/bun.lock" ] || [ -f "$REPO_ROOT/bun.lockb" ] || \
       [ -f "$REPO_ROOT/package-lock.json" ] || [ -f "$REPO_ROOT/pnpm-workspace.yaml" ]; then
      printf '%s' "$REPO_ROOT"
      return 0
    fi
  fi
  printf '%s' "$APP_PATH"
}

# Runs electron-builder inside APP_PATH, supporting hoisted monorepo node_modules and any package manager.
run_electron_builder() {
  local pm
  pm="$(detect_pkg_manager)"
  (
    cd "$APP_PATH"
    if [ -x "$APP_PATH/node_modules/.bin/electron-builder" ]; then
      "$APP_PATH/node_modules/.bin/electron-builder" "$@"
    elif [ -x "$REPO_ROOT/node_modules/.bin/electron-builder" ]; then
      "$REPO_ROOT/node_modules/.bin/electron-builder" "$@"
    else
      case "$pm" in
        pnpm) pnpm exec electron-builder "$@" ;;
        yarn) yarn electron-builder "$@" ;;
        bun) bunx electron-builder "$@" ;;
        *) npx --no-install electron-builder "$@" ;;
      esac
    fi
  )
}

# Runs the app's test script when defined (skips cleanly if an existing app has no test script).
run_tests() {
  local has_test pm
  has_test="$(node - "$APP_PATH/package.json" <<'NODE'
const fs = require('node:fs');
const pkg = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const script = pkg.scripts && typeof pkg.scripts.test === 'string' ? pkg.scripts.test.trim() : '';
if (script && !script.includes('no test specified')) process.stdout.write('yes');
NODE
)"
  if [ "$has_test" != "yes" ]; then
    echo "No test script in $APP_PATH/package.json; skipping unit tests."
    return 0
  fi
  pm="$(detect_pkg_manager)"
  (
    cd "$APP_PATH"
    case "$pm" in
      pnpm) pnpm test ;;
      yarn) yarn test ;;
      bun) bun run test ;;
      *) npm test ;;
    esac
  )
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

# Resolves the main Mach-O executable inside a macOS .app bundle via Info.plist CFBundleExecutable.
app_executable() {
  local app_bundle="$1" fallback="${2:-}" exec_name=''
  if [ -f "$app_bundle/Contents/Info.plist" ] && command -v plutil >/dev/null 2>&1; then
    exec_name="$(plutil -extract CFBundleExecutable raw "$app_bundle/Contents/Info.plist" 2>/dev/null || true)"
  fi
  if [ -z "$exec_name" ]; then
    if [ -n "$fallback" ]; then
      exec_name="$fallback"
    else
      exec_name="$(basename "$app_bundle" .app)"
    fi
  fi
  printf '%s/Contents/MacOS/%s' "$app_bundle" "$exec_name"
}

# Verifies and stages arm64 and x64 .dmg and .zip artifacts into ci-out/arm64 and ci-out/x64.
# Supports both explicit *-arm64/-x64 names and electron-builder's default macOS naming
# (where x64 omits the arch suffix and zip uses *-mac.zip / *-arm64-mac.zip).
stage_mac_artifacts() {
  local out_dir="$1" stage_root="$2"
  rm -rf "$stage_root/arm64" "$stage_root/x64"
  mkdir -p "$stage_root/arm64" "$stage_root/x64"

  local ext='' f='' base='' arm_file='' x64_file=''
  for ext in dmg zip; do
    arm_file=''
    x64_file=''
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      base="$(basename "$f")"
      case "$base" in
        *-arm64."$ext"|*-arm64-*."$ext")
          [ -n "$arm_file" ] || arm_file="$f"
          ;;
        *-x64."$ext"|*-x64-*."$ext")
          x64_file="$f"
          ;;
        *-universal."$ext"|*-universal-*."$ext")
          ;;
        *."$ext")
          # electron-builder omits -x64 by default on macOS x64 (.dmg and -mac.zip)
          [ -n "$x64_file" ] || x64_file="$f"
          ;;
      esac
    done < <(find "$out_dir" -maxdepth 1 -type f -name "*.$ext" | sort)

    if [ -z "$arm_file" ] || [ ! -s "$arm_file" ]; then
      stop "Missing arm64 .$ext artifact" "Expected a non-empty arm64 .$ext file in $out_dir after electron-builder finished."
    fi
    if [ -z "$x64_file" ] || [ ! -s "$x64_file" ]; then
      stop "Missing x64 .$ext artifact" "Expected a non-empty x64 .$ext file in $out_dir after electron-builder finished."
    fi

    cp "$arm_file" "$stage_root/arm64/"
    cp "$x64_file" "$stage_root/x64/"
    echo "Built arm64 .$ext: $arm_file ($(wc -c < "$arm_file" | tr -d ' ') bytes)"
    echo "Built x64 .$ext: $x64_file ($(wc -c < "$x64_file" | tr -d ' ') bytes)"
  done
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
