# Configuration and upgrade compatibility

## Configuration locations

- **Windows:** settings and profiles are stored under `%AppData%\ProxyManager`. A `portable.flag` beside the
  executable keeps data in the application folder instead.
- **macOS:** profiles, settings, bypass domains, and DNS restore state are stored in
  `~/Library/Application Support/ProxyManagerApp/`.

## Existing macOS installations

On first launch, the app imports supported settings and credentials from earlier app versions into its current
configuration and Keychain entries. Source files are left in place. The active profile list is stored in
`profiles.json`; legacy defaults in `config.json` are used only to seed profiles when no profile list exists.

## App updates

Use the updater to install releases published for ProxyManagerApp. It verifies the archive against the release's
SHA-256 checksum before replacing the installed app. Releases without a checksum are not installed automatically.
See [Release process](RELEASE.md) for how release assets are produced.
