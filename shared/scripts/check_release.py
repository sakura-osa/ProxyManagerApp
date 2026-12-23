#!/usr/bin/env python3
"""Release consistency checks. Standard library only.

Usage:
  python3 shared/scripts/check_release.py                 # repo hygiene + contract
  python3 shared/scripts/check_release.py --release       # also require CHANGELOG notes for VERSION
  python3 shared/scripts/check_release.py --tag v0.1.4    # also require tag == VERSION (implies --release)

Exit code 0 = all checks passed, 1 = at least one check failed.
"""
import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SEMVER = re.compile(r"^\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$")
TEXT_SUFFIXES = {
    ".md", ".yml", ".yaml", ".json", ".sh", ".ps1", ".cs", ".csproj", ".props",
    ".swift", ".plist", ".resx", ".txt", ".sln", ".py",
}
SKIP_DIRS = {".git", "bin", "obj", ".build", "node_modules"}

errors = []


def fail(msg):
    errors.append(msg)
    print(f"FAIL  {msg}")


def ok(msg):
    print(f"ok    {msg}")


def read(rel):
    path = ROOT / rel
    if not path.is_file():
        fail(f"missing file: {rel}")
        return ""
    return path.read_text(encoding="utf-8")


def text_files():
    try:
        out = subprocess.run(
            ["git", "-C", str(ROOT), "ls-files", "--cached", "--others", "--exclude-standard"],
            capture_output=True,
            text=True,
            check=True,
        ).stdout.split("\n")
        files = [ROOT / p for p in out if p]
    except (OSError, subprocess.CalledProcessError):
        files = [p for p in ROOT.rglob("*") if p.is_file()]
    for p in files:
        if p.is_file() and p.suffix.lower() in TEXT_SUFFIXES and not (set(p.relative_to(ROOT).parts) & SKIP_DIRS):
            yield p


def check_version():
    version = read("VERSION").strip()
    if SEMVER.match(version):
        ok(f"VERSION is valid semver: {version}")
    else:
        fail(f"VERSION is not MAJOR.MINOR.PATCH[-pre]: {version!r}")
    return version


def check_conflict_markers():
    bad = []
    for p in text_files():
        try:
            body = p.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            continue
        # '=======' alone is a valid markdown underline, so require a full marker triple.
        if re.search(r"^<<<<<<< ", body, re.M) and re.search(r"^>>>>>>> ", body, re.M):
            bad.append(str(p.relative_to(ROOT)))
    if bad:
        fail("unresolved merge conflict markers in: " + ", ".join(bad))
    else:
        ok("no merge conflict markers")


def check_changelog(version):
    body = read("CHANGELOG.md")
    m = re.search(rf"^## \[v{re.escape(version)}\][^\n]*\n(.*?)(?=^## \[|\Z)", body, re.M | re.S)
    if not m:
        fail(f"CHANGELOG.md has no '## [v{version}]' section")
    elif not re.search(r"^\s*[-*] \S", m.group(1), re.M):
        fail(f"CHANGELOG.md section v{version} has no bullet entries")
    else:
        ok(f"CHANGELOG.md has notes for v{version}")


def find(pattern, body, label):
    m = re.search(pattern, body)
    if not m:
        fail(f"could not find {label}")
        return None
    return m.group(1)


def check_contract():
    contract = json.loads(read("shared/release-contract.json"))
    assets = contract["assets"]
    suffix = contract["checksumSuffix"]
    prefix = contract["productName"]

    win = read("platforms/windows/Shared/src/Update/ReleaseAssets.cs")
    mac = read("platforms/macos/ProxyManagerApp/ReleaseSupport.swift")
    wf = read(".github/workflows/release.yml")

    # Windows updater
    win_fmt = find(r'WinZipFormat\s*=\s*"([^"]+)"', win, "Windows WinZipFormat")
    win_repo = find(r'DefaultRepository\s*=\s*"([^"]+)"', win, "Windows DefaultRepository")
    win_sfx = find(r'ChecksumSuffix\s*=\s*"([^"]+)"', win, "Windows ChecksumSuffix")
    if win_fmt:
        for arch in ("x64", "arm64"):
            expect = assets[f"win-{arch}"]
            got = win_fmt.replace("{0}", arch)
            (ok if got == expect else fail)(f"Windows updater asset win-{arch}: {got} (contract: {expect})")
    if win_repo:
        (ok if win_repo == contract["repository"] else fail)(f"Windows default repository: {win_repo}")
    if win_sfx:
        (ok if win_sfx == suffix else fail)(f"Windows checksum suffix: {win_sfx}")

    # macOS updater
    mac_asset = find(r'macAsset\s*=\s*"([^"]+)"', mac, "macOS macAsset")
    mac_repo = find(r'defaultRepository\s*=\s*"([^"]+)"', mac, "macOS defaultRepository")
    mac_sfx = find(r'checksumSuffix\s*=\s*"([^"]+)"', mac, "macOS checksumSuffix")
    mac_bid = find(r'bundleId\s*=\s*"([^"]+)"', mac, "macOS bundleId")
    if mac_asset:
        (ok if mac_asset == assets["macos-universal"] else fail)(f"macOS updater asset: {mac_asset}")
    if mac_repo:
        (ok if mac_repo == contract["repository"] else fail)(f"macOS default repository: {mac_repo}")
    if mac_sfx:
        (ok if mac_sfx == suffix else fail)(f"macOS checksum suffix: {mac_sfx}")
    if mac_bid:
        (ok if mac_bid == contract["macosBundleId"] else fail)(f"macOS bundle id: {mac_bid}")

    build = read("platforms/macos/build_app.sh")
    build_bid = find(r'(?m)^BUNDLE_ID="([^"]+)"', build, "build_app.sh BUNDLE_ID")
    if build_bid:
        (ok if build_bid == contract["macosBundleId"] else fail)(f"build_app.sh bundle id: {build_bid}")

    # Release workflow publishes exactly the contract names
    for key, name in assets.items():
        pat = rf"^\s*ASSET_{re.sub('[^A-Z0-9]', '_', key.upper())}:\s*{re.escape(name)}\s*$"
        (ok if re.search(pat, wf, re.M) else fail)(f"release.yml declares {name}")
    for legacy in contract["legacyAssets"].values():
        # The legacy name must never be published by the unified pipeline.
        (fail if re.search(rf"ASSET_\w+:\s*{re.escape(legacy)}", wf) else ok)(f"release.yml does not publish legacy {legacy}")
    if prefix not in wf:
        fail("release.yml does not mention the product name")


PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
ICON_STATES = (
    "pac_on", "pac_off", "pac_warn", "pac_unknown",
    "man_on", "man_off", "man_warn", "man_unknown",
)


def strip_swift_comments(text):
    return "\n".join(re.sub(r"//.*$", "", line) for line in text.split("\n"))


def check_macos_icons():
    """Status/app icons must exist, be real PNGs, and be loaded without SwiftPM resources."""
    mac = ROOT / "platforms" / "macos"
    res = mac / "ProxyManagerApp" / "Resources"

    # 1) SwiftPM resources generate Bundle.module, which fatalErrors at launch inside a hand-built .app.
    package = strip_swift_comments(read("platforms/macos/Package.swift"))
    if re.search(r"\bresources\s*:", package):
        fail("Package.swift declares SwiftPM `resources:` (Bundle.module crashes the app at launch)")
    else:
        ok("Package.swift declares no SwiftPM resources")
    offenders = [
        str(p.relative_to(ROOT))
        for p in (mac / "ProxyManagerApp").glob("*.swift")
        if "Bundle.module" in strip_swift_comments(p.read_text(encoding="utf-8"))
    ]
    (fail if offenders else ok)(
        "Bundle.module used in: " + ", ".join(offenders) if offenders else "no Bundle.module in macOS sources")

    # 2) Unified status icons (build_app.sh verifies the same set in the bundle).
    problems = []
    for stem in ICON_STATES:
        for suffix in ("", "_18", "_20"):
            f = res / "icons" / f"{stem}{suffix}.png"
            if not f.is_file():
                problems.append(f"missing {f.relative_to(res)}")
            elif f.read_bytes()[:8] != PNG_SIGNATURE:
                problems.append(f"not a PNG: {f.relative_to(res)}")
    app_png = res / "icons" / "app.png"
    if not app_png.is_file() or app_png.read_bytes()[:8] != PNG_SIGNATURE:
        problems.append("icons/app.png missing or not a PNG")
    icns = res / "AppIcon.icns"
    if not icns.is_file() or icns.read_bytes()[:4] != b"icns":
        problems.append("AppIcon.icns missing or not an icns file")
    for p in problems:
        fail(f"macOS icon assets: {p}")
    if not problems:
        ok("macOS status/app icon assets complete (unified set, 1x and Retina)")

    # 3) Windows ships the same status .ico files (no per-profile icon folders).
    win_icons = ROOT / "platforms" / "windows" / "ProxyManagerApp" / "src" / "Resources" / "icons"
    if win_icons.is_dir():
        win_folders = sorted(d.name for d in win_icons.iterdir() if d.is_dir())
        (fail if win_folders else ok)(
            f"Windows still has per-profile icon folders (should be removed): {win_folders}"
            if win_folders else "Windows icons are status-only (no profile folders)")
        win_missing = [f"{stem}.ico" for stem in ICON_STATES
                       if not (win_icons / f"{stem}.ico").is_file()]
        (fail if win_missing else ok)(
            f"Windows status icons missing: {win_missing}" if win_missing
            else "Windows status .ico set complete")

    # 4) Built-in profiles must not assign per-profile icon folders anymore.
    manager = read("platforms/macos/ProxyManagerApp/ProxyManager.swift")
    refs = set(re.findall(r'icon:\s*"([A-Za-z0-9_-]+)"', manager)) | set(
        re.findall(r'"builtin-[a-z-]+":\s*"([A-Za-z0-9_-]+)"', manager))
    (fail if refs else ok)(
        f"built-in profiles still assign icon folders: {sorted(refs)}" if refs
        else "built-in profiles do not assign icon folders")


RESX_TEMPLATE_NAMES = {"Name1", "Color1", "Bitmap1", "Icon1"}   # examples inside the resx header comment


def resx_keys(path):
    body = (ROOT / path).read_text(encoding="utf-8")
    body = re.sub(r"<!--.*?-->", "", body, flags=re.S)   # drop the template's commented examples
    return re.findall(r'<data name="([^"]+)"', body)


def check_localization():
    """Every key the code uses must exist in every language, on both platforms."""
    # --- macOS: L10n table in AppSupport.swift
    mac_dir = ROOT / "platforms" / "macos" / "ProxyManagerApp"
    support = (mac_dir / "AppSupport.swift").read_text(encoding="utf-8")
    start = support.index("private static let strings")
    table = support[start:support.index("\n    ]\n", start)]
    entries = dict(re.findall(r'"([A-Za-z0-9_]+)":\s*\[(.*?)\n        \]', table + "\n        ]", re.S))
    langs = {"english", "simplifiedChinese", "traditionalChinese"}
    partial = {k: sorted(langs - set(re.findall(r"\.(english|simplifiedChinese|traditionalChinese):", v)))
               for k, v in entries.items()}
    partial = {k: v for k, v in partial.items() if v}
    used = set()
    for f in mac_dir.glob("*.swift"):
        used |= set(re.findall(r'L10n\.(?:t|f)\("([A-Za-z0-9_]+)"', f.read_text(encoding="utf-8")))
    undefined = sorted(used - set(entries))
    (fail if partial else ok)(
        f"macOS strings missing a language: {partial}" if partial else f"macOS: all {len(entries)} strings have en / zh-Hans / zh-Hant")
    (fail if undefined else ok)(
        f"macOS L10n keys used but not defined: {undefined}" if undefined else f"macOS: all {len(used)} used L10n keys are defined")

    # Keys used with L10n.f(...) are format strings: every language needs the same placeholders.
    fmt_keys = set()
    for f in mac_dir.glob("*.swift"):
        fmt_keys |= set(re.findall(r'L10n\.f\("([A-Za-z0-9_]+)"', f.read_text(encoding="utf-8")))
    bad_fmt = []
    for key in sorted(fmt_keys & set(entries)):
        per_lang = re.findall(r'\.(?:english|simplifiedChinese|traditionalChinese):\s*"((?:[^"\\]|\\.)*)"', entries[key])
        shapes = {tuple(sorted(re.findall(r"%[@d]", text))) for text in per_lang}
        if len(shapes) != 1:
            bad_fmt.append(key)
    (fail if bad_fmt else ok)(
        f"macOS format strings with differing placeholders: {bad_fmt}" if bad_fmt
        else f"macOS: {len(fmt_keys)} format strings use the same placeholders in every language")

    # --- Windows: resx parity, Designer parity, usage
    base = "platforms/windows/Shared/Resources/"
    en, zh = resx_keys(base + "Strings.resx"), resx_keys(base + "Strings.zh-CN.resx")
    only_en, only_zh = sorted(set(en) - set(zh)), sorted(set(zh) - set(en) - RESX_TEMPLATE_NAMES)
    dupes = sorted({k for k in en if en.count(k) > 1} | {k for k in zh if zh.count(k) > 1})
    (fail if (only_en or only_zh) else ok)(
        f"Windows resx differ: only en {only_en}, only zh-CN {only_zh}" if (only_en or only_zh)
        else f"Windows: en and zh-CN resx both have {len(en)} keys")
    (fail if dupes else ok)(f"Windows resx duplicate keys: {dupes}" if dupes else "Windows: no duplicate resx keys")
    designer = (ROOT / base / "Strings.Designer.cs").read_text(encoding="utf-8")
    props = set(re.findall(r"public static string (\w+)\s*\{", designer))
    drift = sorted(set(en) ^ props)
    (fail if drift else ok)(f"Windows Strings.Designer.cs out of sync with resx: {drift}" if drift else "Windows: Designer matches resx")
    wused, wget = set(), set()
    for f in (ROOT / "platforms" / "windows").rglob("*.cs"):
        if any(part in ("bin", "obj") for part in f.parts) or f.name.endswith("Designer.cs"):
            continue
        text = f.read_text(encoding="utf-8", errors="ignore")
        wused |= set(re.findall(r"\bStrings\.([A-Za-z_]\w*)", text)) - {"ResourceManager", "Culture"}
        wget |= set(re.findall(r'Localization\.Get\("(\w+)"\)', text))
    missing = sorted((wused | wget) - set(en))
    (fail if missing else ok)(f"Windows keys used but not in resx: {missing}" if missing else f"Windows: all {len(wused | wget)} used keys exist")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--release", action="store_true", help="require CHANGELOG notes for VERSION")
    ap.add_argument("--tag", help="git tag being released, e.g. v0.1.4")
    args = ap.parse_args()

    version = check_version()
    check_conflict_markers()
    check_contract()
    check_macos_icons()
    check_localization()

    if args.tag:
        (ok if args.tag == f"v{version}" else fail)(f"tag {args.tag} matches VERSION v{version}")
    if args.release or args.tag:
        check_changelog(version)

    print()
    if errors:
        print(f"{len(errors)} check(s) failed")
        return 1
    print("all checks passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
