# How do I build, sign and notarize my Electron app for macOS from Windows or Linux?

Write your Electron app on Windows or Linux and let GitHub Actions' macOS runner package it with `electron-builder` for both Apple silicon (`arm64`) and Intel (`x64`), start the packed app to prove its window opens with `webContents.capturePage()`, and save unsigned `.dmg` and `.zip` files for free in a public repository with no Apple account. Add your Developer ID certificate and App Store Connect API secrets when you are ready to sign and notarize for Mac users outside the App Store.

<!-- Pending the first green GitHub Actions run on macos-26. After the first green run, save window.png from the macos-window-screenshot artifact to docs/window.png, update the run link, and uncomment:
<img src="docs/window.png" width="540" alt="This template's packed Electron app window on macOS, captured by webContents.capturePage() on GitHub Actions">

Captured from the packed arm64 app on GitHub Actions' `macos-26` runner in [its first green run](https://github.com/Meridian-15/electron-mac-app-without-a-mac/actions).
-->

## The free way (three steps from Windows or Linux)

1. **Create your repository from this template.** Click **Use this template** on GitHub, pick **Public** so GitHub's standard macOS runners are free, and clone it on Windows or Linux.
2. **Edit and test locally on Windows or Linux.** Change `src/index.html`, `src/main.js`, or `src/logic.js`, run the unit tests, and preview the desktop window locally (requires Node.js 22.12 or newer for Electron 45.8.3):

```sh
npm install
npm test
npm start
```

3. **Push to `main` and download the macOS artifacts.** Commit your changes and push. Open the **Actions** tab on GitHub and download `macos-window-screenshot` (`window.png`), `macos-unsigned-arm64` (`.dmg` and `.zip`), and `macos-unsigned-x64` (`.dmg` and `.zip`). No Apple account is required for any of those three artifacts.

### Adding this workflow to an existing Electron project

Copy `.github/workflows/mac.yml`, `build/entitlements.mac.plist`, `build/entitlements.mac.inherit.plist`, and `ci/` into your repository root. Confirm `package.json` includes `electron-builder` and a `build.mac` block with `hardenedRuntime: true` and your entitlements paths. On Windows, mark the shell scripts executable before committing:

```sh
git add --chmod=+x ci/*.sh
```

The scripts read `name`, `version`, `build.productName`, and `build.directories.output` directly from `package.json`. If you keep `src/main.js`'s `ELECTRON_SMOKE_OUT` hook in your own app, `ci/smoke-test.sh` will launch your packed `.app` and save a screenshot on every push.

## What comes out

Every push to `main` and every pull request runs `build` on GitHub's `macos-26` Apple silicon runner with no Apple account. Manual runs with **Sign** or **Notarize** checked and `v*` tags also run `secrets` and `ship`. Live macOS build, launch, and screenshot results are **pending the first green run** on GitHub Actions.

| Job | Runner | Needs Apple account? | Artifact | What it proves |
| --- | --- | --- | --- | --- |
| `build` | `macos-26` | No | `macos-window-screenshot` (`window.png`) | Pending the first green run: packed `arm64` `.app` launches cleanly (exit code 0) and renders a non-blank window via Electron's own `webContents.capturePage()`. |
| `build` | `macos-26` | No | `macos-unsigned-arm64` (`*-arm64.dmg`, `*-arm64.zip`) | Pending the first green run: `electron-builder` packaged an `arm64` binary (`lipo -archs` verified) into `.dmg` and `.zip`. |
| `build` | `macos-26` | No | `macos-unsigned-x64` (`*-x64.dmg`, `*-x64.zip`) | Pending the first green run: `electron-builder` packaged an Intel `x86_64` binary (`lipo -archs` verified) into `.dmg` and `.zip`. |
| `secrets` | `ubuntu-slim` | Checks secrets first | None | Fails in seconds with the exact missing secret names before booking a macOS runner. |
| `ship` | `macos-26` | Yes (US$99/year) | `macos-signed-arm64`, `macos-signed-x64` | Developer ID signed and `notarytool` notarized `.dmg` and `.zip` for both architectures, verified with `codesign`, `stapler validate`, and `spctl`. |

**How Tauri differs in one line:** Tauri uses macOS's built-in WebKit instead of bundling Chromium, builds with its own `tauri-apps/tauri-action` workflow (including `arm64` cross-builds on `macos-26-intel` via `rustup target add aarch64-apple-darwin`), and reads `APPLE_CERTIFICATE`, `APPLE_SIGNING_IDENTITY`, and `APPLE_API_KEY_PATH` rather than `CSC_LINK` and `APPLE_API_KEY` ([Tauri macOS signing](https://v2.tauri.app/distribute/sign/macos/)).

## Signing and notarizing from Windows or Linux (no Mac required)

Unsigned macOS builds work for CI verification, but macOS Gatekeeper blocks downloaded unsigned apps with `"is damaged and can't be opened"` because modifying `Info.plist` without re-signing breaks the bundle seal.

- **For free, for testers:** Run `codesign --force --deep --sign - "Electron Mac Starter.app"` on a Mac (or sign and notarize directly from Windows or Linux with the open-source [rcodesign](https://gregoryszorc.com/docs/apple-codesign/stable/) tool). Ad-hoc signed apps still require testers to allow them once in **System Settings, Privacy & Security**.
- **For everyone:** Join the [Apple Developer Program](https://developer.apple.com/programs/) (US$99 a year), change `build.appId` in `package.json` to a reverse-domain ID you own, and create the five secrets below from Windows or Linux.

Run the OpenSSL commands in Git Bash (included with [Git for Windows](https://gitforwindows.org/)) or WSL on Windows, or in your shell on Linux. The `gh secret set` commands use the [GitHub CLI](https://cli.github.com/); otherwise paste each value under **Settings, Secrets and variables, Actions**.

### 1. Developer ID Application certificate (`CSC_LINK`, `CSC_KEY_PASSWORD`)

Create a 2048-bit RSA private key and Certificate Signing Request (`MSYS_NO_PATHCONV=1` stops Git Bash on Windows from rewriting `-subj`):

```sh
MSYS_NO_PATHCONV=1 openssl req -new -newkey rsa:2048 -nodes \
  -keyout developer-id.key -out developer-id.csr \
  -subj "/emailAddress=you@example.com/CN=Your Name/C=US"
```

Upload `developer-id.csr` at [Apple Certificates](https://developer.apple.com/account/resources/certificates/add), choose **Developer ID Application** (only the Account Holder role can create this type; do not pick Apple Distribution, which is for the Mac App Store), and download `developerID_application.cer`.

Convert the `.cer` file to PEM and export a `.p12`:

```sh
openssl x509 -inform der -in developerID_application.cer -out developer-id.pem
openssl pkcs12 -export -legacy -inkey developer-id.key -in developer-id.pem -out developer-id.p12
```

Keep `-legacy` on OpenSSL 3 so macOS `security import` can open the `.p12` (omit `-legacy` on OpenSSL 1.1). Keep `developer-id.key` out of git; Apple never stores a copy.

Encode `developer-id.p12` to single-line base64 and save both secrets. In Git Bash or Linux:

```sh
base64 < developer-id.p12 | tr -d '\r\n' | gh secret set CSC_LINK
gh secret set CSC_KEY_PASSWORD
```

Or in Windows PowerShell:

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("developer-id.p12")) | gh secret set CSC_LINK
gh secret set CSC_KEY_PASSWORD
```

### 2. App Store Connect API key for notarization (`APPLE_API_KEY`, `APPLE_API_KEY_ID`, `APPLE_API_ISSUER`)

Create an API key under **Users and Access,** [Integrations, App Store Connect API](https://appstoreconnect.apple.com/access/integrations/api) with the **Developer** (or **App Manager**) role. Download `AuthKey_XXXXXXXXXX.p8` once and save the raw `.p8` text (or single-line base64; `ci/notarize-key.sh` accepts both):

```sh
gh secret set APPLE_API_KEY < AuthKey_XXXXXXXXXX.p8
gh secret set APPLE_API_KEY_ID
gh secret set APPLE_API_ISSUER
```

Open **Actions, macOS, Run workflow**, check **Sign** (and **Notarize** for Apple notarization), or push a tag like `v0.1.0`. You do not need full Xcode for signing or notarization; Apple's `notarytool` and `stapler` ship with the Command Line Tools as well.

## What goes wrong and why

| What fails | Why it happens and how this template handles it | Reference |
| --- | --- | --- |
| `Build for macOS is supported only on macOS` on Windows | `electron-builder` throws this error in `packager.ts` when `--mac` or `-mwl` runs on Windows, because macOS packaging, DMG creation (`hdiutil`), and Apple signing require macOS. Keep `pack:win`, `pack:linux`, and `pack:mac` as separate scripts in `package.json` and run `pack:mac` on GitHub's `macos-26` runner. | [electron-builder GitHub Actions docs](https://www.electron.build/docs/features/github-actions) |
| Mac users see `"is damaged and can't be opened"` | Packaging edits `Info.plist` after copying Electron's binary, invalidating the bundle signature (`codesign --verify` reports `invalid Info.plist`). Sign with a Developer ID Application certificate and notarize with `ship`, or ad-hoc sign for testers. | [Electron code signing docs](https://www.electronjs.org/docs/latest/tutorial/code-signing) |
| `security import` rejects `.p12` with wrong password on macOS | OpenSSL 3 defaults to AES-256-CBC encryption that macOS Keychain rejects. Export with `openssl pkcs12 -export -legacy` and strip newlines from `CSC_LINK`. | [GitHub Xcode signing docs](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications) |
| `notarytool` fails when `APPLE_API_KEY` holds raw `.p8` text | `electron-builder` 26.18.0 passes `APPLE_API_KEY` straight to `@electron/notarize` 2.5.0, which passes it as `xcrun notarytool --key <path>`. `ci/notarize-key.sh` writes the secret to a `0600` temp `.p8` file before building and deletes it on exit. | [electron-builder notarization docs](https://www.electron.build/docs/notarization) |
| Signed app crashes on launch under Hardened Runtime | V8 JIT compilation requires `com.apple.security.cs.allow-jit` under Hardened Runtime (`hardenedRuntime: true`). `build/entitlements.mac.plist` and `build/entitlements.mac.inherit.plist` include the three Hardened Runtime entitlements shipped in `electron-builder` 26.18.0's template. | [electron-builder macOS docs](https://www.electron.build/docs/mac) |
| Native C++ or Rust Node addons fail on `x64` when built on `arm64` | Pure JavaScript Electron apps cross-package cleanly for both `arm64` and `x64` on `macos-26`. If you add native modules like `better-sqlite3` or `sharp`, split the workflow matrix onto `macos-26` (Apple silicon) and `macos-26-intel` (Intel) so each architecture compiles natively. | [GitHub macOS runner images](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md) |
| Job sits on `"Waiting for a runner"` on Apple silicon | GitHub's free Apple silicon queue backs up during busy hours. In 24 hours up to December 28, 2026, we saw 129 of 1,992 public Apple silicon builds get no runner versus 1 of 367 on Intel. For pure JS apps, switching `runs-on` to `macos-26-intel` still builds both `arm64` and `x64`. | [GitHub `macos-26` Intel image](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-Readme.md) |
| `Permission denied` on `ci/*.sh` after editing on Windows | Windows NTFS does not track POSIX executable bits. Stage new or edited scripts with `git add --chmod=+x ci/*.sh`. | Git index mode |

## What costs what

- **GitHub Actions (this template):** Free on standard macOS runners (`macos-26`, `macos-26-intel`) and `ubuntu-slim` in **public repositories** ([GitHub Actions billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions)). In **private repositories**, standard macOS runners cost **US$0.062 per minute** (`ubuntu-slim` is US$0.002 per minute), rounded up to whole minutes ([runner pricing](https://docs.github.com/en/billing/reference/actions-runner-pricing)), using your monthly included compute allowance first (US$12 on Free, about 193 macOS minutes; US$18 on Pro or Team; US$300 on Enterprise Cloud).
- **Signing and notarization for public distribution:** Requires the [Apple Developer Program](https://developer.apple.com/programs/) at **US$99 a year**. You do not need it for the unsigned `.dmg`/`.zip` builds or the `capturePage()` smoke test.
- **Signing without a Mac at all:** If you already have an unsigned `.app` and only need to sign and notarize it, [rcodesign](https://gregoryszorc.com/docs/apple-codesign/stable/) is free and runs on Windows and Linux.

## When you need to click through your app on a real Mac

A CI screenshot proves your window opened once, not that menu bars, native dialogs, drag-and-drop, auto-updates, or Gatekeeper prompts behave the way users expect. When you want to open and test your Electron app interactively from Windows or Linux, you can rent a whole Mac mini M6 in Calgary from [Roomier](https://roomier.dev) (12 cores, 16 GB of memory, 245 GB of disk with 130 GB free, macOS 27, with Xcode 27.3, the iPhone simulator, Homebrew, Node.js, and Git already on it, and no ID check).

From your project folder on Windows or Linux, run `npx -y roomier up` to copy your app over, build it, and open it on the Mac's desktop in your browser with nothing to install (add `--store` to bring the built Mac app back to your computer as a zip). You get a standard user by default (administrator rights are available if you say so when you order, at the same price, with less memory). It costs US$139 a month and you can leave on any day and [only pay for the days you had it](https://roomier.dev/mac/order?for=month), or US$59 a week or US$15 a day (day and week rentals end by themselves).

## Pinned versions and what was checked

Checked December 30, 2026:

- **Electron `45.8.3`** ([GitHub release](https://github.com/electron/electron/releases/tag/v45.8.3), [code signing guide](https://www.electronjs.org/docs/latest/tutorial/code-signing))
- **`electron-builder` `26.18.0`** ([GitHub](https://github.com/electron-userland/electron-builder), [macOS docs](https://www.electron.build/docs/mac); bundles `@electron/osx-sign` `1.3.3` and `@electron/notarize` `2.5.0`)
- **GitHub runner `macos-26`** (macOS 26.7.3 Apple silicon, Node.js 24.24.0; [image README](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md))
- **GitHub Actions:** `actions/checkout@v7.0.1`, `actions/setup-node@v7.2.0`, `actions/upload-artifact@v7.0.2`

Verification status:

- **Checked offline (`ci/selftest.sh`):** `bash -n` on all 9 scripts, `node --check` and `node --test` unit tests, `package.json` metadata resolution, macOS entitlements plist validation, `ci/secrets.sh` missing-secret checks and zero secret leakage, `ci/notarize-key.sh` raw and base64 `.p8` handling and cleanup, mocked `ci/smoke-test.sh` launch and `--disable-gpu` fallback, OpenSSL `-legacy` `.p12` export round-trip, and workflow permissions.
- **Pending the first green GitHub Actions run:** live `npm install`, `electron-builder` packaging for `arm64` and `x64` `.dmg` and `.zip`, `lipo -archs` checks, and live launch + `webContents.capturePage()` screenshot (`ci-out/window.png`) on `macos-26`.
- **Not tried:** real Developer ID signing and Apple `notarytool` notarization (`ship` job) require a paid Apple Developer Program account and have not been run against Apple's notarization service from this template.

---

Made by [Roomier](https://roomier.dev), Meridian 15 Ltd., Calgary, Canada. Questions or corrections: hello@roomier.dev.

[MIT License](LICENSE). Not affiliated with Apple, Electron, OpenJS Foundation, Tauri, or GitHub. Apple, Xcode, macOS, and Gatekeeper are trademarks of Apple Inc. GitHub is a trademark of GitHub, Inc.
