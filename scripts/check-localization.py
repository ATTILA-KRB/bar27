#!/usr/bin/env python3
"""Checks the Bar27/Resources/Localizable.xcstrings catalog.

- the source language is English, and each key is its own English text (for a plural entry,
  the key is the "other" form);
- every entry has a non-empty en and fr translation (or plural variations);
- format specifiers (%@, %lld...) are the same, in the same order, in the key and in every
  translation;
- every localizable string literal in the code (String(localized:), Text, Button, Toggle,
  Picker, TableColumn, Label, LabeledContent, confirmationDialog) has an entry.
"""
import json, pathlib, re, sys

root = pathlib.Path(__file__).resolve().parent.parent
catalog = json.loads((root / "Bar27/Resources/Localizable.xcstrings").read_text())
strings = catalog["strings"]
errors = []
SPEC = re.compile(r"%(?:\d+\$)?(?:lld|ld|d|@|f)")


def specs(text):
    """Format specifiers in order: a translation must not reorder the arguments."""
    return [re.sub(r"\d+\$", "", s) for s in SPEC.findall(text)]


def leaf_values(entry):
    """Values (per language) of an entry, plurals included."""
    out = {}
    for lang, loc in entry.get("localizations", {}).items():
        if "stringUnit" in loc:
            out[lang] = [loc["stringUnit"].get("value", "")]
        elif "variations" in loc:
            vals = []
            for kind in loc["variations"].values():
                vals += [v["stringUnit"].get("value", "") for v in kind.values()]
            out[lang] = vals
    return out


if catalog.get("sourceLanguage") != "en":
    errors.append(f"sourceLanguage is {catalog.get('sourceLanguage')!r}, expected 'en'")

for key, entry in strings.items():
    values = leaf_values(entry)
    if values.get("en") and key not in values["en"]:
        errors.append(f"{key!r}: the English value differs from the key ({values['en']!r})")
    for lang in ("fr", "en"):
        if not values.get(lang) or not all(v.strip() for v in values[lang]):
            errors.append(f"{key!r}: missing {lang} translation")
            continue
        for v in values[lang]:
            if specs(v) != specs(key):
                errors.append(f"{key!r}: format specifiers differ in {lang} ({v!r})")

# --- String literals in the code ------------------------------------------------------
CALL = re.compile(r'(?:String\(localized:|\b(?:Text|Toggle|Button|Picker|TableColumn|Label|LabeledContent|confirmationDialog)\()\s*"')


def read_literal(src, i):
    """Reads a literal starting right after its opening quote; returns (normalized key, end)."""
    out, depth = [], 0
    while i < len(src):
        c = src[i]
        if c == "\\" and src[i + 1] == "(":
            out.append("%")
            i += 2
            depth = 1
            while depth:  # interpolation, with nested strings
                c = src[i]
                if c == '"':
                    _, i = read_literal(src, i + 1)
                    continue
                depth += (c == "(") - (c == ")")
                i += 1
            continue
        if c == "\\":
            out.append(src[i:i + 2].encode().decode("unicode_escape") if src[i + 1] in '"\\' else src[i:i + 2])
            i += 2
            continue
        if c == '"':
            return "".join(out), i + 1
        out.append(c)
        i += 1
    return "".join(out), i


normalized = {SPEC.sub("%", k): k for k in strings}
for path in sorted((root / "Bar27").rglob("*.swift")):
    src = path.read_text()
    for m in CALL.finditer(src):
        key, _ = read_literal(src, m.end())
        if not re.search(r"[A-Za-zÀ-ÿ]", key.replace("%", "")):
            continue  # empty, a symbol or a bare interpolation
        if key not in normalized:
            line = src.count("\n", 0, m.start()) + 1
            errors.append(f"{path.relative_to(root)}:{line}: {key!r} is not in the catalog")

if errors:
    print("\n".join(errors))
    sys.exit(1)
print(f"localization: {len(strings)} entries, en and fr complete")
