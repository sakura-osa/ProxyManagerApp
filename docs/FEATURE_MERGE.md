# Feature merge status

Default branch: **`master`**.

## Phases

- Phase 1 Profile data model: done
- Phase 2 Manual profiles on Windows: done
- Phase 3 Bypass domains on Windows: done
- Phase 4 Branding and updater: done (finished in v0.1.4, see below)
- DNS leak check (Windows): done
- Phase 5 Config safety on macOS: done
- Phase 6 i18n polish: open
- Phase 7 Release and update unification: done in v0.1.4

## Parity matrix (as of v0.1.4)

| Area | Windows | macOS | Notes |
|------|---------|-------|-------|
| PAC profiles | yes | yes | |
| Manual `host:port` profiles | yes | yes | |
| Profile validation | yes | yes (new) | Same rules; macOS also accepts `file://` PAC URLs |
| Per-profile DNS | yes | yes (manual profiles new) | macOS: empty DNS on a manual profile still uses the proxy host |
| DNS restore on Off | restores the captured original | restores the recorded original (new) | Both record the DNS (automatic or static servers) before the first change and never touch what they did not change |
| Bypass list persisted | yes | yes (fixed) | macOS used to lose edits on restart |
| Bypass entry format | wildcards, CIDR expanded on apply | CIDR and wildcards as typed | |
| Config file layout | one `config.json` (schema v4) | `config.json` + `profiles.json` + `bypass.json` | **Open gap** (see below) |
| Config safety (atomic, backups, safe mode) | yes | yes | |
| Update source of truth | contract | contract | Same repository, asset names |
| Update checksum required | yes | yes (new) | |
| Semver with pre-releases | yes (new) | yes (new) | Shared fixture |
| Skip this version | yes | yes (new) | |
| Clear skipped version, last-checked time | yes | yes (new) | |
| Test PAC URL in the profile editor | yes | yes (new) | Same checks: http(s) URL, HTTP status, `FindProxyForURL` present, timeout |
| Quick on/off of the last profile | tray double-click | "Turn On" row in the menu (new) | Selecting a profile also makes it the default / last profile on both |
| Menu items | Off, Proxy Details, DNS Leak Check, floating window, Always on Top, Check for Updates, Auto Check Updates, Settings, About | same set and order | Order: selection, tools, view, updates, Settings / About, Exit |
| DNS leak blacklist and test site | Settings > Proxy & Network > DNS leak check (drop-down of sites, or a custom URL), also `DnsLeakBlacklist` / `DnsLeakTestUrl` in `config.json` | Settings > DNS Leak (picker) | Same site list, settings and defaults |
| Admin prompt cancelled / command failed | n/a (registry) | reports it (cancel vs. error text), stops at the first failing command, keeps the last-applied profile unchanged (new) | |
| Automatic check at most daily | yes | yes (new) | |
| Release notes before install | yes (WebView2) | yes (new, plain text) | |
| Auto-install without prompt | optional | no | macOS needs an admin prompt for some locations |
| Start at login | yes | yes | |
| DNS leak test | yes | yes | |
| Tray / menu-bar status icon | per state and per profile | per state and per profile (new) | Same artwork and file names on both |
| App icon | `app.ico` | `AppIcon.icns` | |
| Floating status pill | yes (on by default) | yes (new, off by default) | Same colours, text and drag/position memory; menu items "Show Floating Window" and "Always On Top" on both. macOS: double-click toggles the proxy, right-click lists the profiles |
| Manual profiles in the menu | grouped under "Automatic (PAC)" / "Manual"; four manual defaults (new) | same sections | Existing Windows installs are offered the manual defaults once, with a notice |
| Active manual proxy in the UI | "on" artwork, green bar, "MANUAL" (fixed) | "on" artwork | Windows used to show it as "unknown" everywhere |
| Bypass list "Reset to Defaults" | yes (new) | yes | |
| Languages | en, zh-CN | en, zh-Hans, zh-Hant | New strings in this release are English only |
| Product name in UI and deliverables | ProxyManagerApp | ProxyManagerApp | Windows ships a transitional legacy executable copy for existing updaters |

## Open items

1. **Profile model.** Windows stores a profile as `{PacUrl, ManualProxy, Dns, WinHttpProxy}` (a profile may have both),
   macOS stores `{kind, endpoint, dnsServer}`. Moving macOS to the shared schema (and adding profile import/export)
   is the next structural step.
2. **A profile that has both a PAC URL and a manual proxy** always applies the PAC on Windows (the manual half cannot be chosen from
   the menu). Manual-only profiles (new defaults) are the supported way to use manual proxies until a per-profile mode exists.
3. **Traditional Chinese on Windows.** macOS ships en, zh-Hans and zh-Hant; Windows ships en and zh-CN.
4. **Floating pill on macOS has no Settings/Details entry** (they need SwiftUI's `openWindow`); use the menu-bar popover.
5. **Executable naming.** Renaming the Windows executables and the macOS SwiftPM product needs a coordinated updater change.
6. **macOS apply/unset still block the main thread** while the administrator prompt is open (status refresh no longer does).
7. **macOS manual profiles with an empty DNS** still use the proxy host as DNS (legacy); Windows leaves DNS unchanged.
