# Architecture

## Goals

1. One product name and release train for macOS + Windows.
2. Native UI and system APIs per platform (no electron/Avalonia required for v1).
3. Shared **profile and settings contract** so behavior is predictable across OSes.
4. Three release artifacts from one tag: win-x64, win-arm64, macos-universal (each with a `.sha256`).

## Components

```
┌─────────────────────────────────────────────────────────┐
│                    ProxyManagerApp                       │
│  shared/schema  ·  docs  ·  CI/release                   │
├──────────────────────────┬──────────────────────────────┤
│ platforms/windows        │ platforms/macos              │
│ .NET 10 WinForms tray    │ SwiftUI MenuBarExtra         │
│ Registry + WinHTTP       │ networksetup + privileged XPC │
│ DPAPI token              │ Keychain token               │
│ Floating bar (optional)  │ DNS leak tab                 │
└──────────────────────────┴──────────────────────────────┘
```

## Profile model (shared)

See `shared/schema/profile-config.schema.json`.

- `Kind = pac` → Endpoint is a full PAC URL.
- `Kind = manual` → Endpoint is `host:port` (HTTP/HTTPS/SOCKS where the OS supports it).
- Optional `Dns` per profile (on macOS an empty DNS for a manual profile falls back to the proxy host, the legacy behavior).
- Bypass entries are hosts, wildcards or IPv4 CIDR blocks; Windows expands CIDR to WinINET wildcards when applying.
- Windows may additionally set `WinHttpProxy`.

## Config safety (target both platforms)

Ported from Windows ProxyManager v2.2:

- SchemaVersion + ordered migrators
- Atomic write + rolling backups
- Corrupt file quarantine
- Safe-mode after repeated failed starts
- Preserve unknown fields
- Secrets never logged; platform-native encryption at rest

## Update flow

Both platforms behave the same way:

1. Automatic checks run at most once a day (manual checks always run).
   `GET /repos/{owner}/{repo}/releases/latest` (token if private; pre-releases are never "latest").
2. Compare the release tag to the embedded version with the shared semver rules (`docs/VERSIONING.md`).
3. A version the user skipped is not announced again by automatic checks.
4. Pick the platform asset from `shared/release-contract.json`:
   - Windows: `ProxyManagerApp-win-{x64|arm64}.zip`
   - macOS: `ProxyManagerApp-macos-universal.app.zip`
5. Download `<asset>.sha256` first; refuse to continue without a valid hash, verify the archive against it.
6. Replace and relaunch (Windows: separate updater exe with rollback; macOS: staged `.app` swapped after quit).

The Windows updater and the macOS updater each hard-code the names from the contract;
`shared/scripts/check_release.py` fails CI when either drifts from the contract or from `release.yml`.

## Why not one binary?

System proxy APIs, elevation, tray/menu-bar UX, and packaging differ enough that two native shells are smaller and more reliable than a forced cross-platform UI for this class of utility.
