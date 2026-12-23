#!/usr/bin/env python3
"""What Atajos shows of each action never names Apple's products (App Store: ITMS-90626).

Usage: python3 Tools/check-intents.py <Centavo.app>

App Store Connect turns the build down after the upload, by email, when an App Intent's title
or description says «Apple», «Siri» or «iPhone». This reads the compiled metadata of the app
and its extensions, with each language's translation, and exits 1 naming the text. «Wallet» is fine.
"""

import json
import plistlib
import re
import sys
from pathlib import Path

NAMES = re.compile(r"\b(apple|siri|iphone|ipad|ios)\b", re.IGNORECASE)

app = Path(sys.argv[1])
bundles = [b for b in [app, *app.glob("PlugIns/*.appex")] if (b / "Metadata.appintents").is_dir()]
problems, seen = [], 0
for bundle in bundles:
    tables = {}
    for path in bundle.glob("*.lproj/Localizable.strings"):
        tables[path.parent.stem] = plistlib.loads(path.read_bytes())
    for path in bundle.glob("Metadata.appintents/*.actionsdata"):
        for name, action in json.loads(path.read_text())["actions"].items():
            described = (action.get("descriptionMetadata") or {}).get("descriptionText") or {}
            for key in filter(None, [(action.get("title") or {}).get("key"), described.get("key")]):
                seen += 1
                for text in {key, *(str(table.get(key, key)) for table in tables.values())}:
                    if NAMES.search(text):
                        problems.append(f"{bundle.name} · {name}: «{text}»")
if not seen:
    sys.exit("check-intents: no encontré acciones de Atajos en la app; ¿es la ruta correcta?")
if problems:
    sys.exit("check-intents: App Store rechaza estos textos por nombrar a Apple:\n  " + "\n  ".join(problems))
print(f"check-intents: OK ({seen} textos)")
