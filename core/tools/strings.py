#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Android texts from the iOS String Catalogs – one translation for both apps.

Reads PitPatBridge/, PitPatBridgeWatch/ and PitPatBridgeWidgets/ Localizable.xcstrings (German source keys,
7 languages) and writes android/src/main/assets/strings/<lang>.json: {german key: text or {plural forms}}.
Format specifiers become Java ones (%lld → %d, %@ → %s). Android code looks texts up by the same German
key as Swift (`t("Beenden")`). Also lists keys the Android code uses that no catalog has (`--check`).

    python3 core/tools/strings.py [--check]
"""
import json, os, re, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
CATALOGS = ["PitPatBridge/Localizable.xcstrings", "PitPatBridgeWatch/Localizable.xcstrings", "PitPatBridgeWidgets/Localizable.xcstrings"]
LANGS = ["de", "en", "fr", "es", "it", "nl", "pl"]
OUT = os.path.join(ROOT, "android/src/main/assets/strings")


def java(s):
    s = re.sub(r"%(\d+\$)?ll?d", lambda m: "%" + (m.group(1) or "") + "d", s)
    s = re.sub(r"%(\d+\$)?@", lambda m: "%" + (m.group(1) or "") + "s", s)
    return s


def value(loc):
    subs = loc.get("substitutions")
    if subs and "stringUnit" in loc:
        # One plural substitution (`%#@n@`): becomes a plural table chosen by argument `_arg`.
        # ponytail: one substitution per text, the catalog has no text with two
        (name, sub), = subs.items()
        arg, base = sub["argNum"], loc["stringUnit"]["value"]
        forms = {k: java(base.replace(f"%#@{name}@", v["stringUnit"]["value"].replace("%arg", f"%{arg}$" + sub["formatSpecifier"])))
                 for k, v in sub["variations"]["plural"].items()}
        return {**forms, "_arg": arg}
    if "stringUnit" in loc:
        return java(loc["stringUnit"]["value"])
    plural = loc.get("variations", {}).get("plural")
    if plural:
        return {k: java(v["stringUnit"]["value"]) for k, v in plural.items()}
    return None


# Same app, other platform: Apple names in the texts become their Android counterparts (values only, keys stay).
PLATFORM = {
    "de": [("Apple Health", "Health Connect"), ("Apple Watch", "Smartwatch"), ("iPhones", "Handys"), ("iPhone", "Handy"),
           ("iPads", "Tablets"), ("iPad", "Tablet"), ("App Store", "Play Store")],
    "en": [("Apple Health", "Health Connect"), ("Apple Watch", "Smartwatch"), ("iPhone", "phone"), ("iPad", "tablet"), ("App Store", "Play Store")],
    "fr": [("Apple Santé", "Health Connect"), ("Apple Health", "Health Connect"), ("Apple Watch", "montre"), ("iPhone", "téléphone"),
           ("iPad", "tablette"), ("App Store", "Play Store")],
    "es": [("Apple Salud", "Health Connect"), ("Apple Health", "Health Connect"), ("Apple Watch", "reloj"), ("iPhone", "móvil"),
           ("iPad", "tableta"), ("App Store", "Play Store")],
    "it": [("Apple Salute", "Health Connect"), ("Apple Health", "Health Connect"), ("Apple Watch", "smartwatch"), ("iPhone", "telefono"),
           ("iPad", "tablet"), ("App Store", "Play Store")],
    "nl": [("Apple Gezondheid", "Health Connect"), ("Apple Health", "Health Connect"), ("Apple Watch", "smartwatch"), ("iPhone", "telefoon"),
           ("iPad", "tablet"), ("App Store", "Play Store")],
    "pl": [("Apple Zdrowie", "Health Connect"), ("Apple Health", "Health Connect"), ("Apple Watch", "smartwatch"), ("iPhone", "telefon"),
           ("iPad", "tablet"), ("App Store", "Play Store")],
}


def android(lang, v):
    if isinstance(v, dict):
        return {k: android(lang, x) if isinstance(x, str) else x for k, x in v.items()}
    for a, b in PLATFORM[lang]:
        v = v.replace(a, b)
    return v


tables = {l: {} for l in LANGS}
for cat in CATALOGS:
    for key, entry in json.load(open(os.path.join(ROOT, cat)))["strings"].items():
        if not key:
            continue
        locs = entry.get("localizations", {})
        for l in LANGS:
            v = value(locs[l]) if l in locs else None
            if v is None and (l == "de" or key.startswith("Apple ")):
                v = java(key)              # German is the source: the key itself (and product names need no translation)
            if v is not None:
                tables[l].setdefault(java(key), android(l, v))

# Android-only texts (no iOS counterpart, e.g. Wear OS, Play), same 7 languages: android/strings-extra.json
extra = os.path.join(ROOT, "android/strings-extra.json")
if os.path.exists(extra):
    for key, langs in json.load(open(extra)).items():
        for l in LANGS:
            tables[l].setdefault(key, langs.get(l, langs.get("en", key)) if l != "de" else langs.get("de", key))

os.makedirs(OUT, exist_ok=True)
for l, t in tables.items():
    with open(os.path.join(OUT, f"{l}.json"), "w") as f:
        json.dump(t, f, ensure_ascii=False, indent=0, sort_keys=True)
print({l: len(t) for l, t in tables.items()})

if "--check" in sys.argv:
    used = set()
    for dirpath, _, files in os.walk(os.path.join(ROOT, "android/src")):
        for fn in files:
            if fn.endswith(".kt"):
                text = open(os.path.join(dirpath, fn)).read()
                used |= set(re.findall(r'\bt\("((?:[^"\\]|\\.)*)"', text))
    missing = sorted(k for k in used if k.replace("\\n", "\n") not in tables["de"])
    print(f"{len(missing)} keys used on Android but missing in the catalogs (shown in German everywhere):")
    for k in missing:
        print("  ", k)
