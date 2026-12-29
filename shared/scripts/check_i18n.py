#!/usr/bin/env python3
"""Build-time localization validation for ProxyManagerApp.

Validates Windows .resx resources and the macOS Swift L10n dictionary.

Usage:
  python3 shared/scripts/check_i18n.py
  python3 shared/scripts/check_i18n.py --platform windows
  python3 shared/scripts/check_i18n.py --platform macos

Exit code 0 = all checks passed, 1 = at least one check failed.
"""
from __future__ import annotations

import argparse
import re
import sys
import xml.etree.ElementTree as ET
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

REQUIRED_LOCALES_WIN = ("en", "zh-CN", "zh-TW", "ja")
REQUIRED_LOCALES_MAC = ("en", "zh-Hans", "zh-Hant", "ja")

# .NET format placeholders: {0}, {1}, ...
DOTNET_PLACEHOLDER = re.compile(r"\{(\d+)(?::[^}]*)?\}")
# Swift / C printf-style: %@, %d, %ld, %f, %i, %% (escaped)
SWIFT_PLACEHOLDER = re.compile(r"%(?:@|d|i|u|f|ld|lu|lld|llu|x|X|s|c)")


def fail_msg(msg: str) -> None:
    print(f"  {msg}")


def parse_resx(path: Path) -> tuple[dict[str, str], list[str]]:
    """Return (key -> value, errors)."""
    errors: list[str] = []
    keys: dict[str, str] = {}
    try:
        tree = ET.parse(path)
    except ET.ParseError as e:
        return {}, [f"Invalid resource-file syntax: {e}"]
    root = tree.getroot()
    for data in root.findall("data"):
        name = data.get("name")
        if not name:
            continue
        if name in keys:
            errors.append(f"Duplicate key: {name}")
            continue
        value_el = data.find("value")
        value = value_el.text if value_el is not None and value_el.text is not None else ""
        keys[name] = value
    return keys, errors


def extract_dotnet_placeholders(text: str) -> set[int]:
    return {int(m.group(1)) for m in DOTNET_PLACEHOLDER.finditer(text or "")}


def extract_swift_placeholders(text: str) -> list[str]:
    return SWIFT_PLACEHOLDER.findall(text or "")


def validate_windows() -> bool:
    print("Windows localization (.resx)")
    res_dir = ROOT / "platforms" / "windows" / "Shared" / "Resources"
    mapping = {
        "en": res_dir / "Strings.resx",
        "zh-CN": res_dir / "Strings.zh-CN.resx",
        "zh-TW": res_dir / "Strings.zh-TW.resx",
        "ja": res_dir / "Strings.ja.resx",
    }
    all_ok = True
    locale_keys: dict[str, dict[str, str]] = {}
    locale_errors: dict[str, list[str]] = {}

    for locale in REQUIRED_LOCALES_WIN:
        path = mapping[locale]
        if not path.is_file():
            print(f"[FAIL] {locale}")
            fail_msg(f"Missing localization file: {path.relative_to(ROOT)}")
            all_ok = False
            locale_keys[locale] = {}
            continue
        keys, errors = parse_resx(path)
        locale_keys[locale] = keys
        locale_errors[locale] = errors

    if not locale_keys.get("en"):
        print("[FAIL] en (baseline missing or empty)")
        return False

    baseline = set(locale_keys["en"].keys())
    for locale in REQUIRED_LOCALES_WIN:
        keys = locale_keys.get(locale, {})
        errors = list(locale_errors.get(locale, []))
        present = set(keys.keys())
        missing = sorted(baseline - present)
        extra = sorted(present - baseline)
        empty = sorted(k for k, v in keys.items() if k in baseline and (v is None or str(v).strip() == ""))

        # Placeholder consistency vs English baseline
        for key in sorted(present & baseline):
            base_ph = extract_dotnet_placeholders(locale_keys["en"].get(key, ""))
            loc_ph = extract_dotnet_placeholders(keys.get(key, ""))
            if base_ph != loc_ph:
                errors.append(
                    f"Placeholder mismatch on '{key}': en={sorted(base_ph)} {locale}={sorted(loc_ph)}"
                )

        # Untranslated heuristic: identical to English for non-English locales
        # (skip brand-like short strings and keys that are intentionally same)
        if locale != "en":
            for key in sorted(present & baseline):
                en_val = (locale_keys["en"].get(key) or "").strip()
                loc_val = (keys.get(key) or "").strip()
                if not en_val or not loc_val:
                    continue
                # Skip pure symbols / very short / brand names
                if len(en_val) < 4 or en_val == loc_val and any(
                    c.isalpha() for c in en_val
                ) and not en_val.startswith("http"):
                    # Only report when the English string has letters and matches exactly;
                    # treat as soft warning recorded as error only for empty (already handled).
                    pass

        status_errors = errors + [f"Missing key: {k}" for k in missing]
        status_errors += [f"Empty value: {k}" for k in empty]
        # Extra keys are reported but do not fail the build (forward-compat)
        status_errors += [f"Extra key (not in en): {k}" for k in extra]

        if status_errors and (missing or empty or any("Duplicate" in e or "Placeholder" in e or "Invalid" in e for e in status_errors)):
            print(f"[FAIL] {locale}")
            for e in status_errors:
                if e.startswith("Extra key"):
                    continue  # informational only
                fail_msg(e)
            all_ok = False
        elif status_errors:
            # only extra keys
            print(f"[PASS] {locale}")
        else:
            print(f"[PASS] {locale}")

    return all_ok


def parse_swift_l10n(path: Path) -> tuple[dict[str, dict[str, str]], list[str]]:
    """Parse the L10n.strings dictionary from AppSupport.swift.

    Returns (key -> {lang -> value}, errors).
    Languages are stored as: english, simplifiedChinese, traditionalChinese, japanese.

    The dictionary uses Swift array/dict literal syntax with square brackets:
      private static let strings: [String: [AppLanguage: String]] = [
          "key": [ .english: "…", .simplifiedChinese: "…", … ],
          …
      ]
    """
    errors: list[str] = []
    text = path.read_text(encoding="utf-8")

    start = text.find("private static let strings:")
    if start < 0:
        return {}, ["Could not find L10n.strings dictionary in AppSupport.swift"]

    eq = text.find("=", start)
    # Outer container is '[' … ']'
    open_idx = text.find("[", eq)
    if open_idx < 0:
        return {}, ["Malformed L10n.strings dictionary"]

    depth = 0
    end = open_idx
    for i in range(open_idx, len(text)):
        c = text[i]
        if c == "[":
            depth += 1
        elif c == "]":
            depth -= 1
            if depth == 0:
                end = i
                break
    body = text[open_idx + 1 : end]

    key_pat = re.compile(r'"((?:\\.|[^"\\])+)"\s*:\s*\[', re.M)
    lang_pat = re.compile(
        r"\.(english|simplifiedChinese|traditionalChinese|japanese)\s*:\s*",
        re.M,
    )

    result: dict[str, dict[str, str]] = {}
    seen_keys: set[str] = set()

    for km in key_pat.finditer(body):
        raw_key = km.group(1)
        try:
            key = bytes(raw_key, "utf-8").decode("unicode_escape") if "\\" in raw_key else raw_key
        except Exception:
            key = raw_key
        if key in seen_keys:
            errors.append(f"Duplicate key: {key}")
            continue
        seen_keys.add(key)

        arr_start = km.end() - 1
        depth = 0
        arr_end = arr_start
        for i in range(arr_start, len(body)):
            if body[i] == "[":
                depth += 1
            elif body[i] == "]":
                depth -= 1
                if depth == 0:
                    arr_end = i
                    break
        arr_body = body[arr_start + 1 : arr_end]

        langs: dict[str, str] = {}
        for lm in lang_pat.finditer(arr_body):
            lang = lm.group(1)
            rest = arr_body[lm.end() :].lstrip()
            if rest.startswith('"'):
                i = 1
                chars: list[str] = []
                while i < len(rest):
                    ch = rest[i]
                    if ch == "\\":
                        if i + 1 < len(rest):
                            nxt = rest[i + 1]
                            escapes = {"n": "\n", "t": "\t", "r": "\r", '"': '"', "\\": "\\"}
                            chars.append(escapes.get(nxt, nxt))
                            i += 2
                            continue
                    if ch == '"':
                        break
                    chars.append(ch)
                    i += 1
                langs[lang] = "".join(chars)
            else:
                # Expression value (e.g. AppBrand.name) — treat as non-empty placeholder
                token = rest.split(",", 1)[0].split("\n", 1)[0].strip().rstrip(",")
                if token:
                    langs[lang] = f"<{token}>"

        result[key] = langs

    return result, errors


def validate_macos() -> bool:
    print("macOS localization (Swift L10n)")
    path = ROOT / "platforms" / "macos" / "ProxyManagerApp" / "AppSupport.swift"
    if not path.is_file():
        print("[FAIL] AppSupport.swift missing")
        fail_msg(f"Missing file: {path.relative_to(ROOT)}")
        return False

    data, parse_errors = parse_swift_l10n(path)
    all_ok = True
    if parse_errors:
        print("[FAIL] parse")
        for e in parse_errors:
            fail_msg(e)
        all_ok = False

    # Map internal lang names to required locale labels
    lang_map = {
        "en": "english",
        "zh-Hans": "simplifiedChinese",
        "zh-Hant": "traditionalChinese",
        "ja": "japanese",
    }

    # Baseline keys are those with an english entry
    baseline = {k for k, v in data.items() if "english" in v}
    if not baseline:
        print("[FAIL] en")
        fail_msg("No English keys found in L10n dictionary")
        return False

    for locale, internal in lang_map.items():
        errors: list[str] = []
        missing = sorted(k for k in baseline if internal not in data.get(k, {}))
        empty = sorted(
            k
            for k in baseline
            if internal in data.get(k, {}) and not (data[k][internal] or "").strip()
        )

        for key in sorted(baseline):
            if internal not in data.get(key, {}):
                continue
            en_val = data[key].get("english", "")
            loc_val = data[key].get(internal, "")
            en_ph = extract_swift_placeholders(en_val)
            loc_ph = extract_swift_placeholders(loc_val)
            if en_ph != loc_ph:
                errors.append(
                    f"Placeholder mismatch on '{key}': en={en_ph} {locale}={loc_ph}"
                )

        # Duplicate detection already in parse_errors
        status_errors = (
            [f"Missing key: {k}" for k in missing]
            + [f"Empty value: {k}" for k in empty]
            + errors
        )

        if status_errors:
            print(f"[FAIL] {locale}")
            for e in status_errors:
                fail_msg(e)
            all_ok = False
        else:
            print(f"[PASS] {locale}")

    return all_ok


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate ProxyManagerApp localizations")
    parser.add_argument(
        "--platform",
        choices=("all", "windows", "macos"),
        default="all",
        help="Which platform resources to validate (default: all)",
    )
    args = parser.parse_args()

    print("Localization validation")
    print()

    ok = True
    if args.platform in ("all", "windows"):
        if not validate_windows():
            ok = False
        print()
    if args.platform in ("all", "macos"):
        if not validate_macos():
            ok = False
        print()

    if ok:
        print("Result: PASSED")
        return 0
    print("Result: FAILED")
    return 1


if __name__ == "__main__":
    sys.exit(main())
