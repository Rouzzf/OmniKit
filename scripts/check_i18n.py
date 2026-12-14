#!/usr/bin/env python3
"""OmniKit i18n verification & unwrapped CJK linter for CI."""

from __future__ import annotations

import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RESOURCES_DIR = ROOT / "Sources" / "OmniKitCore" / "Resources"
SOURCES_DIR = ROOT / "Sources"
LOCALES = ["zh-Hans", "zh-Hant", "en", "ja", "ko", "es"]
INFOPLIST_KEYS = {
    "NSScreenCaptureUsageDescription",
    "NSMicrophoneUsageDescription",
    "NSAppleEventsUsageDescription",
    "NSCalendarsFullAccessUsageDescription",
    "NSCalendarsUsageDescription",
}

CJK_RE = re.compile(r"[\u4e00-\u9fff]")
FMT_RE = re.compile(r"%(?:\d+\$)?(?:ll|l)?(?:\.\d+)?[@dfu]")
INTERP_RE = re.compile(r"\\\(")
# Files where Simplified Chinese literals are intentionally part of canonical data/test fixtures
# or translated at the display layer to preserve deterministic unit tests across CI locales.
DATA_WHITELIST_PATHS = {
    "Sources/OmniKitCore/Engines/CalendarMeetingEngine.swift",
    "Sources/OmniKitCore/Engines/MockDataEngine.swift",
    "Sources/OmniKitCore/Engines/FuzzySearch.swift",
    "Sources/OmniKitCore/Engines/OmniL10n.swift",
    "Sources/OmniKitCore/Engines/NetworkDiagnosticsEngine.swift",
    "Sources/OmniKitCore/Engines/NetworkTrafficEngine.swift",
    "Sources/OmniKitCore/Engines/SystemCleanerEngine.swift",
    "Sources/OmniKitCore/Engines/InputSourceEngine.swift",
    "Sources/OmniKitCore/Engines/LocalSearchEngine.swift",
    "Sources/OmniKitCore/Engines/ScriptCommandEngine.swift",
    "Sources/OmniKitCore/Engines/RightClickHelperEngine.swift",
    "Sources/OmniKitCore/Engines/LANShareEngine.swift",
    "Sources/OmniKitCore/Engines/RolePresetEngine.swift",
    "Sources/OmniKitCore/Engines/CommandIntentRouter.swift",
    "Sources/OmniKitCore/Models/OmniModule.swift",
    "Sources/OmniKit/App/PreviewSnapshotRenderer.swift",
}


def strip_comments(text: str) -> str:
    out: list[str] = []
    i = 0
    n = len(text)
    in_str = False
    while i < n:
        ch = text[i]
        if in_str:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(text[i + 1])
                i += 2
                continue
            if ch == '"':
                in_str = False
            i += 1
            continue
        if ch == '"':
            in_str = True
            out.append(ch)
            i += 1
            continue
        if ch == "/" and i + 1 < n and text[i + 1] == "/":
            while i < n and text[i] != "\n":
                i += 1
            continue
        if ch == "/" and i + 1 < n and text[i + 1] == "*":
            i += 2
            while i + 1 < n and not (text[i] == "*" and text[i + 1] == "/"):
                if text[i] == "\n":
                    out.append("\n")
                i += 1
            i += 2
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def parse_strings_file(path: Path) -> dict[str, str]:
    raw = strip_comments(path.read_text(encoding="utf-8"))
    result: dict[str, str] = {}
    i = 0
    n = len(raw)

    def read_quoted() -> str:
        nonlocal i
        assert raw[i] == '"'
        i += 1
        chars: list[str] = []
        while i < n:
            c = raw[i]
            if c == "\\" and i + 1 < n:
                nxt = raw[i + 1]
                if nxt == "n":
                    chars.append("\n")
                elif nxt == "t":
                    chars.append("\t")
                elif nxt == "r":
                    chars.append("\r")
                else:
                    chars.append(nxt)
                i += 2
                continue
            if c == '"':
                i += 1
                return "".join(chars)
            chars.append(c)
            i += 1
        raise ValueError(f"Unterminated string literal in {path}")

    while i < n:
        while i < n and raw[i].isspace():
            i += 1
        if i >= n:
            break
        if raw[i] != '"':
            raise ValueError(f"Unexpected char {raw[i]!r} in {path} at offset {i}")
        key = read_quoted()
        while i < n and raw[i].isspace():
            i += 1
        if i >= n or raw[i] != "=":
            raise ValueError(f"Expected '=' after key {key!r} in {path}")
        i += 1
        while i < n and raw[i].isspace():
            i += 1
        if i >= n or raw[i] != '"':
            raise ValueError(f"Expected quoted value for key {key!r} in {path}")
        val = read_quoted()
        while i < n and raw[i].isspace():
            i += 1
        if i >= n or raw[i] != ";":
            raise ValueError(f"Expected ';' after value for key {key!r} in {path}")
        i += 1
        result[key] = val
    return result


def format_signature(s: str) -> list[str]:
    clean = s.replace("%%", "")
    tokens = FMT_RE.findall(clean)
    # Normalize positional (%1$@, %2$@) vs sequential (%@, %@) placeholders so reordered translations match.
    positional: dict[int, str] = {}
    sequential: list[str] = []
    for tok in tokens:
        m = re.match(r"^%(\d)\$(.+)$", tok)
        if m:
            positional[int(m.group(1))] = f"%{m.group(2)}"
        else:
            sequential.append(tok)
    if positional and not sequential:
        return [positional[idx] for idx in sorted(positional)]
    return tokens


def extract_code_strings() -> tuple[set[str], list[str]]:
    referenced_keys: set[str] = set()
    unwrapped_hits: list[str] = []

    loc_call_re = re.compile(r'(?:OmniL10n\.(?:loc|locf|tr)|(?:appState\.)?\bt)\(\s*"((?:[^"\\]|\\.)*)"')
    enum_case_re = re.compile(r'^\s*case\s+[A-Za-z0-9_,\s]+=\s*"(?:[^"\\]|\\.)*"')
    predicate_re = re.compile(
        r'(?:==|!=|\.(?:contains|hasPrefix|hasSuffix|dropFirst|dropLast|components\(separatedBy:|range\(of:))\s*\(?\s*"(?:[^"\\]|\\.)*"'
    )

    for swift_file in sorted(SOURCES_DIR.rglob("*.swift")):
        rel = swift_file.relative_to(ROOT).as_posix()
        raw = swift_file.read_text(encoding="utf-8")
        cleaned = strip_comments(raw)

        for m in loc_call_re.finditer(cleaned):
            lit = m.group(1)
            if INTERP_RE.search(lit):
                unwrapped_hits.append(f"{rel}: interpolated key inside OmniL10n call: \"{lit}\"")
            else:
                decoded = (
                    lit.replace('\\"', '"')
                    .replace("\\n", "\n")
                    .replace("\\t", "\t")
                    .replace("\\\\", "\\")
                )
                referenced_keys.add(decoded)

        if rel in DATA_WHITELIST_PATHS:
            continue

        for lineno, line in enumerate(cleaned.splitlines(), 1):
            if not CJK_RE.search(line):
                continue
            if enum_case_re.match(line):
                continue
            # Check string literals on this line outside OmniL10n/t calls and canonical equality/prefix checks
            stripped_line = loc_call_re.sub("", line)
            stripped_line = predicate_re.sub("", stripped_line)
            if CJK_RE.search(stripped_line):
                unwrapped_hits.append(f"{rel}:{lineno}: {line.strip()[:120]}")

    return referenced_keys, unwrapped_hits


def main() -> int:
    errors: list[str] = []

    # 1. Check InfoPlist.strings for all 6 locales
    for loc in LOCALES:
        p = RESOURCES_DIR / f"{loc}.lproj" / "InfoPlist.strings"
        if not p.exists():
            errors.append(f"Missing InfoPlist.strings for {loc}: {p}")
            continue
        try:
            tbl = parse_strings_file(p)
            missing = INFOPLIST_KEYS - set(tbl.keys())
            if missing:
                errors.append(f"InfoPlist.strings ({loc}) missing keys: {sorted(missing)}")
            empty = [k for k, v in tbl.items() if not v.strip()]
            if empty:
                errors.append(f"InfoPlist.strings ({loc}) empty values: {empty}")
        except Exception as exc:
            errors.append(f"InfoPlist.strings ({loc}) parse error: {exc}")

    # 2. Check Localizable.strings parity & format specifiers
    tables: dict[str, dict[str, str]] = {}
    for loc in LOCALES:
        p = RESOURCES_DIR / f"{loc}.lproj" / "Localizable.strings"
        if not p.exists():
            errors.append(f"Missing Localizable.strings for {loc}: {p}")
            continue
        try:
            tables[loc] = parse_strings_file(p)
        except Exception as exc:
            errors.append(f"Localizable.strings ({loc}) parse error: {exc}")

    if len(tables) == len(LOCALES):
        base_keys = set(tables["en"].keys())
        for loc in LOCALES:
            loc_keys = set(tables[loc].keys())
            missing = base_keys - loc_keys
            extra = loc_keys - base_keys
            if missing:
                errors.append(f"{loc} missing {len(missing)} keys (e.g. {sorted(missing)[:5]})")
            if extra:
                errors.append(f"{loc} has {len(extra)} extra keys (e.g. {sorted(extra)[:5]})")
            empty = [k for k, v in tables[loc].items() if not v.strip()]
            if empty:
                errors.append(f"{loc} has {len(empty)} empty values (e.g. {empty[:5]})")

        for key in sorted(base_keys):
            en_sig = format_signature(tables["en"].get(key, ""))
            for loc in LOCALES:
                if key not in tables[loc]:
                    continue
                loc_sig = format_signature(tables[loc][key])
                if loc_sig != en_sig:
                    errors.append(f"Format mismatch for key {key!r} in {loc}: {loc_sig} != {en_sig}")

        refs, unwrapped = extract_code_strings()
        missing_refs = sorted(refs - base_keys)
        if missing_refs:
            errors.append(f"{len(missing_refs)} code keys missing from catalogs (e.g. {missing_refs[:8]})")
        for hit in unwrapped:
            errors.append(f"Unwrapped CJK in UI/Core: {hit}")

    strict = "--strict" in sys.argv
    if errors:
        print(f"i18n check found {len(errors)} issue(s):")
        for err in errors[:80]:
            print(f"  - {err}")
        if len(errors) > 80:
            print(f"  ... and {len(errors) - 80} more")
        return 1 if strict or len(errors) > 0 else 0

    print(f"i18n OK: {len(LOCALES)} locales ({', '.join(LOCALES)}), {len(tables['en'])} keys, 0 unwrapped UI strings.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
