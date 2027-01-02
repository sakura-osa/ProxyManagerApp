# Changelog

## [v0.0.19] - 2027-01-02

### Added
- quickfix: remove focusable processing code


## [v0.0.18] - 2027-01-02

### Added
- Added keyboard navigation support for window platform Settings, allowing Tab / Shift+Tab navigation between controls and automatically moving focus into the selected tab's content.
- Added immediate cancellation of in-flight DNS leak network operations, including active HTTP sessions and WebSocket connections.

### Changed
- Improved DNS leak detection reliability:
  - Use fresh network sessions to follow the current system proxy configuration.
  - Route DNS test lookups through the active system proxy to better match browser traffic.
  - Improve handling of incomplete DNS test results and network timeouts.
  - Retry incomplete checks after proxy switches using failure-driven exponential backoff.
  - Ensure checks target the latest proxy state when multiple proxy switches occur.
- Improved DNS leak diagnostics with more detailed network error information and execution logging.
- Improved Windows dialog ownership, activation, and foreground behavior across application dialogs.
- Refined Windows proxy profile editing, Settings interactions, and tray/floating-window integration.

### Fixed
- Prevented cancelled or superseded DNS leak checks from continuing unnecessary network operations or reporting stale results.
- Improved DNS leak check cancellation and cleanup of network resources.
- Fixed window focus and activation issues affecting macOS Settings and Windows dialogs.
- Improved synchronization of proxy and privacy status across tray and floating-window interfaces.


## [v0.0.17] - 2027-01-01

### Added
- Windows proxy profiles can enable PAC and Manual modes independently; the profile-level switch controls whether either mode appears in tray and floating menus.

### Changed
- Refined floating-menu item customization on macOS and Windows with clearer selection summaries and live checklist state.
- Improved the macOS proxy-profile DNS editor layout and kept “Use proxy host as DNS” synchronized with edits to the DNS address.
- Open macOS Settings directly on the requested tab, including on first window presentation, and improve visibility of Privacy help text.
- Clarified DNS Leak and WebRTC test labels and optional DNS guidance across supported localizations.

### Fixed
- Prevent Windows floating-menu checklist state from flickering or becoming stale while selections are changed; avoid dropdown re-entrancy and disposal errors.
- Keep macOS profile DNS-option state consistent when the proxy endpoint or DNS address changes.

## [v0.0.16] - 2026-12-30

### Added
- **Build-time localization validation** via `shared/scripts/check_i18n.py` for Windows (.resx) and macOS (Swift L10n). Builds fail on missing keys, empty values, duplicates, and placeholder mismatches.
- Localization validation and automated `Shared.Tests` execution integrated into macOS (`build_app.sh`) and Windows (`build_app.ps1`) build scripts. Skip tests with `SKIP_TESTS=1` / `-SkipTests`.
- **Remote privacy notifications** for abnormal DNS Leak and WebRTC results via **Bark** and **Telegram** (macOS + Windows). Independent provider delivery, secure credential storage (Keychain / DPAPI), bounded retry, and test-notification support in Settings.
- **macOS privileged helper identity verification**: helper build identity is embedded and reported over XPC; re-registration is driven by identity mismatch rather than app version; privileged proxy operations resume only after a verified match.

### Changed
- Privileged helper lifecycle states: unknown / verified / mismatch / registering / approvalRequired / verificationFailed / unavailable.
- Privacy abnormal-result flow dispatches to remote providers after history recording without blocking checks or UI.
- DNS leak quick checks prefer **proxy-compatible** backends (bash.ws, dnscheck.tools) when a system proxy is active, so lookups follow the live proxy/PAC path instead of system DNS.
- ipleak.net is limited to the direct (no-proxy) path and is omitted from the fallback order while a system proxy is active, matching macOS behavior and avoiding false leak reports from local resolvers.
- CI and Release workflows default to **version tags (`v*`)** and **manual `workflow_dispatch`** only; branch and PR triggers are commented out for optional local re-enable.
- Privacy notification settings strings added across English, Simplified Chinese, Traditional Chinese, and Japanese.

### Fixed
- Stale privileged helper after UI-only upgrades no longer forced to re-register; helper binary changes still trigger identity-based re-registration.
- Concurrent or overlapping DNS leak checks no longer race or report conflicting results (Windows and macOS).
- Windows tray and floating-window context menus open and dismiss more reliably (NotifyIcon HWND foreground ownership and internal ShowInTaskbar positioning).
- `Shared.Tests` compiles `Shared.Notifications` so `AppSettings` remote-notification call sites type-check in the cross-platform test harness.

## [v0.0.15] - 2026-12-29

### Added
- Added configurable **Floating Window context menus** on macOS and Windows, allowing users to select which tray menu items appear while preserving the original menu order.
- Added hierarchical **Proxy Profiles** menus, grouping Automatic (PAC) and Manual profiles into separate submenus, with active-profile indicators.
- Added a **Run Again** action to the DNS Leak check result dialog on Windows and macOS.
- Added a refresh action to the Privacy Check History window.
- Added feedback for update-check actions to indicate progress and prevent repeated submissions.

### Changed
- Unified macOS tray and floating-window menu construction through a shared menu model and action-handling implementation, keeping profile selection, status indicators, and menu behavior consistent.
- Improved Windows floating-window context menus to follow the tray menu structure and respect user-configured menu visibility.
- Improved automatic DNS leak checks after proxy switches:
  - Wait for the system resolver to become available before testing.
  - Retry incomplete checks with failure-driven exponential backoff.
  - Cancel outdated checks when a newer proxy switch occurs.
  - Apply cooldown protection to avoid unnecessary repeated checks.
- Improved DNS Leak check dialog usability and result handling, including rerunning checks after completion.
- Refined proxy profile submenu presentation, including right-aligned active-profile checkmarks on macOS.
- Simplified repository configuration in macOS Settings by removing the redundant Apply action.
- Updated menu, DNS Leak, Privacy History, and update-related localization across English, Simplified Chinese, Traditional Chinese, and Japanese.

### Fixed
- Fixed Windows floating-window right-click handling so the context menu opens reliably without activating the floating window.
- Fixed Windows floating-menu proxy status captions losing their intended smaller font and styling after menu-wide font initialization.
- Improved Privacy History refresh and synchronization behavior.
- Prevented repeated update-check actions during the cooldown period.


## [v0.0.14] - 2026-12-27

### Added
- Added **Privacy Check History** on macOS and Windows, recording DNS Leak and WebRTC check results, including check type, trigger source, timestamp, duration, summary, and detailed results.
- Added a dedicated Privacy History window, supporting filtering by check type, source, result, and date range, with individual record details.
- Added configurable privacy history retention, defaulting to 90 days.
- Added consolidated privacy status indicators to tray/menu-bar icons and floating windows, showing the latest check result with status details available through tooltips.
- Added direct access to Privacy settings from tray and floating-window status indicators.
- Added privacy status information as a primary tray/menu item, providing quick access to the latest DNS and WebRTC results.

### Changed
- Integrated manual, scheduled, and proxy-switch-triggered DNS checks into the shared privacy history system.
- Improved DNS check reliability by automatically falling back to other supported API-based test services when the selected service is unavailable, while preserving the preferred test order.
- Improved privacy result handling: recent WebRTC results can be corrected in place instead of creating duplicate history entries.
- Improved DNS check reporting by preserving detailed results and providing notifications for detected leaks and check failures.
- Unified privacy status icon presentation across macOS and Windows, combining proxy status and privacy results into a single composite icon.
- Improved floating-window interactions to provide direct access to privacy status and settings.
- Improved scheduled DNS check continuity by restoring the previous check timestamp after application restarts.
- Updated privacy-related UI strings and localization across English, Simplified Chinese, Traditional Chinese, and Japanese.

### Fixed
- Prevented duplicate WebRTC result submissions caused by repeated clicks.
- Prevented overlapping privacy status icons and improved their visual consistency across platforms.
- Moved the Privacy status entry out of the Proxy Details submenu for more direct access.
- Fixed Windows About dialog behavior to reuse an existing window instead of opening duplicate instances.
- Improved privacy history synchronization with tray icons, floating windows, and status indicators.


## [v0.0.13] - 2026-12-26

### Added
- WebRTC leak testing is included in the Privacy settings, consolidating DNS and WebRTC leak protection into one testing experience.
- Windows Settings now includes dedicated **Updates** and **DNS Leak** sections, bringing feature parity closer to macOS.
- DNS leak protection supports scheduled background checks and automatic checks after proxy switches on both platforms.
- DNS leak check status records the last check time, result, and trigger source.
- External system proxies are more clearly identified on both platforms, with improved status indicators and an option to save them as profiles.

### Changed
- DNS leak checks can run through an active external proxy, and the test-site selector now uses a fixed list of supported services.
- DNS configuration is applied only when a proxy profile is explicitly activated. Eligible active physical network interfaces are handled while virtual, VPN, and tunnel interfaces are excluded.
- Original DNS configurations are backed up and restored when proxy settings are disabled or changes are rolled back.
- Saving Settings now persists changed preferences without implicitly enabling, disabling, or reapplying the system proxy.
- Proxy and DNS failure handling is more consistent, including automatic rollback, state verification, and clearer notifications.
- Improved Windows Settings organization and updated localization across supported languages.

### Fixed
- Corrected external-proxy selection so an unrelated saved profile is not shown as active.
- Improved DNS state verification and restoration during proxy changes.
- Fixed Windows proxy rollback handling and related settings behavior.



## [v0.0.12] - 2026-12-23

### Added
- Detect externally configured manual proxies on `localhost`, loopback addresses, or this Mac’s IP, and show the active endpoint as a selected, read-only menu entry.
- Check and confirm repository change in Settings.
- Settings → General → **Log level** (Debug / Info / Warning / Error / Off) on macOS and Windows; applied immediately without restart.
- Settings → General → **Support** section (last on the tab):
  - Open log file
  - Open config folder
- macOS `AppLog`: DEBUG level, minimum-level filtering, and hot level changes.
- Windows updater: structured INFO/DEBUG logs for update check, download size, SHA-256 verification, extract, and install/replace stages.
- **Opt-in DNS** on macOS: empty DNS leaves system DNS unchanged; optional “Use proxy host as DNS”.
- **Rollback** of proxy and DNS when macOS apply verification fails.
- **External proxy** menu row for any system proxy not owned by the app (PAC or manual), with **Save as profile** and a one-shot notification.
- **Reachability** check after a successful apply (TCP for manual, fetch for PAC); warn icon / notification when unreachable (macOS and Windows).
- Deep links: `proxymanager://enable/<id>`, `//disable`, `//toggle` (macOS URL scheme; Windows HKCU protocol).
- PAC **“What would this URL use?”** (read-only `FindProxyForURL` evaluation) in the proxy editor (macOS JavaScriptCore; Windows Jint).
- Proxy list **Duplicate**, **Up**, **Down** on both platforms.
- Privileged helper: PAC URLs limited to `http`/`https`, or `file://` under Application Support `ProxyManagerApp` (tests included).

### Changed
- Optimized/Unified icons
- macOS menu-bar icons: Manual status icons are circular (aligned with PAC).
  - Manual on: circle + **M**
  - PAC on: circle + **A** (replaces the filled centre)
- About window: only **Release notes** remains; log and config folder actions moved to Settings → Support.
- Windows update flow: temporary debug messages replaced with clearer, professional log lines; quiet-mode check wording corrected.
- Deleting the **active** proxy turns the system proxy off (macOS immediately; Windows when Settings are saved).
- Success path no longer posts a user notification on macOS; failures still notify. Menu bar / floating UI still update on success.
- Windows `Normalize()` / `IsPac` respect stored **Kind** so a manual proxy is not forced to PAC when `PacUrl` is also present.
- UI terminology unified to **Proxy / Proxies** (Windows tab and dialogs; macOS help text).
- macOS menu-bar Manual/PAC “on” glyphs use circular **M** / **A** status icons (when icon assets are present).
- Docs (`FEATURE_MERGE.md`, `DEVELOPER.md`) aligned with the v0.0.12 line.

### Fixed
- Windows automatic update check no longer emits noisy temporary debug markers; failures to start the updater are reported at WARN.
- Windows About helpers for open log / open config are `public static` for Settings → Support.

## [v0.0.11] - 2026-12-21

### Changed
- Tray / menu-bar icons are status-only on both platforms. Per-profile icon folders and the code that selected them were removed.
- macOS status icons are monochrome template images so the menu bar tints them like other system items; status is differentiated by glyph shape.
- Profile `icon` / `Icon` fields are deprecated and ignored. Existing config still loads; new seeds no longer write the field.
- macOS: default tray icon size is 20 px (`IconStore.defaultTrayPointSize`); assets include `_20`, `_18`, and 32 px variants.
- Manual proxy “on” uses a distinct glyph (`man_on`) from PAC (`pac_on`) on both platforms.

## [v0.0.10] - 2026-12-20

### Changed
- macOS: the Start at Login toggle now reflects the app’s login-item registration independently of privileged-helper approval.
- macOS: `build_app.sh` now installs the app to `/Applications/ProxyManagerApp.app` and applies `root:wheel` ownership. CI and release builds skip installation.
- Updated macOS setup and developer documentation.

### Fixed
- macOS: stale helper setup errors and guidance now clear when registration or approval succeeds.
- macOS: the Settings window no longer ends up behind other windows after closing the System Settings approval window.

## [v0.0.9] - 2026-12-20

### Added
- macOS: a privileged helper that applies proxy and DNS changes without prompting for an administrator password on every switch.
- macOS Settings: helper registration status and guidance for allowing the helper to run in the background.

### Changed
- macOS proxy changes now run asynchronously, show progress, and verify the resulting network settings before reporting success.
- Helper registration now explains the `/Applications` installation and ownership requirements and how to approve the helper in System Settings.

### Fixed
- macOS: corrected proxy command argument arrays that prevented the release build from compiling.
- macOS: unregistered helpers are now reported as not registered, with a working registration path; improved guidance for registration permission errors.

## [v0.0.8] - 2026-12-18

### Added
- macOS: confirmation before deleting a proxy profile.

### Changed
- macOS: replaced the separate proxy-unset actions with one Enable Proxy / Disable Proxy button. Enabling applies the selected profile, or the last-used profile when none is selected.
- macOS: removed the app/version, current-proxy, and refresh header from Settings.
- macOS: right-aligned Settings and About action buttons, with inline labels and status text left-aligned.
- win: layout change for About

## [v0.0.7] - 2026-12-18

### Added
- About dialogs: direct link to open the config folder (Windows and macOS)…
- Windows: profile editing moved into a dedicated Profile Edit dialog…
- Windows: `ProfileValidator.GetManualProxyDefaults`…

### Changed
- Windows Settings UI: Network settings extracted into their own tab…
- Proxy off / enable wording refreshed…
- Windows build scripts reorganized…

### Fixed
- macOS: Start at login now shows registration errors and required approval beside the setting.
- macOS: DNS Leak Check dialog layout
- macOS: dialogs and tray/menu-bar no longer fight for focus
- macOS: PAC can be tested from proxy settings
- Minor string and layout polish…

## [v0.0.6] - 2026-12-17

### Added
- About dialogs on Windows and macOS now provide direct links to the app logs and configuration file. macOS writes persistent, rotating log files.
- macOS tray and floating-window update checks now offer an Install Update action when a verified release package is available.

### Changed
- Renamed the Windows and macOS application products to **ProxyManagerApp**. Windows releases retain a temporary `ProxyPacStatusApp.exe` compatibility launcher for existing installations.
- Refreshed both About dialogs with a more conventional layout; the macOS update status and check action are presented together.
- Reorganized macOS DNS Leak settings into distinct test-settings, results/actions, and test-page sections.
- Grouped PAC and manual proxy profiles consistently in tray and floating-window menus, and shortened the automatic-update menu label.
- Renamed the macOS SwiftPM target, source directory, and app entry point to ProxyManagerApp; legacy names remain only for migration and update compatibility.

## [v0.0.5] - 2026-12-16

### Added
- DNS leak test site drop-down on both platforms: BrowserLeaks, ipleak.net, dnscheck.tools, DNSLeakTest.com, dnsleaktest.org, DNSLeak.com and bash.ws, or a custom URL. The selected page is used by the interactive test (and by the in-app page on macOS).
- GitHub PAT field is shown or hidden dynamically on both platforms according to whether the configured repository is private or public (probed via the GitHub API).

### Changed
- Tray/floating menu order on both platforms: proxy selection, tools (details, DNS leak test), view options (floating window, always on top), updates, Settings / About, then Exit. On Windows, About moved from the top to next to Settings.
- The quick DNS leak check now lists the DNS resolvers the selected site actually saw (ipleak.net, dnscheck.tools or bash.ws; other sites fall back to bash.ws) instead of looking up the exit IP, and matches the blacklist against each resolver's country and network owner. Short blacklist terms such as `cn` now match whole words only.
- The quick DNS leak check tries the other API-backed sites when the selected one fails or takes longer than 15 s, and can be cancelled: a Cancel button on the progress window (Windows) and in the check window (macOS).
- macOS settings header shows the app version next to the name, e.g. ProxyManagerApp(v0.0.5).

### Fixed
- macOS: the DNS Leak tab no longer waits forever for a test page that never finishes loading; it has a Cancel button and gives up after 45 s.
- Windows: build error for `RegionInfo` (missing `System.Globalization` using).
- Windows: selecting a manual proxy from the tray/floating menu now actually applies it.
  - The chosen mode is passed through to `ApplyProfile` so a dual PAC+manual profile no longer falls back to PAC.
  - WinINet per-connection options use ANSI (LPSTR) strings as required by the API; Unicode pointers were clearing `ProxyServer` while still disabling PAC (empty manual in Settings).
  - Registry is written **after** WinINet so Settings → Proxy always gets `ProxyEnable=1` and `ProxyServer=host:port`.
  - Dual PAC+manual profiles are labeled `[PAC]` / `[Manual]` in the tray menu (same id, different mode — not a name conflict).
  - Menu checkmark tracks the live mode after apply.

### Removed
- macOS: "Refresh status" menu item. The menu already refreshes the status every time it opens and after every action; the refresh buttons in the main window remain.

## [v0.0.4] - 2026-12-15

### Added
- Japanese translation.


## [v0.0.3] - 2026-12-14

### Added
- macOS: added a floating window option to the tray menu, which shows the current proxy

## [v0.0.2] - 2026-12-14

### Fixed
- fix: macOS: app crashed at launch after the custom icons were added.

## [v0.0.1] - 2026-12-13

### Added
- Initial checkins.
