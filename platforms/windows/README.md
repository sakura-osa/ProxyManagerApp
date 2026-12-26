# ProxyManagerApp for Windows

Tray app for switching the Windows system proxy between user-defined PAC and manual (`host:port`) profiles.
Part of the unified [ProxyManagerApp](../../README.md) product; the macOS counterpart lives in `../macos`.

## Features

- Tray icon with one-click profile switching and an explicit Off; optional floating status bar
- Status icons distinguish PAC and manual profiles for on, off, warning, and unknown states
- Manual and PAC profiles (a profile may carry both), validated before saving
- Per-profile optional DNS (restores the original DNS when switching off) and optional WinHTTP proxy
- Manual-only profiles ship by default next to the PAC ones; the tray menu groups them under "Automatic (PAC)" and "Manual"
- Detects an externally configured manual proxy on localhost, loopback, or this PC and shows it selected in the tray menu
- Bypass list with Reset to Defaults; CIDR entries such as `10.0.0.0/8` are expanded to the wildcard form Windows understands
- DNS leak test
- Start with Windows
- Updates from GitHub Releases: SHA-256 verified, semver-aware, skip-this-version, at most one automatic check a day,
  separate updater with rollback; changing the configured GitHub repository requires confirmation before saving
- Robust config: schema migrations, atomic writes, rolling backups, safe mode (see `DEVELOPER.md`)
- English and Simplified Chinese UI

## Requirements

- Windows 10 / 11 (x64 or arm64); the release builds are self-contained
- Administrator rights (the app elevates for proxy and `netsh` changes)

## Install

Download `ProxyManagerApp-win-x64.zip` (or `-win-arm64.zip`) from the latest GitHub Release, extract it and run
`ProxyManagerApp.exe`. The folder contains the app, a temporary `ProxyPacStatusApp.exe` compatibility copy for existing installations,
`ProxyPacUpdater.exe`, `config.default.json` and `CHANGELOG.md` (copied from the repository-root changelog).

## Build

```powershell
dotnet run --project Shared.Tests -c Release
dotnet build ProxyManager.sln -c Release
```

See [`DEVELOPER.md`](DEVELOPER.md) for publishing, configuration storage and troubleshooting, and
[`../../docs/RELEASE.md`](../../docs/RELEASE.md) for the release process.

## Configuration

**Settings > DNS Leak** mirrors the macOS layout: blacklist (comma-separated countries or regions that make the check
report a leak, default `cn, jp, china, japan`), **Test URL** drop-down (BrowserLeaks default, ipleak.net,
dnscheck.tools, DNSLeakTest.com, dnsleaktest.org, DNSLeak.com, bash.ws; list selection only), **Run** / **Cancel** /
**Open in Browser**, a result banner, and an embedded WebView2 of the selected test page. Run loads that page in-tab
and scrapes it against the blacklist. The tray **DNS Leak Check…** action still opens the dedicated interactive dialog.
API-backed sites (ipleak.net, dnscheck.tools, bash.ws) remain available for the tray quick path; lookups use the system
resolver, not the proxy. Values are stored as `DnsLeakBlacklist` and `DnsLeakTestUrl` under `App` in `config.json`,
which is hot reloaded.

`%AppData%\ProxyManager\config.json` holds settings and profiles; `state.json` holds window position and counters.
A `portable.flag` next to the exe keeps the data next to the program.
Use **About > Open config folder** to open the folder containing `config.json` and `state.json`.

## License

MIT, see the repository root `LICENSE`.
