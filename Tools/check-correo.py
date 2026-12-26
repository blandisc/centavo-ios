#!/usr/bin/env python3
"""El correo de contacto vive en una sola línea (Report.address). Falla si hay otro correo escrito en la app, en
español o en inglés. Con --final (lo corre testflight.sh) falla también si todavía es el provisional de Yahoo."""
import re
import sys
from pathlib import Path

HOME = Path("Centavo/Model/Report.swift")
ROOTS = ["Centavo", "CentavoWidgets", "Packages/CentavoCore/Sources"]
KINDS = {".swift", ".xcstrings", ".strings", ".plist", ".json", ".xcprivacy", ".html", ".md"}
MAIL = re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+")

bad = []
for root in ROOTS:
    for path in sorted(Path(root).rglob("*")):
        if path.suffix not in KINDS or not path.is_file():
            continue
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            if path != HOME and MAIL.search(line):
                bad.append(f"{path}:{number}: hay un correo escrito aquí; usa Report.address")
            if "--final" in sys.argv and "yahoo" in line.lower():
                bad.append(f"{path}:{number}: sigue el correo provisional de Yahoo")
if len(MAIL.findall(HOME.read_text(encoding="utf-8"))) != 1:
    bad.append(f"{HOME}: el correo de contacto debe estar una sola vez")
print("\n".join(bad) if bad else "check-correo: OK")
sys.exit(1 if bad else 0)
