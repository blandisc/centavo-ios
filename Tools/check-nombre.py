#!/usr/bin/env python3
"""The app is «Al día» wherever a person reads its name (owner, 2026-12-23).

Usage: python3 Tools/check-nombre.py      (Tools/verify.sh and the CI; needs no build)

«Centavo» stays as the internal name: identifiers, the URL scheme, the app group, the keychain and the
folders keep it, because changing one would lose data or the Wallet automation. This looks where it can
be read: the String Catalogs in both languages, the Info.plist names and permission texts, the text in
the Swift code, the armed shortcut and the READMEs (outside `code`). «centavo» in lowercase is the coin.
"""

import glob
import json
import os
import plistlib
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NAME = "Al día"
OLD = re.compile(r"\b(?:Centavo|CENTAVO)\b")
INTERNAL_KEYS = re.compile(r"Identifier|URLSchemes|URLName|Executable|Commit|KeychainGroup")
CODE = re.compile(r"```.*?```|`[^`\n]*`|<[^>]*>|\]\([^)]*\)", re.S)

problems = []


def flag(where, text):
    problems.append(f"{where}: {' '.join(str(text).split())[:160]}")


def files(*patterns):
    for pattern in patterns:
        yield from sorted(glob.glob(os.path.join(ROOT, pattern), recursive=True))


def short(path):
    return os.path.relpath(path, ROOT)


def strings_in(node):
    if isinstance(node, dict):
        for key, value in node.items():
            if key != "comment":
                yield from strings_in(value)
    elif isinstance(node, list):
        for value in node:
            yield from strings_in(value)
    elif isinstance(node, str):
        yield node


def named_values(node, path=""):
    if isinstance(node, dict):
        for key, value in node.items():
            yield from named_values(value, f"{path}.{key}" if path else key)
    elif isinstance(node, list):
        for value in node:
            yield from named_values(value, path)
    elif isinstance(node, str):
        yield path, node


def main():
    looked = 0
    for path in files("Centavo/**/*.xcstrings", "CentavoWidgets/**/*.xcstrings"):
        with open(path, encoding="utf-8") as f:
            for key, entry in json.load(f)["strings"].items():
                looked += 1
                for text in {key, *strings_in(entry)}:
                    if OLD.search(text):
                        flag(short(path), text)

    # The app's own goes by language: Xcode writes the target's name over the one in its Info.plist.
    with open(os.path.join(ROOT, "Centavo/Resources/InfoPlist.xcstrings"), encoding="utf-8") as f:
        names = json.load(f)["strings"]
    for key in ("CFBundleDisplayName", "CFBundleName"):
        for language in ("es", "en"):
            unit = names.get(key, {}).get("localizations", {}).get(language, {}).get("stringUnit", {})
            if unit.get("value") != NAME:
                flag("Centavo/Resources/InfoPlist.xcstrings", f"{key} en «{language}» no es «{NAME}»")

    for path in files("Centavo/Info.plist", "CentavoWidgets/Info.plist", "Tools/atajo/*.plist"):
        with open(path, "rb") as f:
            info = plistlib.load(f)
        # Without it iOS falls back on the target's name, the internal one.
        if short(path).startswith("CentavoWidgets") and info.get("CFBundleName") != NAME:
            flag(short(path), f"CFBundleName no es «{NAME}»")
        for key, value in named_values(info):
            looked += 1
            if OLD.search(value) and not INTERNAL_KEYS.search(key):
                flag(f"{short(path)} {key}", value)

    with open(os.path.join(ROOT, "project.yml"), encoding="utf-8") as f:
        project = f.read()
    for line in re.findall(r"^\s*((?:INFOPLIST_KEY_|CFBundle(?:Display)?Name).*)$", project, re.M):
        looked += 1
        if OLD.search(line):
            flag("project.yml", line)

    for path in files("Centavo/**/*.swift", "CentavoWidgets/**/*.swift", "Packages/CentavoCore/Sources/**/*.swift"):
        with open(path, encoding="utf-8") as f:
            for number, line in enumerate(f, 1):
                looked += 1
                # Alone it is never code (`CentavoApp`, `CentavoCore` are other words): it is text.
                if not line.lstrip().startswith("//") and OLD.search(line):
                    flag(f"{short(path)}:{number}", line)

    for path in files("README*.md"):
        with open(path, encoding="utf-8") as f:
            for line in CODE.sub("", f.read()).splitlines():
                looked += 1
                if OLD.search(line):
                    flag(short(path), line)

    if problems:
        print(f"check-nombre: la app se llama «{NAME}» en todo lo que se lee; aquí todavía dice «Centavo»:")
        print("\n".join(f"  {one}" for one in problems))
        return 1
    print(f"check-nombre: OK, {looked} textos revisados.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
