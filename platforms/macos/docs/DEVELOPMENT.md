# ProxyManagerApp — macOS Development Guide

This document describes how to develop, test, build, and release the **ProxyManagerApp** macOS menu-bar app.

## Table of contents

1. [Prerequisites](#1-prerequisites)
2. [Repository layout](#2-repository-layout)
3. [Local development](#3-local-development)
4. [Configuration (runtime)](#4-configuration-runtime)
5. [Testing](#5-testing)
6. [Building the app bundle](#6-building-the-app-bundle)
7. [Continuous integration](#7-continuous-integration)
8. [Releases](#8-releases)
9. [In-app updates (private repo)](#9-in-app-updates-private-repo)
10. [Troubleshooting](#10-troubleshooting)

---

## 1. Prerequisites

| Requirement | Notes |
|-------------|--------|
| macOS 13+ | App uses `MenuBarExtra`, `SMAppService` |
| **Full Xcode** | Not Command Line Tools only — SwiftUI macros (`@State`, etc.) need Xcode |
| Active developer dir | `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer` |
| Git | For clone / tags / push |
| (Optional) Homebrew | e.g. `brew install gh` for GitHub CLI |

Verify:

```bash
xcode-select -p
# → /Applications/Xcode.app/Contents/Developer

swift --version
xcodebuild -version
```

---

## 2. Repository layout

```text
ProxyManagerApp/
├── Package.swift                 # SwiftPM executable package
├── build_app.sh                  # Universal build → ProxyManagerApp.app + /Applications install
├── README.md
├── LICENSE
├── docs/
│   └── DEVELOPMENT.md            # This file
└── ProxyManagerApp/
    ├── ProxyManagerApp.swift     # @main, MenuBarExtra, tray UI
    ├── ContentView.swift         # Settings window (tabs)
    ├── ProxyManager.swift        # networksetup / DNS / presets
    ├── AppSupport.swift          # L10n, settings, updates, Keychain
    └── Info.plist                # Used when assembling the .app
```

Runtime data (not in git):

```text
~/Library/Application Support/ProxyManagerApp/
```

`profiles.json` stores the proxy profiles and their endpoints used by the app. `config.json` stores legacy
defaults used only when the built-in profiles are first created; `bypass.json` stores bypass domains and
`state.json` stores DNS restore/startup state.

Supported settings and credentials from earlier app versions are migrated on first launch; source files are left untouched.

---

## 3. Local development

### Clone and open

```bash
git clone git@github.com:sakura-osa/ProxyManagerApp.git
cd ProxyManagerApp/platforms/macos
open Package.swift          # Xcode
```

### Run from Xcode

1. Select the **ProxyManagerApp** scheme.
2. Run (⌘R).

Note: running the raw binary from Xcode/`swift run` can log harmless `linkd` / “missing main bundle identifier” messages. Prefer `./build_app.sh` + `open /Applications/ProxyManagerApp.app` for realistic behavior (login item, notifications, bundle ID). The build script prompts for administrator authorization, installs the app, and applies the ownership required by the privileged helper.

### Run via SwiftPM

```bash
swift build
swift run
```

### Iterate on UI / logic

| Area | Primary files |
|------|----------------|
| Tray menu | `ProxyManagerApp.swift` (`MenuBarView`) |
| Settings tabs | `ContentView.swift` (`Settings` window) |
| Proxy apply / status | `ProxyManager.swift` |
| Language, login, updates | `AppSupport.swift` |

After changing endpoints or presets, exercise **Apply** in the Proxies tab and confirm **Status** matches `networksetup` output.

---

## 4. Configuration (runtime)

The app's proxy profiles are persisted in `profiles.json`; edit them in **Settings > Proxies**. The old
`config.json` fields below remain for compatibility and are used to seed the built-in profiles only when
`profiles.json` is first created:

| Setting | Role |
|---------|------|
| `PROXY_PORT` | Port for HTTP/HTTPS/SOCKS presets |
| `SERVER_DXP4800` | Host serving `m.pac` / `h.pac` / `p.pac` / `x.pac` / `tun.pac` |
| `PROXY_HOSTED` / `PROXY_PAID` / `PROXY_MIXED` / `PROXY_FALLBACK` | Manual proxy hosts |
| `DEFAULT_DNS_IP` | Deprecated; DNS restore now uses the saved state in `state.json` |

`HOSTED_MAC` HTTP host is **fixed** at `192.168.79.5` (same as `proxy_mgr.sh`). Once profiles exist, their
stored endpoints are authoritative; changing these legacy defaults does not rewrite existing profiles.

---

## 5. Testing

Run the focused privileged-command validator tests, then use the checklist below for the macOS UI and system integration:

```bash
swift test --package-path platforms/macos
```

### 5.1 Smoke (no network change)

1. Launch `ProxyManagerApp.app` — tray icon appears.
2. Open **Settings…** — window comes to front.
3. Switch **General → Language** (en / 简体中文 / 繁體中文) — labels update.
4. **Status** tab → **Refresh** — shows Auto/HTTP/HTTPS/SOCKS/Bypass/DNS lines.

### 5.2 Proxy switch (helper setup required once)

1. Quit any running copy, run `./build_app.sh`, and approve its administrator prompt. The script installs the app
   at `/Applications/ProxyManagerApp.app` and applies root ownership. Open that installed copy.
2. In **General → Privileged Helper**, click **Register Helper**. If approval is required, the app opens
   **System Settings → General → Login Items & Extensions**; enable **ProxyManagerApp** under **Allow in the Background**.
3. Return to General and confirm **Registered and running**. The helper setup instructions remain visible until registration or approval is complete.
5. Fill real endpoints in **Endpoints** → Save.
6. **Proxies** tab: select a PAC row → **Apply**; no password prompt should appear.
7. Confirm the UI shows “Proxy settings applied and verified” and Status shows Auto enabled + expected PAC URL; DNS host matches script rules.
8. Select a Manual row → **Apply** — PAC off, HTTP/HTTPS/SOCKS on.
9. In **Proxies**, **Enable Proxy** applies the selected profile (or last-used profile if none is selected); **Disable Proxy** turns off all proxy settings.

### 5.3 Tray

1. Open tray popover — PAC section first, then Manual.
2. Click a preset — popover **stays open**; checkmark moves.
3. **Quit Proxy Switcher**.

### 5.4 Login item

1. General → enable **Start at login**.
2. Log out/in or reboot — app should start (only when installed as a real `.app`).

### 5.5 Updates (private repo)

1. Create a classic PAT with **`repo`** scope.
2. General → set repo `sakura-osa/ProxyManagerApp`, paste token.
3. **Check for Updates…**
   - No newer tag → “up to date”.
   - Newer tag on GitHub Releases → “Update available” + release link.
4. Invalid token → 401/403 message; missing token on private repo → 404 guidance.

### 5.6 Regression vs original script

Compare behavior with `proxy_mgr.sh` for the same preset names (`auto_mixed`, `http_hosted_mac`, etc.): mutually exclusive PAC vs manual, bypass list applied, DNS host selection.

---

## 6. Building the app bundle

```bash
./build_app.sh
open /Applications/ProxyManagerApp.app
```

The script builds two release binaries with these SwiftPM target triples:

- `arm64-apple-macosx13.0`
- `x86_64-apple-macosx13.0`

It combines them into one executable using `lipo`. The build can run on either Intel or Apple Silicon with a compatible full Xcode toolchain.

Verify the output:

```bash
lipo -archs ProxyManagerApp.app/Contents/MacOS/ProxyManagerApp
# Must list: arm64 x86_64
```

The script assembles and ad-hoc signs `ProxyManagerApp.app` in the repository root, then installs it at
`/Applications/ProxyManagerApp.app` and sets `root:wheel` ownership. It asks for administrator authorization.

Gatekeeper (first open):

```bash
xattr -cr /Applications/ProxyManagerApp.app
open /Applications/ProxyManagerApp.app
```

**Do not commit** `.build/`, `ProxyManagerApp.app/`, or `.DS_Store` (see `.gitignore`).

---

## 7. Continuous integration

Workflows are maintained at the repository root: `.github/workflows/ci.yml` and
`.github/workflows/release.yml`.

The CI workflow runs the shared release-contract checks and builds/tests both platforms. Its macOS job
verifies that the app bundle contains both `arm64` and `x86_64`.

---

## 8. Releases

The unified release workflow is `.github/workflows/release.yml` (repository-root path).

### Version number

`VERSION` at the repository root is the single source of truth. The macOS build reads it through
`version.env.sh`; do not change a separate version constant for a release.

### Tag and publish

```bash
./shared/scripts/bump-version.sh 0.1.5
# Replace the CHANGELOG placeholder, then commit the version and notes.
./shared/scripts/release.sh --tag --push
```

For a version tag, the workflow validates the tag, `VERSION`, `CHANGELOG.md`, and release contract, then
builds the Windows and macOS assets and publishes them together. A manual workflow run builds artifacts
without publishing. The macOS asset is `ProxyManagerApp-macos-universal.app.zip`.

### Manual local artifact (optional)

```bash
./build_app.sh
ditto -c -k --sequesterRsrc --keepParent ProxyManagerApp.app ProxyManagerApp-macos-universal.app.zip
```

---

## 9. In-app updates (private repo)

Because the repository is **private**, unauthenticated `GET /repos/.../releases/latest` returns 404.

| Piece | Detail |
|-------|--------|
| Repo field | `owner/name` (default `sakura-osa/ProxyManagerApp`) |
| Token | Classic PAT, scope **`repo`**, stored in Keychain |
| API | `Authorization: Bearer <token>` on releases/latest |
| Comparison | Remote release tag vs the version embedded in the app bundle |

Do not commit tokens. Prefer rotation and least privilege.

The UI links to the **release page** for download (browser session / existing GitHub auth).

---

## 10. Troubleshooting

| Symptom | Likely cause / fix |
|---------|---------------------|
| `SwiftUIMacros.StateMacro` not found | Only CLT installed → install Xcode, fix `xcode-select` |
| `build_app.sh` cannot find binary | Clean `.build/` and re-run the build |
| Proxy changes fail with helper not ready | Register the helper in General and approve it in System Settings → General → Login Items & Extensions |
| Window sinks after Apply | Rebuild if on an old commit (focus reclaim) |
| Update check 404 | Private repo without PAT, or no release yet |
| Update check 401/403 | Bad/expired token or missing `repo` scope |
| Start at login does nothing | Not a real `.app`, or login-item permission denied |
| Wrong DNS / proxy host | Fill **Endpoints** from `common.sh` and Save |

### Clean rebuild

```bash
rm -rf .build ProxyManagerApp.app
./build_app.sh
```

---

## Quick reference

```bash
# Develop
open Package.swift

# Daily driver universal build
./build_app.sh && open /Applications/ProxyManagerApp.app

# Verify architectures
lipo -archs ProxyManagerApp.app/Contents/MacOS/ProxyManagerApp

# Ship from the repository root using shared/scripts/release.sh
```
