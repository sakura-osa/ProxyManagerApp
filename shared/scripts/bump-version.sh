#!/usr/bin/env bash
# Usage: ./shared/scripts/bump-version.sh 0.1.4
# Writes the root VERSION file and scaffolds a CHANGELOG.md section for it.
# It does not commit or tag; run ./shared/scripts/release.sh after filling in the notes.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SEMVER_RE='^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$'

usage() {
  echo "Usage: $0 MAJOR.MINOR.PATCH[-prerelease]" >&2
  exit 1
}

add_changelog_section() {
  local ver="$1" file="$ROOT/CHANGELOG.md"
  if grep -q "^## \[v${ver}\]" "$file"; then
    echo "CHANGELOG.md already has a v${ver} section"
    return
  fi
  local tmp
  tmp="$(mktemp)"
  # Insert the new section directly under the "# Changelog" title.
  awk -v ver="$ver" -v day="$(date +%F)" '
    { print }
    !done && /^# Changelog/ {
      print ""
      print "## [v" ver "] - " day
      print ""
      print "### Added"
      print "- "
      print ""
      done = 1
    }
  ' "$file" > "$tmp"
  mv "$tmp" "$file"
  echo "CHANGELOG.md: added a v${ver} section (replace the placeholder bullet with real notes)"
}

main() {
  local ver="${1:-}"
  [[ "$ver" =~ $SEMVER_RE ]] || usage
  echo "$ver" > "$ROOT/VERSION"
  echo "VERSION set to $ver"
  add_changelog_section "$ver"
  echo "Next:"
  echo "  1. Edit the v${ver} section in CHANGELOG.md"
  echo "  2. git add VERSION CHANGELOG.md && git commit -m \"Release v${ver}\""
  echo "  3. ./shared/scripts/release.sh --tag --push"
}

main "$@"
