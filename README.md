# ProxyManagerApp

**ProxyManagerApp** is a native system proxy and PAC profile manager for **macOS and Windows**. It provides a menu-bar or system-tray interface for switching proxy configurations, monitoring system proxy status, and checking DNS and WebRTC privacy.

The application supports both **Manual** (`host:port`) and **PAC** proxy profiles, optional DNS configuration, external proxy detection, automated privacy checks, and verified in-app updates.

## Features

### Proxy management

- Create, edit, rename, duplicate, reorder, validate, and delete proxy profiles.
- Support for:
  - **Manual proxy** — HTTP, HTTPS, and SOCKS endpoints using `host:port`.
  - **PAC proxy** — automatic proxy configuration using a PAC URL.
- Support profiles containing both PAC and Manual configurations, with the active mode selected explicitly.
- Switch profiles or disable the system proxy directly from the menu bar or system tray.
- Restore the previously active profile when enabling the proxy again.
- Configure bypass domains and network exclusions.
- Test PAC URLs and evaluate which proxy a URL would use through `FindProxyForURL`.
- Detect externally configured system proxies and distinguish them from profiles managed by ProxyManagerApp.
- Save detected external proxy configurations as application profiles.
- Check proxy reachability after applying a profile and report connectivity problems.

### DNS management and leak protection

- Configure optional DNS settings per proxy profile.
- Preserve original DNS configuration and restore it when proxy settings are disabled or an operation is rolled back.
- Apply DNS changes only when a proxy profile is explicitly activated.
- Handle eligible physical network interfaces while excluding virtual, VPN, and tunnel interfaces.
- Test DNS leaks using supported services, including:
  - BrowserLeaks
  - ipleak.net
  - dnscheck.tools
  - DNSLeakTest.com
  - dnsleaktest.org
  - DNSLeak.com
  - bash.ws
- Run interactive DNS leak checks and inspect the test results.
- Use API-backed test services for automated checks, with fallback to other supported services when necessary.
- Configure a DNS resolver blacklist to identify unwanted DNS resolvers.
- Schedule automatic DNS leak checks and run checks after proxy switches.
- Receive notifications when a check detects a leak or encounters an error.

### WebRTC privacy checks

- Test WebRTC exposure alongside DNS leak checks.
- View DNS and WebRTC results in the unified Privacy settings.
- Track the latest privacy status and check time.
- Access persistent privacy check history, including individual check results and details.

### Privacy history and status

- Keep persistent history for DNS Leak and WebRTC checks.
- Record check type, trigger source, timestamp, duration, summary, and detailed results.
- Filter history by check type, trigger source, result, and date range.
- Inspect individual historical records.
- Retain history with automatic expiration and pruning.
- Display consolidated privacy status alongside proxy status in the menu-bar/tray icon and floating window.
- Open Privacy settings directly from the privacy status indicator.

### Native desktop integration

- **macOS:** native menu-bar application with an optional floating status window.
- **Windows:** system-tray application with an optional floating status bar.
- Display proxy state using distinct Manual and PAC status indicators.
- Show detected external proxy information and current proxy details.
- Enable or disable the floating window and configure its always-on-top behavior.
- Start automatically at login.
- Use native system APIs and controls rather than a web-based desktop interface.

### Settings, diagnostics, and updates

- Persistent application settings with schema migration and compatibility handling.
- Atomic configuration writes, rolling backups, corruption recovery, and safe-mode safeguards.
- Configurable logging levels, including immediate log-level changes without restarting the application.
- Access application logs and configuration folders from the Support section.
- Check for updates manually or automatically.
- Configure the GitHub repository used for update checks.
- Display release notes and support skipping a specific version.
- Verify downloaded release packages using SHA-256 checksums before installation.
- Use a separate updater on Windows with rollback support.
- Support application deep links for proxy enable, disable, and toggle operations.

## Supported platforms

| Platform | Minimum version | Architectures |
|---|---|---|
| macOS | macOS 13 Ventura | Apple Silicon (arm64), Intel (x86_64) |
| Windows | Windows 10 | x64, arm64 |
| Windows | Windows 11 | x64, arm64 |

The macOS release is a universal application containing both arm64 and x86_64 binaries. Windows releases are self-contained and do not require a separately installed .NET runtime.

## Installation

Download the latest release from [GitHub Releases](https://github.com/sakura-osa/ProxyManagerApp/releases/latest).

| Platform | Architecture | Release package |
|---|---|---|
| macOS 13+ | Universal (arm64 + x86_64) | `ProxyManagerApp-macos-universal.app.zip` |
| Windows 10/11 | x64 | `ProxyManagerApp-win-x64.zip` |
| Windows 10/11 | arm64 | `ProxyManagerApp-win-arm64.zip` |

Release packages include SHA-256 checksum files. The built-in update mechanism verifies the downloaded package before installation.

### macOS setup

1. Download and extract `ProxyManagerApp-macos-universal.app.zip`.
2. Move `ProxyManagerApp.app` into `/Applications`.
3. Open the application.
4. Open **Settings → General → Privileged Helper**.
5. Select **Register Helper**.
6. If macOS requests approval, open **System Settings → General → Login Items & Extensions** and enable ProxyManagerApp under **Allow in the Background**.
7. Return to the application and verify that the helper status is **Registered and running**.

The privileged helper is required to apply system proxy and DNS changes without requesting administrator authorization on every switch.

See the [macOS guide](platforms/macos/README.md) for detailed installation, helper registration, configuration, and troubleshooting instructions.

### Windows setup

1. Download the appropriate Windows architecture package.
2. Extract the ZIP archive.
3. Run `ProxyManagerApp.exe`.
4. Approve administrator elevation when Windows requests it for system proxy or network configuration changes.

See the [Windows guide](platforms/windows/README.md) for configuration and troubleshooting instructions.

## Basic usage

### 1. Configure proxy profiles

Open **Settings → Proxies** to create or manage profiles.

- For a Manual profile, enter the proxy endpoint in `host:port` format.
- For a PAC profile, enter the complete PAC URL.
- Configure optional DNS and bypass domains as needed.

Profiles are shared between the settings interface and the menu-bar/system-tray interface.

### 2. Switch the system proxy

Select a profile from the macOS menu bar or Windows system tray.

Choose **Off** to disable the application-managed proxy and restore the original DNS configuration where applicable.

If another application or the operating system configures a proxy independently, ProxyManagerApp identifies it as an external proxy rather than incorrectly treating one of its saved profiles as active.

### 3. Check DNS and WebRTC privacy

Open **Settings → Privacy** to configure and run privacy checks.

You can run checks manually, configure automatic DNS leak checks, and review the latest results. Open **Privacy History** to inspect previous checks and their detailed results.

### 4. Manage updates

Open **Settings → General → Updates** or use **Check for Updates** from the application menu.

The updater checks GitHub Releases, displays available release notes, and verifies the package checksum before installation.

## Configuration and data storage

| Platform | Default location |
|---|---|
| macOS | `~/Library/Application Support/ProxyManagerApp/` |
| Windows | `%AppData%\ProxyManager\` |

On Windows, creating a `portable.flag` file beside the executable makes the application store its data alongside the program.

Configuration includes proxy profiles, application settings, bypass domains, and application state. Existing supported configurations are migrated when required, while source files are preserved during migration.

See [Configuration and upgrade compatibility](docs/MIGRATION.md) for details.

## Build from source

### Requirements

| Platform | Build requirements |
|---|---|
| Windows | Windows 10/11 and .NET 10 SDK |
| macOS | macOS 13+ and full Xcode (Command Line Tools alone are insufficient) |

### Windows

```powershell
cd platforms/windows

# Run shared configuration tests
dotnet run --project Shared.Tests -c Release

# Build the solution
dotnet build ProxyManager.sln -c Release

# Publish and deploy the application
.\build_app.ps1
```

The build script publishes the supported Windows architectures and deploys the current machine's build to `C:\Auto_Tasks`.

### macOS

```bash
cd platforms/macos
./build_app.sh
```

The build script creates a universal application for Apple Silicon and Intel, verifies both architectures, and installs it under `/Applications/ProxyManagerApp.app`.

The application version is resolved from the repository-root `VERSION` file, an exact Git tag, or the `APP_VERSION` environment variable.

Open the installed application:

```bash
open /Applications/ProxyManagerApp.app
```

Complete privileged helper registration before testing system proxy or DNS changes.

## Project structure

```text
ProxyManagerApp/
├── VERSION
├── CHANGELOG.md
├── docs/
│   ├── ARCHITECTURE.md
│   ├── DEVELOPER.md
│   ├── MIGRATION.md
│   ├── RELEASE.md
│   └── VERSIONING.md
├── shared/
│   ├── schema/
│   └── scripts/
├── platforms/
│   ├── macos/
│   └── windows/
└── .github/
    └── workflows/
```

The project uses native platform implementations with a shared configuration contract and release process:

- **macOS:** Swift and SwiftUI, native menu-bar integration, and a privileged helper for system configuration.
- **Windows:** .NET 10 and Windows Forms, native system-tray integration, Windows proxy APIs, and a dedicated updater.
- **Shared:** profile schema, versioning, release contract, and CI validation.

## Documentation

| Document | Description |
|---|---|
| [macOS guide](platforms/macos/README.md) | Installation, helper setup, proxy configuration, and macOS-specific behavior |
| [Windows guide](platforms/windows/README.md) | Installation, configuration, and Windows-specific behavior |
| [Architecture](docs/ARCHITECTURE.md) | Application architecture and shared profile model |
| [Developer guide](docs/DEVELOPER.md) | Development, testing, and build instructions |
| [Migration guide](docs/MIGRATION.md) | Configuration storage and upgrade compatibility |
| [Versioning](docs/VERSIONING.md) | Version management and release tags |
| [Release process](docs/RELEASE.md) | CI packaging and GitHub release procedure |
| [Changelog](CHANGELOG.md) | Version-by-version changes |

## License

MIT; see [LICENSE](LICENSE).
