#!/usr/bin/env python3
"""List the strings Xcode extracted that have no English translation.

Reads the .xliff files that `xcodebuild -exportLocalizations -exportLanguage en`
writes, and prints every translation unit without an English target, grouped
by file. Exits with 1 when any is missing, so the CI job shows it.
"""
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

NS = {"x": "urn:oasis:names:tc:xliff:document:1.2"}
root = Path(sys.argv[1])
missing = 0
total = 0
for xliff in sorted(root.rglob("*.xliff")):
    for file in ET.parse(xliff).getroot().findall("x:file", NS):
        origin = file.get("original", "?")
        for unit in file.iter("{urn:oasis:names:tc:xliff:document:1.2}trans-unit"):
            if unit.get("translate") == "no":
                continue
            total += 1
            source = unit.findtext("x:source", default="", namespaces=NS)
            target = unit.find("x:target", NS)
            state = target.get("state") if target is not None else None
            if target is None or not (target.text or "").strip() or state in ("new", "needs-translation"):
                missing += 1
                note = unit.findtext("x:note", default="", namespaces=NS)
                print(f"::warning::{Path(origin).name} — Sans anglais : {source!r}" + (f" ({note})" if note else ""))
print(f"{total} textes extraits, {missing} sans traduction anglaise.")
sys.exit(1 if missing else 0)
