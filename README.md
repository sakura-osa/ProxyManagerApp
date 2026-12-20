# ProxyManagerApp

ProxyManagerApp is a native proxy and PAC profile manager for **macOS** and **Windows**. It switches system proxy
settings from the macOS menu bar or Windows tray, with platform-native controls and update installers.

## Features

- Create, edit, validate, and switch between **Manual** (`host:port`) and **PAC** profiles
- Optional per-profile DNS, with the original DNS settings restored when proxy settings are disabled
- Configurable bypass domains and live system proxy status
- DNS leak checks; PAC URL testing in the profile editor
- macOS menu-bar app with an optional floating status window; Windows tray app with an optional floating status bar
- In-app updates from GitHub Releases with SHA-256 verification, release notes, and skip-version support
- Persistent settings with migration, atomic writes, backups, and recovery safeguards

## macOS

Supports macOS 13 or later on Apple Silicon and Intel (universal build). A privileged helper applies proxy and DNS
changes without asking for an administrator password on every switch. Register it once in **Settings → General**;
if macOS requires approval, enable **ProxyManagerApp** under **System Settings → General → Login Items & Extensions →
Allow in the Background**. Keep the app in the root-owned `/Applications` folder. Proxy changes run asynchronously
and are verified before the app reports success.

See the [macOS guide](platforms/macos/README.md) for installation, helper setup, and configuration.

## Windows

Supports Windows 10 and 11 on x64 and arm64. Windows may request administrator approval when applying system proxy
or network settings.

See the [Windows guide](platforms/windows/README.md) for installation and configuration.

## Install

Download the latest release from [GitHub Releases](https://github.com/sakura-osa/ProxyManagerApp/releases/latest):

| Platform | Architecture | Release asset |
|----------|--------------|---------------|
| macOS 13+ | arm64 + x86_64 (universal) | `ProxyManagerApp-macos-universal.app.zip` |
| Windows 10/11 | x64 | `ProxyManagerApp-win-x64.zip` |
| Windows 10/11 | arm64 | `ProxyManagerApp-win-arm64.zip` |

Release archives include SHA-256 checksum files. The built-in updaters verify the checksum before installing.

## Build from source

### Windows

Requires the .NET 10 SDK:

```powershell
cd platforms/windows
dotnet run --project Shared.Tests -c Release
dotnet build ProxyManager.sln -c Release
.\build_app.ps1
```

`build_app.ps1` publishes both Windows architectures and deploys the current machine's build to `C:\Auto_Tasks`.
It requests administrator access for deployment and starts the app when finished.

### macOS

Requires full Xcode (Command Line Tools alone are not sufficient):

```bash
cd platforms/macos
./build_app.sh
```

The app version is read from the repository-root `VERSION` file. The build is created at
`platforms/macos/ProxyManagerApp.app`. Opening this build directly is suitable for UI testing, but **the privileged
helper cannot be registered from the build directory**: it requires the app bundle, its executable, and helper to be
root-owned directly under `/Applications`.

To install and register the helper, copy the built app to `/Applications`, set its ownership, then open that installed
copy:

```bash
sudo ditto ProxyManagerApp.app /Applications/ProxyManagerApp.app
sudo chown -R root:wheel /Applications/ProxyManagerApp.app
open /Applications/ProxyManagerApp.app
```

In the app, open **Settings → General → Privileged Helper** and choose **Register Helper**. If macOS requests approval,
the app opens **System Settings → General → Login Items & Extensions**; enable **ProxyManagerApp** under
**Allow in the Background**, then return to the app. The helper status should show **Registered and running**.

## Project resources

- [Developer guide](docs/DEVELOPER.md)
- [Architecture](docs/ARCHITECTURE.md)
- [Configuration and upgrade compatibility](docs/MIGRATION.md)
- [Release process](docs/RELEASE.md)
- [Changelog](CHANGELOG.md)

## License

MIT; see [LICENSE](LICENSE).
