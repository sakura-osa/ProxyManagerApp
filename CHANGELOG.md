# Changelog

## [v0.0.5] - 2026-12-16
### Changed
- Tray/floating menu order on both platforms: proxy selection, tools (details, DNS leak test), view options (floating window, always on top), updates, Settings / About, then Exit. On Windows, About moved from the top to next to Settings.
- The quick DNS leak check now lists the DNS resolvers the selected site actually saw (ipleak.net, dnscheck.tools or bash.ws; other sites fall back to bash.ws) instead of looking up the exit IP, and matches the blacklist against each resolver's country and network owner. Short blacklist terms such as `cn` now match whole words only.

### Removed
- macOS: "Refresh status" menu item. The menu already refreshes the status every time it opens and after every action; the refresh buttons in the main window remain.

### Added
- DNS leak test site drop-down on both platforms: BrowserLeaks, ipleak.net, dnscheck.tools, DNSLeakTest.com, dnsleaktest.org, DNSLeak.com and bash.ws, or a custom URL. The selected page is used by the interactive test (and by the in-app page on macOS).

### Fixed
- Windows: manual (non-PAC) proxy can now be selected from the tray/floating menu. A profile that has both a PAC URL and a manual proxy is listed in both sections and applies the chosen mode (the choice is remembered).


## [v0.0.4] - 2026-12-15

### Added
- Japanese translation.


## [v0.0.3] - 2026-12-14

## [v0.0.2] - 2026-12-14

### Added
### Fixed
- fix: macOS: app crashed at launch after the custom icons were added.

## [v0.0.1] - 2026-12-13
### Added
- Initial checkins.
