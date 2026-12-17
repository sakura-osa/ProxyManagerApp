# Developer Guide

Quick start for building and running the Windows app of **ProxyManagerApp** (tray PAC / proxy switcher).
Releases are produced for both platforms by the repository-level workflow; see `../../docs/RELEASE.md`.

---

## Prerequisites

| Tool | Notes |
|------|--------|
| **Windows 10 / 11 / Server (Desktop)** | WinForms + tray UI |
| **[.NET 10 SDK](https://dotnet.microsoft.com/download)** | Target framework is `net10.0-windows` |
| **Git** | Branch / tag / push |
| **Administrator** | App elevates on start (proxy / `netsh` / scheduled task) |
| **(Optional) Visual Studio 2022+** | WinForms designer for `*.Designer.cs` |

Clone:

```powershell
git clone https://github.com/sakura-osa/ProxyManagerApp.git
cd ProxyManagerApp/platforms/windows
```

---

## Solution layout

```text
platforms/windows/
├── ProxyManagerApp/       # Main tray app (ProxyManagerApp.exe)
├── ProxyPacUpdater/       # Updater UI + silent update (ProxyPacUpdater.exe)
├── Shared/                # Lang, settings, IPC, UiFont, logging, update helpers
├── Shared.Tests/          # Console test harness (also checks the shared fixtures)
├── publish.ps1            # Local publish of one project / runtime
├── publish_local.ps1      # Local publish of both apps for both runtimes
└── DEVELOPER.md           # This file
```

The shared release workflow, version file, and single source of release notes live at the repository root
(`.github/workflows`, `VERSION`, and `CHANGELOG.md`). Windows packages copy that root changelog beside the app and updater.

| Project | Role |
|---------|------|
| **ProxyManagerApp** | Tray icon, floating bar, Settings / About / Details, PAC toggle |
| **ProxyPacUpdater** | Check GitHub releases, download, apply, restart |
| **Shared** | Strings (en-US / zh-CN), config store + migrations, fonts, IPC |
| **Shared.Tests** | Console test harness for config/migration/checksum logic (`dotnet run --project Shared.Tests`) |

---

## Local build

### Debug (fast iterate)

```powershell
dotnet build ProxyManager.sln -c Debug
```

### Release (self-contained, single-file — same idea as CI)

**x64:**

```powershell
dotnet publish ProxyManagerApp/ProxyManagerApp.csproj `
  -c Release -f net10.0-windows -r win-x64 --self-contained true `
  /p:PublishSingleFile=true /p:PublishTrimmed=false `
  /p:IncludeNativeLibrariesForSelfExtract=true `
  -o .\publish\app\win-x64

dotnet publish ProxyPacUpdater/ProxyPacUpdater.csproj `
  -c Release -f net10.0-windows -r win-x64 --self-contained true `
  /p:PublishSingleFile=true /p:PublishTrimmed=false `
  /p:IncludeNativeLibrariesForSelfExtract=true `
  -o .\publish\updater\win-x64
```

**ARM64:** use `-r win-arm64` and matching `-o` folders.

For the local `.\publish_local.ps1` workflow, the script builds first, then requests administrator access for deployment.
It asks the running app to exit cleanly, waits for its processes to stop, and force-stops any remaining app/updater
processes before replacing their executables.

Copy runtime files next to the app exe:

```powershell
Copy-Item ProxyManagerApp\config.default.json .\publish\app\win-x64\ -Force
Copy-Item ..\..\CHANGELOG.md .\publish\app\win-x64\ -Force
Copy-Item .\publish\updater\win-x64\ProxyPacUpdater.exe .\publish\app\win-x64\ -Force
Copy-Item .\publish\app\win-x64\ProxyManagerApp.exe .\publish\app\win-x64\ProxyPacStatusApp.exe -Force
```

A full install folder looks like:

```text
ProxyManagerApp.exe
ProxyPacStatusApp.exe  # temporary compatibility alias for existing installations
ProxyPacUpdater.exe
config.default.json
CHANGELOG.md
```

---

## Run & debug

1. Prefer **Run as administrator** (or accept the UAC prompt the app raises).
2. Start:

```powershell
.\publish\app\win-x64\ProxyManagerApp.exe
# or from VS: set ProxyManagerApp as startup project
```

3. Tray icon → right-click for menu; double-click toggles proxy.

### Useful CLI

```text
ProxyManagerApp.exe /exit          # Signal running instance to exit (IPC)
ProxyManagerApp.exe /checkUpdate   # Trigger update check on running instance
ProxyManagerApp.exe /autoUpdate    # Trigger silent auto-update path
```

Single-instance is enforced via a global mutex; second launches forward these commands then exit.

### Config & logs

- **Config:** `%AppData%\ProxyManager\config.json` (settings + profiles) and `state.json` (window position, PAC on/off, startup counter). See *Configuration storage and upgrades* below.
- **Logs:** the About dialog's **Show logs** link opens the log folder. By default, rolling app and updater logs are stored in `%AppData%\ProxyManager\logs`; a configured log directory overrides this location. Files are rotated at 5 MiB, with up to three compressed archives.

### UI / i18n notes

- Strings live in `Shared/Resources/Strings.resx` (+ `zh-CN`).
- Runtime language: Settings → Language (live preview); persisted as `Lang` in config.
- Fonts: use `Shared.Utils.UiFont` (`ApplyTo` / `SetApplicationDefault`) so Chinese stays consistent on Win10 / Win11 / Server.

---

## Branching (lightweight)

| Branch | Purpose |
|--------|---------|
| `master` | Stable / release line |
| `fix/...` | Bugfixes |
| `ci/...` | Workflow / tooling |
| `dev-...` | Feature experiments |

Typical flow:

```text
feature branch → PR / merge to master → tag release
```

---

## Versioning & CHANGELOG

- One product version for Windows and macOS: the repository root **`VERSION`** file, read by `Directory.Build.props`.
- Tags are **`vMAJOR.MINOR.PATCH`** (or `-prerelease`) and must equal `VERSION`.
- File and assembly versions use the numeric core (`0.2.0.0`); the full text (`0.2.0-rc.1`) is the informational version the updater compares.
- Release notes come from the root `CHANGELOG.md` section `## [vX.Y.Z]`; the release fails without bullet entries.

See `../../docs/VERSIONING.md` and `../../docs/RELEASE.md`.

---

## Release process

Do not tag from this folder. Use the repository-level flow:

```bash
./shared/scripts/bump-version.sh 0.1.5
# edit CHANGELOG.md, commit
./shared/scripts/release.sh --tag --push
```

The workflow publishes `ProxyManagerApp-win-x64.zip` and `ProxyManagerApp-win-arm64.zip` (each with a `.sha256`) next to the macOS asset.
Run **Actions → Release → Run workflow** for a build-only dry run (nothing is published).

For a local build of both runtimes use `.\publish_local.ps1` (reads `../../VERSION`).

---

## Updater behavior (release consumers)

- The updater reads the latest GitHub Release of `sakura-osa/ProxyManagerApp` (configurable per install) and picks `ProxyManagerApp-win-<arch>.zip` for the OS architecture.
- It downloads `<zip>.sha256` first and refuses to install when the hash is missing or does not match.
- Versions are compared with `Shared/src/Update/SemVer.cs` (pre-releases sort below their release); a skipped version is not announced again and automatic checks run at most once a day.
- Optional GitHub token in Settings (protected with Windows DPAPI for the current user; never written in clear text or logged) helps with rate limits / private access.
- Release zips must keep **`ProxyManagerApp.exe`**, the transitional **`ProxyPacStatusApp.exe`** compatibility copy, **`ProxyPacUpdater.exe`**, **`config.default.json`**, and **`CHANGELOG.md`** at the archive root. The legacy-named copy lets existing installations update once; it starts `ProxyManagerApp.exe`.

---

## Troubleshooting

| Symptom | What to check |
|---------|----------------|
| UAC / “need admin” | Run elevated; proxy toggle needs admin for `netsh` / some settings |
| Tag push but no release | Actions tab for the failed job; `prepare` prints which check failed (version, CHANGELOG, contract) |
| `tag ... already exists` | Version already shipped — bump the version instead of moving a tag |
| Chinese font looks wrong | Ensure `UiFont` is applied; install a CJK font (YaHei) on the machine |
| Settings open was slow (older builds) | Fixed by not running `schtasks` on every Settings open |
| Second instance does nothing | Expected — use `/exit` or `/checkUpdate` on the second launch |

---

## Checklist before a release

- [ ] Changes merged to the intended branch (`master` for production)
- [ ] Manual smoke: tray toggle, Settings, language switch, floating bar
- [ ] `./shared/scripts/bump-version.sh X.Y.Z` run and `CHANGELOG.md` notes written
- [ ] `python3 shared/scripts/check_release.py --release` passes
- [ ] `./shared/scripts/release.sh --tag --push`
- [ ] CI green; Release assets: both Windows zips, macOS zip, `.sha256` files
- [ ] Install the zip on a clean machine and verify the version in About / updater

---

## Configuration storage and upgrades

| File | Location | Owner | On upgrade |
|------|----------|-------|------------|
| `config.default.json` | install dir | release zip | replaced by the updater every time |
| `config.json` | `%AppData%\ProxyManager` | the app (and the updater for `LastCheck` / `SkipVersion`) | migrated in memory, then saved atomically |
| `state.json` | same | the app | disposable; losing it only resets window position |
| `config.json.1` .. `.3` | same | the store | rolling backups |
| `backups\<version>\` | same | the app, before launching the updater | last 5 versions kept |

A `portable.flag` file next to the exe makes the install dir the data dir.

**Rules**

- The app must always start. Load order: `config.json` -> rolling backups -> pre-upgrade snapshots -> shipped defaults. A broken file is renamed `config.corrupt-<time>.json`, never deleted, and the user gets a tray notice.
- Three starts without reaching a clean run (10 s alive, or a normal exit) put the app in **safe mode**: defaults are loaded and the user's file is kept as `config.safemode-<time>.json`.
- A config with a **newer** `SchemaVersion` is opened read-only and never overwritten. Unknown fields are preserved on save (`[JsonExtensionData]`).
- Profiles are user-owned after first run. A built-in profile added by a later release is offered once (`SeededProfileIds`); a profile the user deleted stays deleted.
- Hand edits of `config.json` are picked up live (file watcher); an invalid edit is rejected and the previous settings stay active.

**Adding a setting:** add the property with its default. Nothing else: old files simply get the default.

**Changing the shape of config.json:** add a step to `ConfigMigrator.Steps`, bump `CurrentSchema`, add a fixture `Shared.Tests/fixtures/v<N>.json` taken from the last release that wrote that shape, and a test. Never edit a shipped step.

**Secrets:** the GitHub token is stored as `dpapi:...` (current-user scope). Set `ConfigManager.Protector` before first access (both `Main` methods do).

**Tests:** `dotnet run --project Shared.Tests` (runs on any OS; CI runs it before publishing). Besides the config logic it covers the update code (semver fixture, release JSON parsing, checksums) and bypass CIDR expansion.

---

## Languages

UI text lives in `Shared/Resources/Strings.resx` (English, neutral) and `Strings.zh-CN.resx`. The language is the `Lang` setting; `LanguageManager.ChangeLanguage` switches it live and re-applies it to every `ILanguageAware` window.

**Adding a string:** add it to both `.resx` files and a property to `Strings.Designer.cs` (same shape as its neighbours). New windows implement `ILanguageAware.ApplyLanguage()` and call `LanguageManager.Register(this)` (and `Unregister` on close).

Not translated yet: messages produced by the config store (`ConfigManager` notices) and by `ProfileValidator`; they are technical and shown rarely.
