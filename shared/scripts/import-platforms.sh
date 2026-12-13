#!/usr/bin/env bash
# Import latest master trees from the legacy private repos into platforms/
# Requires git credentials that can read sakura-osa/ProxyManager and sakura-osa/ProxySwitcher.
set -euo pipefail

# The platforms are now maintained in this repository. Importing replaces platforms/ with the
# legacy repos' trees and reverts later fixes, so it only runs when explicitly forced.
if [ "${FORCE_IMPORT:-0}" != "1" ]; then
  echo "Refusing to overwrite platforms/ with the legacy repositories." >&2
  echo "Re-run with FORCE_IMPORT=1 if you really want that." >&2
  exit 1
fi

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TMP="${TMPDIR:-/tmp}/pma-import-$$"
mkdir -p "$TMP" "$ROOT/platforms"

clone_or_pull() {
  local name="$1" dest="$2"
  if [ -d "$ROOT/../${name}-src/.git" ]; then
    echo "Using sibling checkout ../${name}-src"
    rsync -a --delete --exclude .git "$ROOT/../${name}-src/" "$dest/"
  else
    echo "Cloning sakura-osa/${name} (master)…"
    git clone --depth 1 --branch master "https://github.com/sakura-osa/${name}.git" "$TMP/$name"
    rsync -a --delete --exclude .git "$TMP/$name/" "$dest/"
  fi
}

clone_or_pull ProxyManager "$ROOT/platforms/windows"
clone_or_pull ProxySwitcher "$ROOT/platforms/macos"

# Drop per-platform nested git / user state
rm -rf "$ROOT/platforms/windows/.git" "$ROOT/platforms/macos/.git" \
  "$ROOT/platforms/macos/.swiftpm/xcode/package.xcworkspace/xcuserdata" \
  "$ROOT/platforms/macos/.swiftpm/xcode/xcuserdata" 2>/dev/null || true

# Marker files
echo "Imported from sakura-osa/ProxyManager master on $(date -u +%Y-%m-%dT%H:%MZ)" > "$ROOT/platforms/windows/IMPORTED_FROM.txt"
echo "Imported from sakura-osa/ProxySwitcher master on $(date -u +%Y-%m-%dT%H:%MZ)" > "$ROOT/platforms/macos/IMPORTED_FROM.txt"

echo "Done."
echo "  platforms/windows  → Windows .NET app"
echo "  platforms/macos    → macOS Swift app"
echo "Review, commit, and push."
rm -rf "$TMP"
