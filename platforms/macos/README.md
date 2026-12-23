# ProxyManagerApp for macOS

Native macOS 13+ menu-bar app for managing system proxy settings. Part of the unified
[ProxyManagerApp](../../README.md) product; the Windows counterpart lives in `../windows`.

- Universal app supporting Apple Silicon (arm64) and Intel (x86_64)
- User-defined Manual and PAC proxy profiles (add, edit, rename, delete), validated before they are saved or applied
- Includes Mixed, Hosted, Hosted Mac, Paid, and TUN starter profiles
- Settings and menu-bar UI use the same profile collection
- Optional per-profile DNS server; no behavior depends on profile names or PAC filenames
- Bypass domain editor (saved between launches), live status, DNS leak test, and language settings
- Status icon in the menu bar that follows the proxy state, like the Windows tray icon (see Icons)
- Detects an externally configured manual proxy on localhost or this Mac and shows it selected in the menu
- Start at login
- GitHub Releases updates: SHA-256 verified, skip-this-version, release notes, one-time notification

## Requirements

- macOS 13 Ventura or later
- Full **Xcode** (not only Command Line Tools) to build

```bash
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

## Build

```bash
./build_app.sh
open /Applications/ProxyManagerApp.app
```

The version comes from the repository root `VERSION` file (or an exact git tag, or the `APP_VERSION` environment variable).
The script builds separate arm64 and x86_64 release binaries, combines them with `lipo`, verifies both architectures,
then prompts for administrator authorization to install the app in `/Applications` and apply `root:wheel` ownership.
The build output remains at `ProxyManagerApp.app`; open the installed copy for helper registration.

```bash
lipo -archs ProxyManagerApp.app/Contents/MacOS/ProxyManagerApp    # must list arm64 and x86_64
```

**About > Show Logs** opens the persistent app log at `~/Library/Logs/ProxyManagerApp.log` (rotated at 5 MiB,
with three archives). Entries are also mirrored to macOS Unified Logging.
**About > Open Config Folder** opens `~/Library/Application Support/ProxyManagerApp/`.
Proxy profiles and their active endpoints are stored in `profiles.json`; `config.json` contains legacy defaults
used only when the built-in profile list is first created.

If Gatekeeper blocks the ad-hoc signature:

```bash
xattr -cr /Applications/ProxyManagerApp.app
open /Applications/ProxyManagerApp.app
```

## Floating status window

Optional pill like the Windows floating bar: status icon and profile name on a capsule coloured by state (green on, amber PAC + manual,
red off, gray unknown). Drag it anywhere (the position is remembered), right-click for the profile menu, double-click to turn the proxy
off or back on. Enable it with **Show Floating Window** in the menu or in Settings > General; **Always On Top** keeps it above other
windows. It is off by default.

## Menu bar

The menu mirrors the Windows tray menu: profiles (PAC, then Manual), a detected local system manual proxy when present,
**Off**, **Proxy Details…**, **DNS Leak Check…**,
**Show Floating Window**, **Always on Top**, **Check for Updates…**, **Auto Check Updates**, **Settings…**, About and Quit.
The status refreshes whenever the menu opens, so there is no separate refresh item. While the proxy is off, **Turn On "<profile>"**
re-enables the profile applied last (the Windows double-click toggle).

DNS: before a profile changes DNS for the first time, the original servers (or "automatic") are recorded; **Off** restores
exactly that. Register and approve the privileged helper in General before changing proxy or DNS settings.
Switching a profile runs in the background. The app verifies the resulting system proxy settings before confirming success;
if the applied state does not match, it reports an error and refreshes the Status view.

## Icons

The menu-bar icon reflects **proxy status** (same rules as the Windows tray icon). Artwork is monochrome
template images so the system can tint them like other menu-bar items. PAC and manual “on” use different
glyphs so you can tell which kind is active.

| Proxy state | Artwork |
|-------------|---------|
| PAC only | `pac_on` (ring + filled centre) |
| Manual only | `man_on` (rounded square + bars) |
| Off | `pac_off` or `man_off` for a manual profile |
| PAC and manual both on | `pac_warn` or `man_warn` for a manual profile |
| State unreadable (no active network) | `pac_unknown` or `man_unknown` for a manual profile |

Default tray size is **20 px** (`IconStore.defaultTrayPointSize`). Each stem ships `_20.png`, `_18.png`, and a
32 px base (`stem.png`). Change `defaultTrayPointSize` in code to prefer another size. Images are template
masks (`isTemplate = true`). If artwork cannot be loaded the app falls back to an SF Symbol template and logs
one line (`IconStore: ...`) instead of failing.

Icons live in `ProxyManagerApp/Resources` (`icons/pac_*.png`, `icons/man_*.png`, `AppIcon.icns`). Manual-profile warning
and unknown states use `man_warn` and `man_unknown`; PAC uses `pac_warn` and `pac_unknown`.
`build_app.sh`
copies them and the repository-root `CHANGELOG.md` to `ProxyManagerApp.app/Contents/Resources`, verifies
required resources, and fails the build if one is missing. About > Release Notes opens this bundled copy.

**Do not declare SwiftPM `resources:` in `Package.swift` and do not use `Bundle.module`.** SwiftPM's generated accessor
calls `fatalError` at launch when its resource bundle is not found, and a hand-assembled `.app` never contains it.
`shared/scripts/check_release.py` and `build_app.sh` both reject this. With `swift run` (no `.app`) debug builds read
the icons from the source tree instead.

The optional profile `icon` field is deprecated and ignored (kept only so older `profiles.json` files still decode).

## Configure profiles

Open **Settings…** from the menu bar, then use the **Proxies** tab.

- **Manual**: enter an endpoint as `host:port`. Applying it configures HTTP, HTTPS, and SOCKS. If the profile has a DNS server it is used; when it is empty the proxy host is used as DNS (the previous behavior).
- **PAC**: enter a complete PAC URL. Optionally set a DNS server to apply with that profile.
- The initial profile list is created once. Deleted initial profiles do not reappear after restart.

Data lives in `~/Library/Application Support/ProxyManagerApp/` (`profiles.json`, `config.json`, `bypass.json`, `state.json`).
`profiles.json` is the source of truth for configured proxy profiles. The legacy `PROXY_*` and `SERVER_DXP4800`
values in `config.json` are used to seed built-in profiles only when `profiles.json` does not yet exist.
Supported settings and credentials from earlier app versions are imported on first launch; source files are left untouched.

## Updates

In **General** (or **About**):

1. **GitHub repository** defaults to `sakura-osa/ProxyManagerApp`. Changing it asks for confirmation before applying the new repository. Private repositories need a token with `repo` scope (stored in the Keychain).
2. **Auto-check updates** checks at most once a day. **Check for Updates…** always checks.
3. A newer release shows its notes and offers **Install Update** or **Skip This Version**.
4. Installing downloads `ProxyManagerApp-macos-universal.app.zip` and its `.sha256` file, verifies the hash, checks the bundle identifier and that the version is newer, swaps the app bundle after quitting, and relaunches.

The installer writes directly to writable locations and asks for administrator authorization otherwise.
Move the app out of a mounted disk image before updating. Releases without a `.sha256` asset are refused.

Releases are produced by the repository-level workflow; see [`../../docs/RELEASE.md`](../../docs/RELEASE.md).

## Privileges

Changing system proxy and DNS settings uses a root LaunchDaemon. Complete helper setup in this order:

1. Run `./build_app.sh` and approve its administrator prompt. It installs the build directly in `/Applications`
   and applies root ownership. Open `/Applications/ProxyManagerApp.app`; a copy opened from the source directory
   cannot register the helper. Quit any running copy before rebuilding and reopening the installed app.
2. In **Settings > General > Privileged Helper**, click **Register Helper**. If macOS requires approval, the app opens
   **System Settings > General > Login Items & Extensions**; enable **ProxyManagerApp** under **Allow in the Background**
   and return to the app. Confirm the status says **Registered and running**.

After setup, proxy switches and DNS changes do not prompt for a password. The helper accepts only validated
`networksetup` operations from this app; it does not execute arbitrary shell commands.

## License

MIT
