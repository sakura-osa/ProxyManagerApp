# ProxyManagerApp

Cross-platform system proxy / PAC switcher for **macOS** (universal arm64 + x86_64) and **Windows** (x64 + arm64).

This repository consolidates:

| Former project | Platform | Role in this monorepo |
|----------------|----------|------------------------|
| [sakura-osa/ProxyManager](https://github.com/sakura-osa/ProxyManager) | Windows | `platforms/windows` |
| [sakura-osa/ProxySwitcher](https://github.com/sakura-osa/ProxySwitcher) | macOS | `platforms/macos` |

Both trees stay native implementations with a **shared release contract** (`shared/release-contract.json`),
a **single version** (`VERSION`) and a **single release pipeline** (`.github/workflows/release.yml`).

## Features

- User-editable **Manual** (`host:port`) and **PAC** profiles, validated the same way on both platforms
- One-click tray / menu-bar switching and an explicit Off
- Per-profile optional DNS
- Bypass domain list, persisted on both platforms (CIDR entries are expanded for Windows automatically)
- Live status with Mixed / Unknown detection
- Start at login
- In-app updates from GitHub Releases: SHA-256 verified, semver-aware (pre-releases sort correctly),
  skip-this-version, at most one automatic check per day, release notes shown before installing
  (token stored in DPAPI on Windows / Keychain on macOS)
- Robust config (schema version, migrations, atomic writes, backups, safe mode)
- DNS leak test helper
- Optional floating status bar (Windows)

See `docs/FEATURE_MERGE.md` for the per-platform feature matrix and the remaining differences.

## Repository layout

```text
ProxyManagerApp/
├── VERSION                              # single product version
├── CHANGELOG.md                         # one section per release, used as the release notes
├── docs/                                # ARCHITECTURE, FEATURE_MERGE, MIGRATION, RELEASE, VERSIONING
├── shared/
│   ├── release-contract.json            # asset names, repository, bundle id (checked in CI)
│   ├── schema/profile-config.schema.json
│   ├── fixtures/semver-cases.json       # version-comparison vectors used by the tests
│   └── scripts/                         # bump-version.sh, release.sh, check_release.py
├── platforms/
│   ├── windows/                         # .NET 10 WinForms tray app
│   └── macos/                           # SwiftUI MenuBarExtra app
└── .github/workflows/                   # ci.yml, release.yml (the only workflows GitHub reads)
```

## Quick start

### Windows

```powershell
cd platforms/windows
dotnet run --project Shared.Tests -c Release     # logic tests
dotnet build ProxyManager.sln -c Release
# See platforms/windows/DEVELOPER.md for publishing (win-x64 / win-arm64)
```

### macOS

```bash
cd platforms/macos
./build_app.sh            # needs full Xcode; version comes from ../../VERSION
open ProxyManagerApp.app
```

### Release

```bash
./shared/scripts/bump-version.sh 0.1.5      # VERSION + CHANGELOG skeleton
# edit CHANGELOG.md, then commit
./shared/scripts/release.sh --tag --push    # verifies everything, tags, pushes
```

Details: `docs/RELEASE.md`.

## Supported architectures

| OS | Architectures | Release asset |
|----|---------------|---------------|
| macOS 13+ | arm64, x86_64 (universal) | `ProxyManagerApp-macos-universal.app.zip` |
| Windows 10/11 | x64 | `ProxyManagerApp-win-x64.zip` |
| Windows 10/11 | arm64 | `ProxyManagerApp-win-arm64.zip` |

Every asset ships with a `<asset>.sha256` file; both updaters refuse to install without a matching hash.

## License

MIT, see `LICENSE`.

## Status

Platform sources are maintained in this repository. Open items and known differences are tracked in `docs/FEATURE_MERGE.md`.
