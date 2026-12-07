#!/usr/bin/env python3
"""String Catalog check (spec §9, "Languages").

1. Every key has `ru` and `en` translations with state `translated`
   (for plurals: ru — one/few/many/other, en — one/other).
2. Format placeholders (%@, %lld, …) in every translation and every plural
   variant match the key: same kinds, same count; positional indices 1…n.
3. English values contain no Cyrillic; Russian values contain Cyrillic, except
   a short list of technical terms that stay in English.
4. Fixed terms from spec §10.1 (state names, ring units) have the agreed wording.
5. If a DerivedData path is given: every key the compiler extracted
   from code (*.stringsdata, Localizable table) is in the catalog,
   and every catalog key is used in code.

Usage: check_strings.py [DerivedData]
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
CATALOGS = [ROOT / "Shared" / "Localizable.xcstrings", ROOT / "Shared" / "InfoPlist.xcstrings"]
LANGUAGES = {"ru": {"one", "few", "many", "other"}, "en": {"one", "other"}}

PLACEHOLDER = re.compile(r"%(?:(\d+)\$)?(lld|ld|d|@|f|%)")
CYRILLIC = re.compile("[Ѐ-ӿ]")

# Russian values that are the same English technical term on purpose.
SAME_IN_RUSSIAN = {"App Group", "Bundle ID", "Team ID", "Live Activity"}

# Spec §10.1: state names and short ring captions. key -> (en, ru)
GLOSSARY = {
    "Up next": ("Up next", "Скоро"),
    "Now": ("Now", "Сейчас"),
    "Break": ("Break", "Перемена"),
    "Last": ("Last", "Последний"),
    "Done": ("Done", "Конец дня"),
    "Day off": ("Day off", "Выходной"),
    "Holidays": ("Holidays", "Каникулы"),
    "Changed": ("Changed", "Замена"),
    "Zero period": ("Zero period", "Нулевой урок"),
    "cancelled": ("cancelled", "отменён"),
    "added": ("added", "новый"),
    "Free": ("Free", "Свобода"),
    "min": ("min", "мин"),
    "h:min": ("h:min", "ч:мин"),
    "left": ("left", "осталось"),
}


def leaves(node, where):
    """(where, value) for every stringUnit under a localization; problems for broken nodes."""
    if "stringUnit" in node:
        return [(where, node["stringUnit"])], []
    if "variations" in node:
        found, problems = [], []
        for kind, variants in node["variations"].items():
            for name, child in variants.items():
                more, bad = leaves(child, f"{where}/{kind}.{name}")
                found += more
                problems += bad
        return found, problems
    return [], [f"{where}: no stringUnit"]


def placeholders(text):
    """Sorted placeholder kinds (without positions) and the positional indices used."""
    kinds, positions = [], []
    for position, kind in PLACEHOLDER.findall(text):
        if kind == "%":
            continue
        kinds.append("lld" if kind in ("lld", "ld", "d") else kind)
        if position:
            positions.append(int(position))
    return sorted(kinds), positions


def check_catalog(path):
    data = json.loads(path.read_text(encoding="utf-8"))
    problems = []
    for key, entry in data["strings"].items():
        if entry.get("shouldTranslate") is False:
            continue
        localizations = entry.get("localizations", {})
        key_kinds, _ = placeholders(key)
        for language, plural_forms in LANGUAGES.items():
            node = localizations.get(language)
            where = f"{path.name} [{language}] {key!r}"
            if node is None:
                problems.append(f"{where}: missing translation")
                continue
            plural = node.get("variations", {}).get("plural")
            if plural is not None and set(plural) != plural_forms:
                problems.append(f"{where}: plural forms {sorted(plural)} != {sorted(plural_forms)}")
            units, bad = leaves(node, where)
            problems += bad
            for unit_where, unit in units:
                value = unit.get("value") or ""
                if unit.get("state") != "translated":
                    problems.append(f"{unit_where}: state is {unit.get('state')!r}")
                if not value:
                    problems.append(f"{unit_where}: empty value")
                    continue
                kinds, positions = placeholders(value)
                if path.name == "Localizable.xcstrings" and kinds != key_kinds:
                    problems.append(f"{unit_where}: placeholders {kinds} != key {key_kinds}: {value!r}")
                if positions and sorted(positions) != list(range(1, len(positions) + 1)):
                    problems.append(f"{unit_where}: positional placeholders {positions} are not 1…{len(positions)}")
                if language == "en" and CYRILLIC.search(value):
                    problems.append(f"{unit_where}: Cyrillic in the English value: {value!r}")
                if language == "ru" and not CYRILLIC.search(value) and value not in SAME_IN_RUSSIAN:
                    problems.append(f"{unit_where}: Russian value has no Cyrillic: {value!r}")
        if key in GLOSSARY:
            for language, expected in zip(("en", "ru"), GLOSSARY[key]):
                unit = localizations.get(language, {}).get("stringUnit", {})
                if unit.get("value") != expected:
                    problems.append(f"{path.name} [{language}] {key!r}: spec §10.1 term is {expected!r}, "
                                    f"catalog has {unit.get('value')!r}")
    if path.name == "Localizable.xcstrings":
        for key in GLOSSARY:
            if key not in data["strings"]:
                problems.append(f"{path.name}: spec §10.1 term {key!r} is missing")
    return data, problems


def extracted_keys(derived_data):
    keys = {}
    for file in pathlib.Path(derived_data).rglob("*.stringsdata"):
        try:
            data = json.loads(file.read_text(encoding="utf-8"))
        except (ValueError, UnicodeDecodeError) as error:
            print(f"warning: can't read {file}: {error}")
            continue
        source = pathlib.Path(data.get("source", str(file))).name
        for entry in data.get("tables", {}).get("Localizable", []):
            keys.setdefault(entry["key"], set()).add(source)
    return keys


def main():
    problems = []
    localizable = None
    for path in CATALOGS:
        data, found = check_catalog(path)
        problems += found
        if path.name == "Localizable.xcstrings":
            localizable = data
        print(f"{path.name}: {len(data['strings'])} keys")

    if len(sys.argv) > 1:
        keys = extracted_keys(sys.argv[1])
        print(f"extracted from code: {len(keys)} keys")
        if not keys:
            problems.append("no *.stringsdata found: was SWIFT_EMIT_LOC_STRINGS on?")
        for key, sources in sorted(keys.items()):
            if key not in localizable["strings"]:
                problems.append(f"not in Localizable.xcstrings: {key!r} (used in {', '.join(sorted(sources))})")
        if keys:
            unused = sorted(set(localizable["strings"]) - set(keys))
            for key in unused:
                problems.append(f"Localizable.xcstrings: key is not used in code, remove it: {key!r}")

    for problem in problems:
        print(f"::error::{problem}")
    if problems:
        print(f"{len(problems)} problem(s)")
        sys.exit(1)
    print("String catalogs OK")


if __name__ == "__main__":
    main()
