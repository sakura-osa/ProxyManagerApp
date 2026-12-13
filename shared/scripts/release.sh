#!/usr/bin/env bash
# Verify (and optionally tag/push) the release described by the root VERSION file.
#
#   ./shared/scripts/release.sh                # checks only, changes nothing
#   ./shared/scripts/release.sh --tag          # checks, then creates the annotated tag vVERSION locally
#   ./shared/scripts/release.sh --tag --push   # ... and pushes the branch and tag (starts the Release workflow)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DO_TAG=0
DO_PUSH=0

die() {
  echo "ERROR: $*" >&2
  exit 1
}

parse_args() {
  for arg in "$@"; do
    case "$arg" in
      --tag) DO_TAG=1 ;;
      --push) DO_PUSH=1 ;;
      -h | --help) sed -n '2,7p' "${BASH_SOURCE[0]}"; exit 0 ;;
      *) die "unknown argument: $arg" ;;
    esac
  done
  if [[ $DO_PUSH -eq 1 && $DO_TAG -eq 0 ]]; then die "--push requires --tag"; fi
}

verify() {
  local version="$1"
  python3 "$ROOT/shared/scripts/check_release.py" --tag "v${version}"
  [[ -z "$(git -C "$ROOT" status --porcelain)" ]] || die "working tree is not clean; commit VERSION and CHANGELOG.md first"
  if git -C "$ROOT" rev-parse -q --verify "refs/tags/v${version}" >/dev/null; then
    die "tag v${version} already exists"
  fi
}

main() {
  parse_args "$@"
  local version
  version="$(tr -d '[:space:]' < "$ROOT/VERSION")"
  verify "$version"
  echo "Release v${version} is ready."

  if [[ $DO_TAG -eq 1 ]]; then
    git -C "$ROOT" tag -a "v${version}" -m "v${version}"
    echo "Created tag v${version}"
  else
    echo "Dry run: re-run with --tag to create the tag, or --tag --push to publish."
  fi

  if [[ $DO_PUSH -eq 1 ]]; then
    local branch
    branch="$(git -C "$ROOT" rev-parse --abbrev-ref HEAD)"
    git -C "$ROOT" push origin "$branch" "v${version}"
    echo "Pushed ${branch} and v${version}; the Release workflow is now running."
  fi
}

main "$@"
