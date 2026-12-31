#!/usr/bin/env python3
"""Builds App/Localizable.xcstrings and Widgets/Localizable.xcstrings from Strings/*.json.

Each file of Strings/ is {"English key": "French", ...}. A plural is
{"%lld days left": {"en": {"one": "%lld day left", "other": "%lld days left"},
                    "fr": {"one": "%lld jour restant", "other": "%lld jours restants"}}}.
Two files may share a key only with the same value. `--check` also reads the Swift
sources and lists the literal keys with no translation.
"""
import json, re, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def unit(text):
    return {"stringUnit": {"state": "translated", "value": text}}


def entry(value):
    if isinstance(value, str):
        return {"localizations": {"fr": unit(value)}}
    return {"localizations": {
        lang: {"variations": {"plural": {n: unit(t) for n, t in forms.items()}}} if isinstance(forms, dict) else unit(forms)
        for lang, forms in value.items()}}


strings, origin = {}, {}
for path in sorted((ROOT / "Strings").glob("*.json")):
    for key, value in json.loads(path.read_text()).items():
        if key in strings and strings[key] != value:
            sys.exit(f"{path.name} and {origin[key]} disagree on {key!r}")
        strings[key], origin[key] = value, path.name
catalog = {"sourceLanguage": "en", "version": "1.0", "strings": {k: entry(v) for k, v in sorted(strings.items())}}
for target in ("App", "Widgets"):
    (ROOT / target / "Localizable.xcstrings").write_text(json.dumps(catalog, ensure_ascii=False, indent=1) + "\n")
print(f"{len(strings)} strings")

if "--check" in sys.argv:
    literal = r'"((?:[^"\\]|\\.)*)"'
    call = re.compile(r'(?:\b(?:Text|Label|Button|Section|Toggle|Picker|Tab|Link|LabeledContent|ContentUnavailableView|TextField|Stepper|Menu|DatePicker|LocalizedStringResource|LocalizedStringKey|IntentDescription)\(|localized: |navigationTitle\(|accessibilityLabel\(|accessibilityHint\(|configurationDisplayName\(|description\(|LocalizedStringResource = )' + literal)
    shape = lambda s: re.sub(r"\\\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)|%(?:\d+\$)?(?:lld|@|d|lf)", "%", s)
    known = {shape(k) for k in strings}
    missing = sorted({(shape(m), str(p.relative_to(ROOT))) for d in ("App", "Widgets", "Shared") for p in (ROOT / d).rglob("*.swift")
                      for m in call.findall(p.read_text()) if m and re.search(r"[A-Za-z]{2}", shape(m)) and shape(m.replace('\\"', '"')) not in known})
    for key, file in missing:
        print(f"missing: {key!r} in {file}")
    sys.exit(bool(missing))
