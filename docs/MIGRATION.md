# Migration from legacy repos

## One-time import into this monorepo (historical)

The platform trees are now maintained here. `import-platforms.sh` replaces them with the legacy repos' code, so it
refuses to run unless you set `FORCE_IMPORT=1`. It is only useful when re-seeding from scratch:

```bash
# After cloning ProxyManagerApp
FORCE_IMPORT=1 ./shared/scripts/import-platforms.sh
```

The script expects sibling checkouts or will clone:

- `ProxyManager` → `platforms/windows`
- `ProxySwitcher` → `platforms/macos`

It does **not** rewrite history of the legacy repos; it copies the current `master` trees.

## User config migration

### Windows (existing ProxyManager users)

- `%AppData%\ProxyManager\config.json` continues to work.
- Schema migrators already present in the Windows tree.
- Future rename of AppData folder to `ProxyManagerApp` can be a one-shot move behind a version bump.

### macOS (existing ProxySwitcher users)

- On first launch, files in `~/Library/Application Support/ProxySwitcher/` are copied to
  `~/Library/Application Support/ProxyManagerApp/`; the legacy directory is left untouched.
- `profiles.json` + `config.json` map cleanly onto the shared schema (Manual + PAC already).

### What changes for existing macOS installs (v0.1.4)

- Update source: a stored `sakura-osa/ProxySwitcher` repository setting is switched to `sakura-osa/ProxyManagerApp`. A custom value is kept.
- GitHub token: read from the old Keychain service (`com.example.ProxySwitcher`) and moved to the new one on first launch.
- Bypass list: now saved in `bypass.json` next to `config.json`. Before this version edits were lost on restart, so the list starts from the defaults once.
- The app bundle is now `ProxyManagerApp.app`. Installed copies keep their path; the updater accepts either bundle name and either bundle id.
- Updates require the release's `.sha256` asset. Releases from the old ProxySwitcher repository have none, so install those manually once.

## Deprecating legacy repos

1. Pin latest tags on ProxyManager and ProxySwitcher.
2. Add README banners pointing to **ProxyManagerApp**.
3. Ship 1–2 dual releases, then archive the old repos.

## Feature parity

See the matrix in `docs/FEATURE_MERGE.md`.
