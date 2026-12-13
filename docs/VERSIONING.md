# Versioning

**One product version** for Windows and macOS.

## Source of truth

| File / input | Role |
|--------------|------|
| **`VERSION`** (repo root) | Single-line semver: `MAJOR.MINOR.PATCH` or `MAJOR.MINOR.PATCH-prerelease` |
| **Git tag `vX.Y.Z`** | Release trigger; must equal `VERSION` |
| **`CHANGELOG.md`** | `## [vX.Y.Z]` section with at least one bullet; becomes the release notes |
| **`shared/release-contract.json`** | Asset names, repository and bundle id used by the updaters |

`python3 shared/scripts/check_release.py` enforces all of the above (CI runs it on every push and the release workflow runs it first).

## How each platform reads it

### Windows

`platforms/windows/Directory.Build.props` sets the version for every project under `platforms/windows`.

| Property | Value for `0.2.0-rc.1` |
|----------|------------------------|
| `Version`, `InformationalVersion` | `0.2.0-rc.1` |
| `FileVersion`, `AssemblyVersion` | `0.2.0.0` (numeric core + `.0`) |

CI passes only `/p:Version=<VERSION>`; the other properties are derived, so a pre-release tag no longer breaks the build.
Local builds read `../../VERSION` automatically.

### macOS

`platforms/macos/version.env.sh` resolves `APP_VERSION` (env var, then exact git tag, then `VERSION`, then `0.0.0`),
and `build_app.sh` rejects anything that is not valid semver.

| Info.plist key | Value for `0.2.0-rc.1` |
|----------------|------------------------|
| `CFBundleShortVersionString` | `0.2.0-rc.1` (compared by the in-app updater) |
| `CFBundleVersion` | `0.2.0` |

## Comparison rules (both updaters)

Windows `SemVer.cs` and macOS `SemVer` in `ReleaseSupport.swift` follow the same rules and the Windows tests run
`shared/fixtures/semver-cases.json`:

- leading `v` ignored, `+build` metadata ignored, missing parts count as 0
- a pre-release is older than its release (`0.1.4-rc.1 < 0.1.4`)
- pre-release identifiers compare numerically when numeric, otherwise lexically; numeric < alphanumeric

When you change a rule, change both implementations and add a case to the fixture.

## Bump and release

See `docs/RELEASE.md`.
