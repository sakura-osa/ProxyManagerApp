#!/usr/bin/env bash
# Source from build_app.sh:  source "$(dirname "$0")/version.env.sh"
# Resolves APP_VERSION for the unified product.
# Priority: existing APP_VERSION env → exact git tag on repo root → root VERSION file → 0.0.0

_PMA_MAC_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
_PMA_REPO_ROOT="$(cd "$_PMA_MAC_ROOT/../.." && pwd)"

if [[ -z "${APP_VERSION:-}" ]]; then
  APP_VERSION="$(git -C "$_PMA_REPO_ROOT" describe --tags --exact-match 2>/dev/null || true)"
  APP_VERSION="${APP_VERSION#v}"
fi

if [[ -z "${APP_VERSION:-}" && -f "$_PMA_REPO_ROOT/VERSION" ]]; then
  APP_VERSION="$(tr -d '[:space:]' < "$_PMA_REPO_ROOT/VERSION")"
fi

APP_VERSION="${APP_VERSION:-0.0.0}"
export APP_VERSION
echo "==> App version: $APP_VERSION"
