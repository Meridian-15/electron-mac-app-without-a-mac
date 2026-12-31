# How do I build, sign and notarize my Electron app for macOS from Windows or Linux?

Use GitHub Actions' macOS runner with `electron-builder` to package your Electron app for Apple silicon (`arm64`) and Intel (`x64`), launch the packed app to prove its window opens with `webContents.capturePage()`, and download unsigned `.dmg` and `.zip` builds from Windows or Linux with no Apple account. Standard macOS runners are free in a public repository and billed per minute in a private one. When you are ready to distribute to Mac users outside the App Store, add your Developer ID certificate and App Store Connect API secrets to sign and notarize the `.app` inside.

<img src="docs/window.png" width="540" alt="This template's packed Electron app window on macOS, captured by webContents.capturePage() on GitHub Actions">

Captured from the packed arm64 app on GitHub's `macos-26` runner in [its first green run](https://github.com/Meridian-15/electron-mac-app-without-a-mac/actions/runs/52651178724), which took 2 min 38 s for both architectures.

We're [Roomier](https://roomier.dev), and we rent out Macs. If you need to click through your app on macOS yourself, you can open the desktop of a rented Mac mini M6 in your browser. Xcode 27.3 and the iPhone simulator are on it, and nobody asks for your ID. It's [US$15 a day](https://roomier.dev/mac/order?for=day&from=github), US$59 a week or US$139 a month. [What it's good for](#when-githubs-macs-are-enough-and-when-to-rent-one)

## The free way (three steps from Windows or Linux)

1. **Create your repository from this template.** Click **Use this template** on GitHub, choose **Public** so GitHub's standard macOS runners cost nothing, and clone it on Windows or Linux.
2. **Edit and test locally.** Change `src/index.html`, `src/main.js`, or `src/logic.js`, run the tests, and open the window locally (Node.js 22.12 or newer for Electron 45.8.3):

```sh
npm install
npm test
npm start
```

3. **Push to `main` and download the macOS artifacts.** Open the **Actions** tab on GitHub and download `macos-window-screenshot` (`window.png`), `macos-unsigned-arm64`, and `macos-unsigned-x64` (`.dmg` and `.zip` for each).

### Using this in your own Electron app

1. **Copy these files** into your repository root: `.github/workflows/mac.yml`, `build/entitlements.mac.plist`, `build/entitlements.mac.inherit.plist`, and `ci/`.
2. **Set your app names** in `package.json` under `build` (or in `electron-builder.yml` / `electron-builder.json`):
   - `appId`: a reverse-domain ID you own, such as `com.yourcompany.yourapp`
   - `productName`: the name shown for `<productName>.app`
   - `mac.hardenedRuntime: true`, `mac.entitlements`, and `mac.entitlementsInherit` pointing to the two `.plist` files above
3. **Package manager:** `ci/install.sh` and `ci/test.sh` auto-detect `npm`, `pnpm`, `yarn`, and `bun` from your lockfile or `packageManager` field, and skip unit tests if your `package.json` has no `test` script.
4. **Monorepo:** Set `APP_DIR` in `.github/workflows/mac.yml` (for example `APP_DIR: 'apps/desktop'`). Dependencies install at the workspace root when a root lockfile exists, and `electron-builder` runs inside `APP_DIR`.
5. **Smoke-test hook:** Either copy the `ELECTRON_SMOKE_OUT` block from `src/main.js` into your main process so `ci/smoke-test.sh` can capture a screenshot and exit cleanly, or delete the `Launch packed arm64 app` and `macos-window-screenshot` steps from `.github/workflows/mac.yml` (otherwise CI will launch your app and time out).
6. **On Windows, mark the scripts executable before committing:**

```sh
git add --chmod=+x ci/*.sh
```

## What comes out

Every push to `main` and every pull request runs `build` on `macos-26` with no Apple account. Pushing a `v*` tag or running the workflow manually with **Sign** or **Notarize** checked also runs `secrets` and `ship`.

| Job | Runner | Apple account? | Artifact | Status and what it proves |
| --- | --- | --- | --- | --- |
| `build` | `macos-26` | No | `macos-window-screenshot` (`window.png`) | Packed `arm64` `.app` starts cleanly (exit code 0), populates UI through sandboxed IPC preload, and saves a non-blank `webContents.capturePage()` PNG. |
| `build` | `macos-26` | No | `macos-unsigned-arm64`, `macos-unsigned-x64` | Unsigned `.dmg` and `.zip` for both architectures (`lipo -archs` verified on both Mach-O binaries). |
| `secrets` | `ubuntu-slim` | Checks secrets first | None | Checked offline: fails in seconds with exact missing secret names before booking a Mac runner. |
| `ship` | `macos-26` | Yes (US$99/yr) | `macos-signed-arm64`, `macos-signed-x64` | **Not tried with a real Apple account:** signs, notarizes via `notarytool`, and staples the `.app` bundle inside each `.dmg` and `.zip`, verified with `codesign`, `xcrun stapler validate`, and `spctl`. (`dmg.sign` is `false`, so the `.dmg` wrapper itself is not separately signed or stapled; set `dmg.sign: true` and notarize the `.dmg` if you want that too.) |

**How Tauri differs in one line:** Tauri uses macOS's built-in WebKit instead of bundling Chromium, builds through `tauri-apps/tauri-action` (including `arm64` cross-builds on `macos-26-intel` via `rustup target add aarch64-apple-darwin`), and reads `APPLE_CERTIFICATE`, `APPLE_SIGNING_IDENTITY`, and `APPLE_API_KEY_PATH` instead of `CSC_LINK` and `APPLE_API_KEY` ([Tauri macOS signing](https://v2.tauri.app/distribute/sign/macos/)).

## Signing and notarizing from Windows or Linux (no Mac required)

> **Not yet run with a real Apple account:** The `ship` job follows `electron-builder` 26.18.0's and Apple's `notarytool` contract and its secret/key scripts are checked offline, but live Developer ID signing and notarization have not been executed against Apple's servers from this template.

Unsigned builds work for CI, but macOS Gatekeeper blocks downloaded unsigned apps with `"is damaged and can't be opened"` because editing `Info.plist` without re-signing breaks the bundle seal.

- **Free, for testers:** Run `codesign --force --deep --sign - "Electron Mac Starter.app"` on a Mac, or sign and notarize from Windows or Linux with open-source [rcodesign](https://gregoryszorc.com/docs/apple-codesign/stable/). Testers still have to allow an ad-hoc signed app once in **System Settings, Privacy & Security**.
- **For public release:** Join the [Apple Developer Program](https://developer.apple.com/programs/) (US$99 a year), set your own `build.appId` in `package.json`, and create the five secrets below from Windows or Linux.

Run the OpenSSL commands in Git Bash ([Git for Windows](https://gitforwindows.org/)), WSL, or Linux. Use the [GitHub CLI](https://cli.github.com/) below or paste each value under **Settings, Secrets and variables, Actions**.

### 1. Developer ID Application certificate (`CSC_LINK`, `CSC_KEY_PASSWORD`)

Create a 2048-bit RSA key and CSR (`MSYS_NO_PATHCONV=1` stops Git Bash from rewriting `-subj`):

```sh
MSYS_NO_PATHCONV=1 openssl req -new -newkey rsa:2048 -nodes \
  -keyout developer-id.key -out developer-id.csr \
  -subj "/emailAddress=you@example.com/CN=Your Name/C=US"
```

Upload `developer-id.csr` at [Apple Certificates](https://developer.apple.com/account/resources/certificates/add), pick **Developer ID Application** (Account Holder role only; not Apple Distribution, which is for the Mac App Store), and download `developerID_application.cer`.

Convert the `.cer` to PEM and export a `.p12` (keep `-legacy` on OpenSSL 3 so macOS `security import` accepts it; omit `-legacy` on OpenSSL 1.1; keep `developer-id.key` out of git):

```sh
openssl x509 -inform der -in developerID_application.cer -out developer-id.pem
openssl pkcs12 -export -legacy -inkey developer-id.key -in developer-id.pem -out developer-id.p12
```

Base64-encode `developer-id.p12` to one line and save both secrets. In Git Bash or Linux:

```sh
base64 < developer-id.p12 | tr -d '\r\n' | gh secret set CSC_LINK
gh secret set CSC_KEY_PASSWORD
```

Or in Windows PowerShell:

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("developer-id.p12")) | gh secret set CSC_LINK
gh secret set CSC_KEY_PASSWORD
```

### 2. App Store Connect Team API key (`APPLE_API_KEY`, `APPLE_API_KEY_ID`, `APPLE_API_ISSUER`)

In [App Store Connect API](https://appstoreconnect.apple.com/access/integrations/api) under **Team Keys** (not Individual Keys, which have no Issuer ID), create a key with the **Developer** (or **App Manager**) role. Download `AuthKey_XXXXXXXXXX.p8` once and save the raw `.p8` text (or single-line base64; `ci/notarize-key.sh` accepts both):

```sh
gh secret set APPLE_API_KEY < AuthKey_XXXXXXXXXX.p8
gh secret set APPLE_API_KEY_ID
gh secret set APPLE_API_ISSUER
```

Open **Actions, macOS, Run workflow**, tick **Sign** (and **Notarize**), or push a `v*` tag. Apple's `notarytool` and `stapler` ship with the Command Line Tools as well as Xcode ([Apple notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)).

## What goes wrong and why

| What fails | Why and how this template handles it | Reference |
| --- | --- | --- |
| `Build for macOS is supported only on macOS` on Windows | `electron-builder` blocks `--mac` on Windows because DMG creation (`hdiutil`) and Apple signing need macOS. Keep `pack:win`, `pack:linux`, and `pack:mac` separate and run `pack:mac` on GitHub's Mac runner. | [electron-builder GitHub Actions (v26)](https://www.electron.build/v26/docs/features/github-actions) |
| `"is damaged and can't be opened"` on macOS | Packaging edits `Info.plist`, invalidating Electron's original bundle seal (`codesign --verify` reports `invalid Info.plist`). Sign and notarize with `ship`, or ad-hoc sign for testers. | [Electron code signing](https://www.electronjs.org/docs/latest/tutorial/code-signing) |
| `security import` rejects `.p12` password | OpenSSL 3 defaults to AES-256-CBC that macOS Keychain rejects. Export with `-legacy` and strip line breaks from `CSC_LINK`. | [GitHub Xcode signing docs](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications) |
| `notarytool` fails when `APPLE_API_KEY` holds `.p8` text | `electron-builder` 26.18.0 passes `APPLE_API_KEY` to `@electron/notarize` 2.5.0 as `xcrun notarytool --key <path>`. `ci/notarize-key.sh` writes a `0600` temp `.p8` file before building and deletes it on exit. | [electron-builder notarization (v26)](https://www.electron.build/v26/docs/notarization) |
| Signed app crashes under Hardened Runtime | V8 JIT needs `com.apple.security.cs.allow-jit` when `hardenedRuntime: true`. `build/entitlements.mac.plist` and `build/entitlements.mac.inherit.plist` match `electron-builder` 26.18.0's Hardened Runtime defaults. | [electron-builder macOS (v26)](https://www.electron.build/v26/docs/mac) |
| Native C++ or Rust addons fail on `x64` | Pure JS apps cross-package cleanly for both `arm64` and `x64` on `macos-26`. With native addons (`better-sqlite3`, `sharp`), split the workflow onto `macos-26` and `macos-26-intel` so each compiles natively. | [GitHub `macos-26` arm64 image](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md) |
| Job waits on `"Waiting for a runner"` | Free Apple silicon queues back up during peak hours (in 24 hours up to December 28, 2026, 129 of 1,992 public Apple silicon builds got no runner vs 1 of 367 on Intel). Pure JS apps can switch `runs-on` to `macos-26-intel` and still build both `arm64` and `x64`. | [GitHub `macos-26` Intel image](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-Readme.md) |
| `Permission denied` on `ci/*.sh` from Windows | NTFS does not store POSIX execute bits. Stage scripts with `git add --chmod=+x ci/*.sh`. | Git index mode |

## What costs what

- **GitHub Actions:** Free on `macos-26`, `macos-26-intel`, and `ubuntu-slim` in **public repositories** ([billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions)). In **private repositories**, standard macOS runners cost **US$0.062 per minute** (`ubuntu-slim` is US$0.002/min), rounded up to whole minutes ([runner pricing](https://docs.github.com/en/billing/reference/actions-runner-pricing)), drawn from your monthly included allowance first (US$12 on Free, about 193 macOS minutes; US$18 on Pro or Team; US$300 on Enterprise Cloud).
- **Apple Developer Program:** **US$99 a year** for Developer ID signing and notarization ([Apple](https://developer.apple.com/programs/)). Not needed for unsigned builds or the `capturePage()` smoke test.

## When GitHub's Macs are enough, and when to rent one

If GitHub's macOS build and window screenshot cover your checks, or somebody with a Mac can sanity-check your signed build for you, GitHub Actions is enough and you do not need a Mac of your own.

When you need to click through your Electron app yourself on macOS (menus, native dialogs, drag-and-drop, Gatekeeper prompts, or debugging a startup crash), you can rent a 16 GB Mac mini M6 in Calgary from [Roomier](https://roomier.dev) with no ID check. Run `npx -y roomier up` in your project folder from Windows or Linux to open your Electron app on the Mac's desktop in your browser. It costs US$139 a month and you can leave on any day and [only pay for the days you had it](https://roomier.dev/mac/order?for=month&from=github), or US$59 a week or [US$15 a day](https://roomier.dev/mac/order?for=day&from=github).

## Pinned versions and verification

Checked December 30, 2026:

- **Electron `45.8.3`** ([release](https://github.com/electron/electron/releases/tag/v45.8.3)), **`electron-builder` `26.18.0`** ([repo](https://github.com/electron-userland/electron-builder), bundling `@electron/osx-sign` `1.3.3` and `@electron/notarize` `2.5.0`)
- **Runner `macos-26`** (macOS 26.7.3 Apple silicon, Node.js 24.24.0) and Actions `checkout@v7.0.1`, `setup-node@v7.2.0`, `upload-artifact@v7.0.2`
- **Checked offline (`ci/selftest.sh`):** shell syntax, JS syntax, sandbox-safe preload check, unit tests, `package.json` / `electron-builder.yml` / monorepo / package-manager detection, explicit and default artifact staging, entitlements plist validation, secret and `.p8` key handling, mocked sign-only env cleanup and smoke-test launch, OpenSSL `-legacy` `.p12` round-trip, and workflow permissions.
- **Run on a Mac mini M6 (macOS 27.3.1, standard user, December 30, 2026, outside GitHub Actions):** `npm install` 6 s, `ci/build-unsigned.sh` 47 s for both architectures, `ci/smoke-test.sh` 4 s with exit code 0 and a picture of the window.
- **Passed on GitHub Actions on December 30, 2026 ([run](https://github.com/Meridian-15/electron-mac-app-without-a-mac/actions/runs/52651178724)):** live dependency install, `electron-builder` `arm64`/`x64` packaging, `lipo -archs`, and live `capturePage()` screenshot on `macos-26`.
- **Not tried:** live Developer ID signing and `notarytool` notarization (`ship` job) with a real Apple Developer account.

---

Made by [Roomier](https://roomier.dev), Meridian 15 Ltd., Calgary, Canada. Questions or corrections: hello@roomier.dev.

[MIT License](LICENSE). Not affiliated with Apple, Electron, OpenJS Foundation, Tauri, or GitHub. Apple, Xcode, macOS, and Gatekeeper are trademarks of Apple Inc. GitHub is a trademark of GitHub, Inc.
