#!/bin/bash
set -euo pipefail

# Build a universal macOS .app bundle for Apple Silicon and Intel.
# REQUIRES full Xcode.app (not just Command Line Tools).

ROOT="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
source "$ROOT/version.env.sh"

# APP_NAME is the SwiftPM product / executable; BUNDLE_NAME is what users see in Finder and in release zips.
APP_NAME="ProxyManagerApp"
SOURCE_TARGET="ProxyManagerApp"
BUNDLE_NAME="ProxyManagerApp"
BUNDLE_ID="com.sakura-osa.ProxyManagerApp"   # must match ReleaseContract.bundleId (checked by shared/scripts/check_release.py)
HELPER_NAME="ProxyManagerPrivilegedHelper"
HELPER_ID="com.sakura-osa.ProxyManagerApp.PrivilegedHelper"
DISPLAY_NAME="ProxyManagerApp"
APP_VERSION="${APP_VERSION:-0.0.0}"
BUILD_DIR="$ROOT/.build"
APP_DIR="$ROOT/$BUNDLE_NAME.app"
INSTALL_APP="/Applications/$BUNDLE_NAME.app"
CONTENTS="$APP_DIR/Contents"
MACOS="$CONTENTS/MacOS"
MACOS_TARGET="apple-macosx13.0"

if [[ ! "$APP_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
    echo "ERROR: APP_VERSION must look like MAJOR.MINOR.PATCH[-prerelease], got: '$APP_VERSION'" >&2
    exit 1
fi
# CFBundleVersion must be numeric; the full semver (with any pre-release) stays in CFBundleShortVersionString,
# which is what the in-app updater compares.
BUNDLE_BUILD="${APP_VERSION%%-*}"

if ! xcode-select -p 2>/dev/null | grep -q "Xcode.app"; then
    echo "ERROR: Full Xcode.app is required (SwiftUI macros are not shipped with Command Line Tools)."
    echo ""
    echo "  1. Install Xcode from the Mac App Store."
    echo "  2. Open it once and accept the license."
    echo "  3. sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
    echo "  4. Re-run this script."
    exit 1
fi

if ! command -v lipo >/dev/null 2>&1; then
    echo "ERROR: lipo is required to create the universal binary (install/select full Xcode)."
    exit 1
fi

echo "==> Using toolchain: $(xcode-select -p)"
echo "==> Swift: $(swift --version 2>/dev/null | head -1)"
cd "$ROOT"

# Repo root is two levels above platforms/macos
PROJECT_ROOT="$(cd "$ROOT/../.." && pwd)"

echo "==> Localization validation…"
python3 "$PROJECT_ROOT/shared/scripts/check_i18n.py" --platform macos
echo ""

if [[ "${SKIP_TESTS:-0}" == "1" ]]; then
    echo "==> Skipping automated tests (SKIP_TESTS=1)"
else
    echo "==> Running shared automated tests (when .NET SDK is available)…"
    if command -v dotnet >/dev/null 2>&1; then
        SHARED_TESTS="$PROJECT_ROOT/platforms/windows/Shared.Tests"
        if [[ -d "$SHARED_TESTS" ]]; then
            (cd "$SHARED_TESTS" && dotnet test --nologo -v q) || {
                echo "ERROR: Shared.Tests failed." >&2
                exit 1
            }
        else
            echo "    Shared.Tests project not found; skipping."
        fi
    else
        echo "    .NET SDK not found; skipping shared tests on this host."
    fi
fi
echo ""

echo "==> Building release binaries for arm64 and x86_64…"

build_arch() {
    local product="$1"
    local arch="$2"
    local triple="${arch}-${MACOS_TARGET}"
    local scratch_path="$BUILD_DIR/$arch"
    local bin_path

    echo "==> Building $product $arch ($triple)…" >&2
    bin_path=$(swift build -c release --product "$product" --triple "$triple" --scratch-path "$scratch_path" --show-bin-path)

    # Do not rely on set -e inside command substitution: Bash suppresses errexit
    # when this function is invoked through $(...), so propagate build failures explicitly.
    if ! swift build -c release --product "$product" --triple "$triple" --scratch-path "$scratch_path" >&2; then
        echo "ERROR: $product $arch build failed; refusing to package stale or incomplete binaries." >&2
        return 1
    fi

    if [[ ! -x "$bin_path/$product" ]]; then
        echo "ERROR: expected $product $arch binary not found: $bin_path/$product" >&2
        return 1
    fi

    printf '%s\n' "$bin_path/$product"
}

ARM64_BINARY=$(build_arch "$APP_NAME" arm64)
X86_64_BINARY=$(build_arch "$APP_NAME" x86_64)
HELPER_ARM64_BINARY=$(build_arch "$HELPER_NAME" arm64)
HELPER_X86_64_BINARY=$(build_arch "$HELPER_NAME" x86_64)

echo "==> Creating universal app and helper binaries…"
# Start from a clean bundle so stale files (and the legacy ProxySwitcher.app) never leak into a release.
rm -rf "$APP_DIR" "$ROOT/ProxySwitcher.app"
mkdir -p "$MACOS" "$CONTENTS/Library/LaunchServices" "$CONTENTS/Library/LaunchDaemons"
lipo -create "$ARM64_BINARY" "$X86_64_BINARY" -output "$MACOS/$APP_NAME"
chmod +x "$MACOS/$APP_NAME"
lipo -create "$HELPER_ARM64_BINARY" "$HELPER_X86_64_BINARY" -output "$CONTENTS/Library/LaunchServices/$HELPER_NAME"
chmod +x "$CONTENTS/Library/LaunchServices/$HELPER_NAME"
cp "$ROOT/PrivilegedHelper/$HELPER_ID.plist" "$CONTENTS/Library/LaunchDaemons/$HELPER_ID.plist"

ARCHS=$(lipo -archs "$MACOS/$APP_NAME")
echo "    architectures: $ARCHS"
if [[ "$ARCHS" != *arm64* || "$ARCHS" != *x86_64* ]]; then
    echo "ERROR: universal binary is missing a required architecture: $ARCHS" >&2
    exit 1
fi
HELPER_ARCHS=$(lipo -archs "$CONTENTS/Library/LaunchServices/$HELPER_NAME")
echo "    helper architectures: $HELPER_ARCHS"
if [[ "$HELPER_ARCHS" != *arm64* || "$HELPER_ARCHS" != *x86_64* ]]; then
    echo "ERROR: universal helper is missing a required architecture: $HELPER_ARCHS" >&2
    exit 1
fi

echo "==> Writing app bundle metadata…"
cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$DISPLAY_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$DISPLAY_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$APP_VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUNDLE_BUILD</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSSupportsAutomaticTermination</key>
    <false/>
    <key>NSSupportsSuddenTermination</key>
    <false/>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSExceptionDomains</key>
        <dict>
            <key>bash.ws</key>
            <dict>
                <key>NSExceptionAllowsInsecureHTTPLoads</key>
                <true/>
                <key>NSIncludesSubdomains</key>
                <true/>
            </dict>
            <key>dnscheck.tools</key>
            <dict>
                <key>NSExceptionAllowsInsecureHTTPLoads</key>
                <true/>
                <key>NSIncludesSubdomains</key>
                <true/>
            </dict>
        </dict>
    </dict>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
</dict>
</plist>
PLIST

echo -n "APPL????" > "$CONTENTS/PkgInfo"

# --- Icons -------------------------------------------------------------------------------------
# Status icons (icons/...) and AppIcon.icns are plain files in Contents/Resources, read through
# Bundle.main (see IconStore.swift). They must NOT be SwiftPM resources: that generates Bundle.module,
# which calls fatalError() at launch because the resource bundle is never part of this .app.
RESOURCES_SRC="$ROOT/$SOURCE_TARGET/Resources"
RESOURCES_DST="$CONTENTS/Resources"

verify_bundle_icons() {
    local missing=0 stem suffix file
    # PAC and manual status icons (sizes 18 / 20 / 32).
    for stem in pac_on pac_off pac_warn pac_unknown man_on man_off man_warn man_unknown; do
        for suffix in "" "_18" "_20"; do
            file="$RESOURCES_DST/icons/${stem}${suffix}.png"
            if [[ ! -s "$file" ]]; then
                echo "ERROR: missing icon in bundle: ${file#"$APP_DIR"/}" >&2
                missing=1
            fi
        done
    done
    for file in "$RESOURCES_DST/icons/app.png" "$RESOURCES_DST/AppIcon.icns"; do
        if [[ ! -s "$file" ]]; then
            echo "ERROR: missing icon in bundle: ${file#"$APP_DIR"/}" >&2
            missing=1
        fi
    done
    if [[ ! -s "$RESOURCES_DST/CHANGELOG.md" ]]; then
        echo "ERROR: missing release notes in bundle: ${RESOURCES_DST#"$APP_DIR"/}/CHANGELOG.md" >&2
        missing=1
    fi
    if [[ ! -x "$CONTENTS/Library/LaunchServices/$HELPER_NAME" ]]; then
        echo "ERROR: privileged helper is missing or not executable." >&2
        missing=1
    fi
    if [[ ! -s "$CONTENTS/Library/LaunchDaemons/$HELPER_ID.plist" ]]; then
        echo "ERROR: privileged helper launch daemon plist is missing." >&2
        missing=1
    elif [[ "$(/usr/libexec/PlistBuddy -c 'Print :Label' "$CONTENTS/Library/LaunchDaemons/$HELPER_ID.plist" 2>/dev/null || true)" != "$HELPER_ID" ]]; then
        echo "ERROR: privileged helper launch daemon label does not match $HELPER_ID." >&2
        missing=1
    fi
    local plist_icon
    plist_icon="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$CONTENTS/Info.plist" 2>/dev/null || true)"
    if [[ "$plist_icon" != "AppIcon" ]]; then
        echo "ERROR: Info.plist CFBundleIconFile is '$plist_icon', expected 'AppIcon'" >&2
        missing=1
    fi
    # Regression guard for the launch crash caused by SwiftPM resources.
    if strings "$MACOS/$APP_NAME" | grep -q "could not load resource bundle"; then
        echo "ERROR: the binary uses SwiftPM resources (Bundle.module), which crash at launch inside this .app." >&2
        echo "       Remove 'resources:' from Package.swift and any Bundle.module use." >&2
        missing=1
    fi
    return "$missing"
}

echo "==> Copying icon resources…"
if [[ ! -d "$RESOURCES_SRC/icons" || ! -f "$RESOURCES_SRC/AppIcon.icns" ]]; then
    echo "ERROR: icon sources not found under $RESOURCES_SRC (expected icons/ and AppIcon.icns)" >&2
    exit 1
fi
mkdir -p "$RESOURCES_DST"
cp -R "$RESOURCES_SRC/." "$RESOURCES_DST/"
# Remove macOS metadata inherited from replacement assets before code signing
xattr -cr "$RESOURCES_DST"
find "$RESOURCES_DST" -name ".DS_Store" -delete
if [[ ! -s "$ROOT/../../CHANGELOG.md" ]]; then
    echo "ERROR: repository-root CHANGELOG.md not found or empty." >&2
    exit 1
fi
cp "$ROOT/../../CHANGELOG.md" "$RESOURCES_DST/CHANGELOG.md"
if ! verify_bundle_icons; then
    echo "ERROR: resource verification failed; refusing to produce an incomplete app bundle." >&2
    exit 1
fi
echo "    icons and release notes verified"

echo "==> Ad-hoc codesign…"
codesign --force --sign - --identifier "$HELPER_ID" "$CONTENTS/Library/LaunchServices/$HELPER_NAME"
codesign --force --sign - --identifier "$BUNDLE_ID" "$MACOS/$APP_NAME"
codesign --force --sign - --identifier "$BUNDLE_ID" "$APP_DIR"
codesign --force --sign - --identifier "$HELPER_ID" "$CONTENTS/Library/LaunchServices/$HELPER_NAME"
codesign --verify --deep --strict "$APP_DIR"
echo "    app id:  $(codesign -dv "$APP_DIR" 2>&1 | sed -n 's/^Identifier=//p' | head -1)"
echo "    helper:  $(codesign -dv "$CONTENTS/Library/LaunchServices/$HELPER_NAME" 2>&1 | sed -n 's/^Identifier=//p' | head -1)"

if [[ "${SKIP_INSTALL:-0}" == "1" ]]; then
    echo "==> Skipping installation to /Applications (SKIP_INSTALL=1)"
else
    echo "==> Installing $BUNDLE_NAME.app in /Applications…"
    if ! sudo -v; then
        echo "ERROR: administrator authorization is required to install the app in /Applications." >&2
        exit 1
    fi
    sudo /bin/cp -R -f "$APP_DIR" /Applications/
    sudo /usr/sbin/chown -R root:wheel "$INSTALL_APP"
    sudo /usr/bin/xattr -cr "$INSTALL_APP" 2>/dev/null || true
    sudo codesign --force --sign - --identifier "$HELPER_ID" "$INSTALL_APP/Contents/Library/LaunchServices/$HELPER_NAME"
    sudo codesign --force --sign - --identifier "$BUNDLE_ID" "$INSTALL_APP"
    sudo codesign --force --sign - --identifier "$HELPER_ID" "$INSTALL_APP/Contents/Library/LaunchServices/$HELPER_NAME"
    codesign --verify --deep --strict "$INSTALL_APP"
    echo "==> Restarting privileged helper (no re-registration)…"
    sudo /bin/launchctl kickstart -k "system/$HELPER_ID" 2>/dev/null \
        && echo "    Helper restarted: system/$HELPER_ID" \
        || echo "    Helper kickstart skipped (register once in Settings if needed)."
    # Force registration refresh on next launch (CDHash changes with each ad-hoc build).
    support_dir="${HOME}/Library/Application Support/ProxyManagerApp"
    mkdir -p "$support_dir"
    touch "$support_dir/helper-reregister-needed"
fi

echo ""
echo "Done."
echo "  Build output: $BUNDLE_NAME.app"
echo "  Version    : $APP_VERSION"
echo "  Architectures: $(lipo -archs "$MACOS/$APP_NAME")"
if [[ "${SKIP_INSTALL:-0}" == "1" ]]; then
    echo "  Launch with: open \"$BUNDLE_NAME.app\""
    echo "  Gatekeeper : xattr -cr \"$BUNDLE_NAME.app\""
else
    echo "  Installed  : /Applications/$BUNDLE_NAME.app"
    echo "  Launch with: open \"/Applications/$BUNDLE_NAME.app\""
    echo "  Gatekeeper : xattr -cr \"/Applications/$BUNDLE_NAME.app\""
fi
