# Changelog
## [v0.0.13] - Unreleased
### Fixed
- External proxy UX (Windows and macOS):
  - **Save as profile** on both platforms (Windows previously lacked it).
  - Menu shows two lines under EXTERNAL: title (`EXTERNAL · AUTO|MANUAL`) and a
    short DNS hint (`Check DNS (not managed)`); full DNS warning + endpoint in
    the tooltip / help.
  - Tray / menu-bar uses the warn icon while an external proxy is live.

- DNS leak check is allowed while an **external** system proxy is active
  (manual / PAC / WPAD), on Windows and macOS. The test uses the system proxy
  path, which is the configuration under test.

- DNS leak Test URL control is a fixed catalog drop-down on Windows and macOS
  (no free-form / custom URL entry).
- External system proxy selection (Windows and macOS):

  - When the live system proxy (PAC / WPAD / manual) is not a saved profile in
    Settings → Proxies, the menu selects only the EXTERNAL row — not a saved
    profile from a previous session.
  - macOS no longer marks a matching profile on another network service as active
    while an external proxy is present.
  - DNS warning notification for external proxies is retained on both platforms.

### Changed
- macOS menu: remove **Toggle last profile** (and the related “enable last”
  shortcut when the proxy is off). Proxy apply failures already roll back to the
  previous proxy + DNS automatically and notify the user; no interactive
  recovery step is required. Windows apply failures use the same pattern
  (registry restore + notification, no modal prompt).

- Detect external PAC/automatic and manual proxies on Windows and macOS.
   - Do not classify a proxy as external when it matches a saved profile.
   - Windows also detects WPAD/automatic proxy discovery.
   - Tray/menu indicator uses concise labels such as EXTERNAL · AUTO,
     EXTERNAL · MANUAL, and EXTERNAL · AUTO + MANUAL. Endpoint details are
     shown as secondary text or a tooltip.

- Apply the profile DNS from Settings → Proxies on eligible active physical
   network interfaces when a proxy is explicitly applied (Windows and macOS).
   - Use the profile's configured DNS IP; on Windows, if unset, fall back to the
     manual proxy host when that host is an IP address.
   - Do not hardcode 127.0.0.1 (that broke verification on macOS and set the wrong
     DNS on Windows).
   - When no usable DNS IP is configured, leave system DNS unchanged.
   - DNS changes exclude loopback, tunnel, PPP, VPN, and recognized virtual adapters;
     existing proxy application still covers the active network services.
   - Preserve original DNS configuration before changing it so the existing
     disable/restore workflow can restore the prior settings.
   - macOS verification now matches the DNS that was actually applied, fixing
     "Proxy change verification failed; rolling back" when switching proxies.

- Windows Settings save behavior
   - Persist only changed settings/profile/bypass values.
   - Saving Settings no longer enables, disables, or reapplies the system proxy.
   - Proxy state changes remain explicit actions from the Proxies UI or menu.

- Windows registry snapshot now reads ProxyOverride correctly when rolling
   back a failed proxy change.
- External proxy DNS warning:
   - macOS and Windows notify once when an unmatched external PAC/WPAD or manual proxy is detected.
   - The notification tells the user to manually set DNS to the correct server IP to avoid DNS leaks or network issues.
   - External-proxy detection itself does not change DNS.
   - Existing DNS handling for explicit ProxyManagerApp proxy apply/disable actions is retained.
- Windows Settings > Updates:
   - Displays the installed application version.
   - Adds a manual Check for Updates action, using the repository/token currently entered in Settings.
   - Starts the existing updater when the user confirms an available update.
- Windows Settings > DNS Leak:
   - Aligns the tab layout with macOS Settings → DNS Leak:
     test URL, blacklist, Run / Cancel / Open in Browser, result banner, and
     an embedded WebView2 page for the interactive check.
   - Running the check loads the selected test URL in-tab and scrapes the page
     against the blacklist (same approach as the tray DNS leak dialog).
   - Open in Browser still opens the selected test site externally.
- Merged the earlier Windows Settings-save correction:
   - Saving Settings persists changed options only.
   - It does not apply, reapply, enable, or disable the system proxy.
   - Proxy changes remain explicit actions in the Proxies UI.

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
