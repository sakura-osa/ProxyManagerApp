# Feature merge status

Default branch: **`master`**. Product version line: **v0.0.12** (see `VERSION` / tags).

## Phases (complete)

| Phase | Status |
|-------|--------|
| Profile data model (manual + PAC) | done |
| Manual profiles on Windows | done |
| Bypass domains (both platforms) | done |
| Branding and updater | done |
| DNS leak check | done |
| Config safety (atomic write, backups) | done |
| i18n (en, zh-CN/Hans, zh-TW/Hant, ja) | done on both platforms |
| Release and update unification | done |

## Parity matrix (v0.0.12)

| Area | Windows | macOS | Notes |
|------|---------|-------|-------|
| PAC profiles | yes | yes | |
| Manual `host:port` profiles | yes | yes | Applies HTTP + HTTPS + SOCKS to the same endpoint |
| Profile validation | yes | yes | Shared rules |
| Per-profile DNS | yes | yes | **Empty DNS leaves system DNS unchanged** on both. macOS opt-in “Use proxy host as DNS” |
| DNS restore on Off | yes | yes | Original servers (or automatic) restored |
| Apply verification | yes | yes | macOS rolls back proxy+DNS on verify failure |
| Bypass list | yes | yes | |
| Config safety | yes | yes | |
| Updates (GitHub, SHA-256, skip version) | yes | yes | |
| Test PAC URL in editor | yes | yes | |
| Languages | en, zh-CN, zh-TW, ja | en, zh-Hans, zh-Hant, ja | |
| Log level in Settings | yes | yes | |
| Support: open log / open config | yes | yes | Settings → General → Support |
| Menu-bar / tray status icons | yes | yes | Circular Manual **M** / PAC **A** glyphs on macOS |

## Remaining structural work

1. **Unified profile file shape** — Windows still uses one `config.json` (schema with `PacUrl` + `ManualProxy`); macOS still uses `profiles.json` + `config.json` + `bypass.json`. Aligning macOS to `shared/schema/profile-config.schema.json` with import/export remains the main model task. Windows `Normalize()` now **respects stored `Kind`** so a manual profile is not forced to PAC when `PacUrl` is also present.
2. **External proxy row** — extend beyond local manual endpoints; Save as profile; notify on external change.
3. **Reachability check** before treating the icon as healthy.
4. **Shortcuts / hotkey** for enable, disable, last profile.
5. **PAC “What would this URL use?”** read-only evaluator.
6. **Profile reorder / duplicate**.
7. Helper PAC URL allowlist: `http`/`https` only; `file://` only under the app config directory.

## Explicitly deferred

- Per-interface apply
- Full PAC editor / Clash client
- Per-profile icons
- Latency display on the active row
- Subscription import beyond a simple host:port / PAC URL paste
