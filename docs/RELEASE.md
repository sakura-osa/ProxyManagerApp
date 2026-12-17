# Release process

## One version

`VERSION` is the single source of truth (`MAJOR.MINOR.PATCH`, optionally `-prerelease`, for example `0.2.0-rc.1`).

- Windows reads it through `platforms/windows/Directory.Build.props`. File and assembly versions use the numeric
  core only; the full text, including any pre-release suffix, is the informational version.
- macOS reads it through `platforms/macos/version.env.sh`. `CFBundleShortVersionString` is the full version
  (the in-app updater compares it); `CFBundleVersion` is the numeric core.
- A tag `vX.Y.Z` must equal `VERSION`. The release workflow fails otherwise.

## Flow

```bash
./shared/scripts/bump-version.sh 0.1.5        # writes VERSION, adds a CHANGELOG.md skeleton
# replace the placeholder bullet in CHANGELOG.md with real notes
git add VERSION CHANGELOG.md && git commit -m "Release v0.1.5"
./shared/scripts/release.sh                   # dry run: runs every check, changes nothing
./shared/scripts/release.sh --tag --push      # creates tag v0.1.5 and pushes it
```

`release.sh` refuses to continue when the tree is dirty, the tag already exists, the CHANGELOG section is empty,
or the updater asset names drift from `shared/release-contract.json`.

## What the workflow does

`.github/workflows/release.yml` runs on `v*` tags (and manually, build-only):

| Job | What it does |
|-----|--------------|
| `prepare` | Runs `shared/scripts/check_release.py --tag <tag>` (VERSION, CHANGELOG notes, asset contract, no merge markers) |
| `windows` (x64, arm64) | Runs the logic tests, publishes app and updater, checks that the exe `FileVersion` matches the release, zips a flat package |
| `macos` | Builds the universal app, checks version, bundle id and both architectures, zips with `ditto` |
| `publish` (tags only) | Requires all three assets, writes `<asset>.sha256` and `checksums.txt`, uses the CHANGELOG section as the body, marks `-pre` tags as pre-release |

A manual run (`workflow_dispatch`) builds and uploads the artifacts but never publishes.

## Assets

| Asset | Consumed by |
|-------|-------------|
| `ProxyManagerApp-win-x64.zip`, `ProxyManagerApp-win-arm64.zip` | Windows updater (picks by OS architecture) |
| `ProxyManagerApp-macos-universal.app.zip` | macOS updater |
| `<asset>.sha256` | Both updaters (hash is mandatory) |
| `checksums.txt` | Manual verification |

Pre-releases (`vX.Y.Z-rc.1`) are published as GitHub pre-releases, which `releases/latest` never returns, so
they are not offered to regular users.

## Local smoke

**Windows**

```powershell
cd platforms/windows
dotnet run --project Shared.Tests -c Release
dotnet build ProxyManager.sln -c Release
```

**macOS**

```bash
cd platforms/macos
./build_app.sh
lipo -archs ProxyManagerApp.app/Contents/MacOS/ProxyManagerApp    # must list arm64 and x86_64
```

**Anywhere**

```bash
python3 shared/scripts/check_release.py            # hygiene + contract
python3 shared/scripts/check_release.py --release  # additionally requires CHANGELOG notes for VERSION
```
