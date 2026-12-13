# Changelog
## [v2.2.1] - 2026-12-11
### What's Changed
- feat: i18n support
- ui: alignment and spaces 
- ui: smaller floating window
- fix: checksum error for upgrade

## [v2.2.0] - 2026-12-11
### What's Changed
- **Config storage:**
  - **Locations:** user settings now live in `%AppData%\ProxyManager`. Shipped defaults are in `config.default.json` and are replaced on each update.
  - **Safety:** versioned migrations, atomic writes and rolling backups. A corrupt file is quarantined, and the app starts from a backup or defaults instead of crashing.
  - **Upgrades:** unknown or newer fields are preserved, a snapshot is taken before an update, and three failed starts trigger safe mode.
- **Profiles:** each profile carries its own PAC URL and optional WinHTTP proxy and DNS. The hardcoded switch is gone. A new Profiles tab in Settings edits them, with a "Test PAC URL" button.
- **Proxy apply and DNS:** applying a profile reads the registry back to verify and rolls back on failure. DNS is restored to exactly what it was before, not a hardcoded address.
- **Stability:**
  - The elevation relaunch race is fixed.
  - Status follows registry changes made by other tools without polling, and the "Mixed" state now shows.
  - Long PAC URLs no longer crash the tray text.
  - The updater verifies the SHA-256 of the download, keeps `.old.exe`, and restarts the old version if the swap fails.
  - The token is DPAPI-protected, masked, never logged, and can be cleared.
- **UI:**
  - **Tray menu:** profiles are one click, plus Off.
  - **Floating bar:** no disk write on every click, off-screen recovery, DPI scaling, doesn't steal focus, double-click opens details.
  - **Settings:** apply-on-Save, and language switching is removed (English only).
- **Performance:** buffered logging, cached multi-size icons (about 1.1 MB down to 0.2 MB), and ReadyToRun plus compressed single-file builds.
- **Also removed:** a dead PowerShell script and helper, and the duplicate updater launch on "Check for updates".

### What's Changed
- feat: Profiles are fully data-driven (PAC URL, optional WinHTTP proxy, optional DNS). New Profiles tab in Settings; hand edits of config.json reload live
- feat: Config moved to `%AppData%\ProxyManager`, versioned (schema v2) with automatic migration, atomic writes, rolling backups, crash-loop safe mode
- feat: Tray menu lists profiles at the top level (one click to switch) plus Off
- feat: Status follows registry changes made by other tools (no polling); "Mixed" state now shown
- fix: DNS is restored to exactly what it was (DHCP or the previous static servers) instead of a hardcoded address
- fix: Unknown profile id no longer silently turns the proxy off
- fix: Elevation relaunch race that could leave the app not running
- fix: Floating bar: no disk write on every click, off-screen recovery, DPI scaling, focus-safe, double-click opens details
- fix: Updater verifies the SHA-256 of the download, keeps the previous exe as `.old.exe`, and restarts the old version if the swap fails
- fix: GitHub token is protected with DPAPI, masked in Settings, never logged, and can be cleared
- perf: Buffered log writer; cached multi-size icons (about 1.1 MB -> 0.2 MB); ReadyToRun + compressed single-file builds
- feat: Settings dialog rebuilt with a relaxed, resizable layout; new Profiles tab (English and Chinese)
- chore: removed dead PowerShell script

### Upgrade notes
- First start of 2.2 migrates an existing `config.json` next to the exe; the original is kept as `config.json.v1.bak`.
- **Revoke the GitHub token that shipped in earlier `config.json` files**; it was recoverable from the source.

## [v2.1.2] - 2026-12-03

### What's Changed
- fix: Lag when switching proxy by dbclk tray-icon
- fix: Font display for Chinese
- feat: Language switch in Settings — live update
- feat: Status sync + error popup on failed switch

## [v2.1.1] - 2026-12-03

### What's Changed
- fix: Lag when switching proxy by dbclk tray-icon
- fix: Font display for Chinese

## [v2.1.0] - 2026-03-01

### What's Changed

- milestone #1
- minor changes

## [v2.0.14] - 2026-02-23

### What's Changed

- fix: minor fixes
  

## [v2.0.13] - 2026-02-05

### What's Changed

- fix: Align Registry proxy settings with local config.json. Correct config if needed.
- fix: Thread-safe config file w/r.
- fix: Minimize popup windows during update process
- fix: Add popup dialog after updating completed.
- feat: Enable autoupdate functionality
- feat: Add bubble notification in case updates available.
- feat: Multi-lang support(en-US and zh-CN).
- feat: Unskip a skipped version.

## [v2.0.12] - 2026-02-01

### What's Changed

- fix: Downloads WebView2 in some cases when it exists.
- fix: Moved configuration option: AutoUpdate from App to Update section.
- feat: Provide detailed and well-formatted proxy details.

## [v2.0.11] - 2026-01-31

### What's Changed

- fix: Cleanup gateway,subnet info if dhcp enabled.

## [v2.0.10] - 2026-01-31

### What's Changed

- fix: Failed to set pac on Win11.

## [v2.0.9] - 2026-01-31

### What's Changed

- fix: Disabled shortcuts for GitHubToken field
- feat: Added settings option for autostart and autoupdate.

## [v2.0.8] - 2026-01-31

### What's Changed

- fix: Disabled shortcuts for GitHubToken field

## [v2.0.8] - 2026-01-29

### What's Changed

- fix: Settings could not be saved.
- fix: LastChecked and SkipVersion were editable
- fix: LastChecked datetime did not update in config.json

## [v2.0.7] - 2026-01-29

### What's Changed

- feat: Commandline for exit and checkupdate.
- fix: Settings could not be saved.
- fix: LastChecked and SkipVersion were editable
- fix: LastChecked datetime did not update in config.json

## [v2.0.6] - 2026-01-29

### What's Changed

- fix: Replaced AboutDialog, SettingsDialog with VS standard Designer UIs.

## [v2.0.5] - 2026-01-29

### What's Changed

- feat: Check WebView2 runtime environment and auto-install if needed.
- fix: GitHub workflow: exclude WebView2 runtime libraries from releases.

## [v2.0.4] - 2026-01-29

### What's Changed

- feat: Introduced WebView2 for displaying release notes.
- fix: Minor adjustments.

## [v2.0.3] - 2026-01-29

### What's Changed

- fix: Exit main app during update process instead of killing it.
- Chore: Moved `batrunner`/`powershellrunner` to `shared.utils` and renamed accordingly.

## [v2.0.2] - 2026-01-28

### What's Changed

- fix: Copy `CHANGELOG.md` to the installation location during update process.

## [v2.0.1] - 2026-01-28

### What's Changed

- feat: Add link to `CHANGELOG.md` in AboutDialog.
- fix: Copy `CHANGELOG.md` to the release target.

## [v2.0.0] - 2026-01-28

### What's Changed

- feat: Exit Main App from command line: `ProxyPacStatusApp.exe /exit`.
- feat: Unified all configuration info into `config.json`.
- feat: Logger framework supports custom log levels and output directions.
- feat: Encrypt GitHub token when storing.
- fix: Abnormal exit handling.
- fix: Miscellaneous other fixes.

## [v1.0.9] - 2026-01-27

### What's Changed

- feat: Remove PS1 script execution for Pac switch efficiency.
- fix: Disable auto status check/refresh (may re-enable later).
- fix: Code refactoring.

## [v1.0.8] - 2026-01-26

### What's Changed

- feat: Configuration supports both registry and JSON file.
- feat: Settings dialog collects all configurations.
- fix: Code refactoring.

## [v1.0.7] - 2026-01-25

### What's Changed

- feat: Replace "Enable/Disable Pac" with "Enable Proxy" toggle.

## [v1.0.6] - 2026-01-24

### What's Changed

- fix: Finalized local publish scripts.
- fix: Finalized icon sets and app icons.

## [v1.0.5] - 2026-01-24

### What's Changed

- fix: Simplify local build scripts.
- fix: Remove `pac_profiles.json` copy in workflow YAML.

## [v1.0.4] - 2026-01-23

### What's Changed

- fix: Remove PS1 build scripts.
- fix: Build everything via workflow.

## [v1.0.3] - 2026-01-23

### What's Changed

- fix: Simplify GitHub workflow and local build PS1 files.

## [v1.0.2] - 2026-01-23

### What's Changed

- feat: Enable ProxyPacUpdater self-upgrade.
- feat: Logger framework generates logs in installation location.
- fix: Random dialog location.

## [v1.0.1] - 2026-01-23

### What's Changed

- Rebase from v1.0.2 to v1.0.0.
- fix: Enable/Disable Pac not working.

## [v1.0.0] - 2026-01-23

### What's Changed

- feat: Initial release.
