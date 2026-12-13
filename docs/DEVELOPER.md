# Developer guide — ProxyManagerApp

How to develop, test, version, and release the monorepo.

**Default branch: `master`.** Use `master` for day-to-day work and PRs.

Related docs:

| Doc | Topic |
|-----|--------|
| [ARCHITECTURE.md](./ARCHITECTURE.md) | Monorepo layout, shared profile model |
| [VERSIONING.md](./VERSIONING.md) | Single product version (`VERSION` + tags) |
| [RELEASE.md](./RELEASE.md) | Short release checklist |
| [MIGRATION.md](./MIGRATION.md) | Legacy repos → this monorepo |

---

## 1. Repository layout

```text
ProxyManagerApp/
├── VERSION                         # single product version (e.g. 0.1.1)
├── CHANGELOG.md                    # ## [vX.Y.Z] sections
├── docs/
│   ├── DEVELOPER.md                # this file
│   ├── ARCHITECTURE.md
│   ├── VERSIONING.md
│   ├── RELEASE.md
│   └── MIGRATION.md
├── shared/
│   ├── schema/profile-config.schema.json
│   └── scripts/
│       ├── bump-version.sh
│       └── import-platforms.sh
├── platforms/
│   ├── windows/                    # .NET 10 WinForms tray (from ProxyManager)
│   │   ├── Directory.Build.props   # reads ../../VERSION
│   │   ├── ProxyManager.sln
│   │   ├── ProxyPacStatusApp/
│   │   ├── ProxyPacUpdater/
│   │   └── Shared/
│   └── macos/                      # SwiftUI MenuBarExtra (from ProxySwitcher)
│       ├── build_app.sh
│       ├── version.env.sh          # resolves APP_VERSION
│       ├── Package.swift
│       └── ProxySwitcher/
└── .github/workflows/
    ├── ci.yml                      # push/PR → build both platforms
    └── release.yml                 # tag v* → four artifacts + GitHub Release
```

---

## 2. Prerequisites

### Windows (platforms/windows)

| Tool | Notes |
|------|--------|
| Windows 10/11 | Desktop |
| [.NET 10 SDK](https://dotnet.microsoft.com/download) | `net10.0-windows` |
| Git | |
| Admin / UAC | Proxy / `netsh` changes elevate |
| (Optional) Visual Studio 2022+ | WinForms designer |

### macOS (platforms/macos)

| Tool | Notes |
|------|--------|
| macOS 13+ | MenuBarExtra, SMAppService |
| **Full Xcode** | Not Command Line Tools only |
| `xcode-select` | `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer` |
| Git | |

---

## 3. Clone and branch

```bash
git clone git@github.com:sakura-osa/ProxyManagerApp.git
cd ProxyManagerApp
git checkout master
git pull origin master
```

Feature work:

```bash
git checkout -b feature/your-topic
# ... commit ...
git push -u origin feature/your-topic
# open PR → master
```

---

## 4. Local development

### 4.1 Windows

```powershell
cd platforms\windows

# Debug iterate
dotnet build ProxyManager.sln -c Debug

# Release
dotnet build ProxyManager.sln -c Release

# Config / migration tests (if present)
dotnet run --project Shared.Tests -c Release

# Publish one RID (self-contained single-file)
dotnet publish ProxyPacStatusApp\ProxyPacStatusApp.csproj `
  -c Release -f net10.0-windows -r win-x64 --self-contained true `
  /p:PublishSingleFile=true

# Also publish updater when packaging locally, then copy next to the app
dotnet publish ProxyPacUpdater\ProxyPacUpdater.csproj `
  -c Release -f net10.0-windows -r win-x64 --self-contained true `
  /p:PublishSingleFile=true
```

Version for local builds comes from repo root **`VERSION`** via `Directory.Build.props` (unless you pass `/p:Version=...`).

Run elevated (or accept UAC) when testing proxy toggles.

Useful CLI (if wired in the app):

```text
ProxyPacStatusApp.exe /exit
ProxyPacStatusApp.exe /checkUpdate
```

Config (typical): `%AppData%\ProxyManager\` — see platform DEVELOPER notes under `platforms/windows` after import.

### 4.2 macOS

```bash
cd platforms/macos

# Prefer full .app for realistic login item / notifications
chmod +x build_app.sh
./build_app.sh
open ProxySwitcher.app

# Verify universal binary
lipo -archs ProxySwitcher.app/Contents/MacOS/ProxySwitcher
# expect: arm64 x86_64

# Gatekeeper (first open)
xattr -cr ProxySwitcher.app && open ProxySwitcher.app
```

Version resolution (`version.env.sh` / `build_app.sh`):

1. `APP_VERSION` env if set  
2. Exact git tag on repo root  
3. Root `VERSION` file  
4. Fallback `0.0.0`

Ensure `build_app.sh` sources `version.env.sh` so local builds match the product version:

```bash
source "$(dirname "$0")/version.env.sh"
```

SwiftPM iterate (optional):

```bash
open Package.swift   # Xcode
# or: swift build && swift run
```

---

## 5. Versioning (one version for both platforms)

| Input | Role |
|-------|------|
| **`VERSION`** | Single-line semver at repo root (e.g. `0.1.1`) |
| **Git tag `vX.Y.Z`** | Triggers release; **must equal** `VERSION` |
| **CHANGELOG.md** | `## [vX.Y.Z]` block used as release notes |

Bump helper:

```bash
./shared/scripts/bump-version.sh 0.1.2
# then edit CHANGELOG.md
```

Details: [VERSIONING.md](./VERSIONING.md).

---

## 6. Continuous integration

Workflow: **`.github/workflows/ci.yml`**

| Trigger | Jobs |
|---------|------|
| Push / PR to `main` or `master` | **windows** matrix `win-x64`, `win-arm64` — restore/build (and Shared.Tests if present) |
| Same | **macos** — `build_app.sh`, verify `arm64` + `x86_64` via `lipo` |

CI does **not** publish a GitHub Release. It only validates that both platform trees build.

If sources are missing under `platforms/`, jobs may skip or soft-fail with a “not imported yet” message — ensure `platforms/windows` and `platforms/macos` are complete on `master`.

---

## 7. Release (CI packages all four architectures)

Workflow: **`.github/workflows/release.yml`**

### 7.1 Checklist before tagging

- [ ] Changes merged to **`master`**
- [ ] `VERSION` updated (e.g. `0.1.2`)
- [ ] `CHANGELOG.md` has `## [v0.1.2]` with user-facing notes
- [ ] Windows smoke: build + tray toggle
- [ ] macOS smoke: `./build_app.sh` + universal `lipo`
- [ ] Working tree clean

### 7.2 Tag and push

```bash
git checkout master
git pull origin master

# VERSION already set; CHANGELOG section already added
git add VERSION CHANGELOG.md
git commit -m "Release v0.1.2"
git tag -a v0.1.2 -m "v0.1.2"
git push origin master --tags
```

### 7.3 What the workflow does

1. **prepare** — Fail if tag (`vX.Y.Z`) ≠ contents of `VERSION`.
2. **windows** — Publish `win-x64` and `win-arm64` self-contained zips.
3. **macos** — Universal `.app` zip (`APP_VERSION` from tag).
4. **publish** — Attach artifacts + checksums; body from CHANGELOG section.

### 7.4 Expected artifacts

| File |
|------|
| `ProxyManagerApp-win-x64.zip` |
| `ProxyManagerApp-win-arm64.zip` |
| `ProxyManagerApp-macos-universal.app.zip` |
| checksums / `.sha256` as produced by the workflow |

Monitor: **Actions** tab → **Release** workflow → [Releases](https://github.com/sakura-osa/ProxyManagerApp/releases).

---

## 8. Feature status (honest)

This monorepo **consolidates** two apps and a **shared version + CI pipeline**. Feature parity is **not** complete yet:

| Area | Windows | macOS | Unified goal |
|------|---------|-------|----------------|
| PAC profiles | Yes | Yes | Yes |
| Manual `host:port` | Extend | Yes | Yes |
| Bypass domains | Add | Yes | Yes |
| Config schema / safe-mode | Yes | Port | Yes |
| Multi-language | Re-add | Yes | Yes |
| Single version + 4-arch release | Wired | Wired | Done when sources present |

Prefer shared schema in `shared/schema/` when changing profile/config shape.

---

## 9. Troubleshooting

| Symptom | What to check |
|---------|----------------|
| Release fails “VERSION does not match tag” | Align `VERSION` and tag (`v` + same numbers) |
| CI macOS fails Xcode / macros | Runner needs full Xcode; local: `xcode-select -p` |
| CI Windows “sources not imported” | `platforms/windows` missing projects on the branch |
| Local macOS `lipo` missing arch | Re-run `build_app.sh` with full Xcode; clean `.build` |
| Windows version still 1.0.x in binary | Ensure `Directory.Build.props` is present; rebuild; avoid stale hardcoded csproj if it forces Version |
| Gatekeeper blocks `.app` | `xattr -cr ProxySwitcher.app` |
| Wrong branch | Develop on **`master`**, not `main` |

---

## 10. Quick reference

```bash
# Dev — Windows
cd platforms/windows && dotnet build ProxyManager.sln -c Release

# Dev — macOS
cd platforms/macos && ./build_app.sh && lipo -archs ProxySwitcher.app/Contents/MacOS/ProxySwitcher

# Version bump
./shared/scripts/bump-version.sh 0.1.2
# edit CHANGELOG → commit → tag v0.1.2 → push master --tags
```
