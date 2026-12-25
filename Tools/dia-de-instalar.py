#!/usr/bin/env python3
"""El día de instalar «Al día» en un iPhone con datos de verdad: copia, compara y revisa la app
de regreso. No instala nada y no enseña montos, comercios ni valores: solo cuántos y cuáles nombres.
Los pasos están en docs/DIA-DE-INSTALAR.md.

  Tools/dia-de-instalar.py copiar <nombre>         copia los datos del iPhone a esta Mac
  Tools/dia-de-instalar.py comparar <antes> <después>   sale con error si algo falta o cambió
  Tools/dia-de-instalar.py app <ruta de Centavo.app>    ¿se puede volver a instalar hoy?
"""
import datetime
import hashlib
import os
import plistlib
import shutil
import sqlite3
import subprocess
import sys
import tempfile
from pathlib import Path

HOME = Path(os.environ.get("CENTAVO_RESPALDOS", Path.home() / "Library/Application Support/al-dia-respaldo-iphone"))


def phone():
    """Este repositorio es público: el identificador del iPhone se queda en la Mac, junto a los respaldos."""
    saved = HOME / "iphone"
    return os.environ.get("CENTAVO_IPHONE") or (saved.read_text().strip() if saved.is_file() else "")


IPHONE = phone()
APP, GROUP = "com.blandisc.centavo", "group.com.blandisc.centavo"
# Los gastos viven en el grupo; «Mi dinero» y los ajustes, en la app. Faltar uno es perderlo.
PLACES = {"grupo": ("appGroupDataContainer", GROUP), "app": ("appDataContainer", APP)}
# Ajustes que la app escribe sola al abrir: cambian sin que se pierda nada.
OWN = {"widgetSnapshot", "modeloComerciosRevisados", "repairedBankMerchantsCards", "repairedBankMerchantsUntil"}
# Hasta dónde va anotado un gasto fijo: avanza solo el día que le toca.
MOVES = "ZREPEATSTHROUGH"
SYSTEM = ("Apple", "NS", "AK", "PK", "com.apple.", "INNext", "MSV", "WebKit")


class Problem(Exception):
    pass


def digest(folder):
    """Lo que hay en los almacenes, para saber si cambió mientras se copiaba."""
    return {str(f.relative_to(folder)): hashlib.sha256(f.read_bytes()).hexdigest()
            for f in sorted(folder.rglob("*.store*")) if f.is_file() and not f.name.endswith("-shm")}


def pull(folder):
    """Las dos partes a la vez: lo que tarda es la conexión con el iPhone."""
    runs = {name: subprocess.Popen(["xcrun", "devicectl", "device", "copy", "from", "--device", IPHONE, "--domain-type", kind,
                                    "--domain-identifier", owner, "--source", "Library", "--destination", str(folder / name)],
                                   stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            for name, (kind, owner) in PLACES.items()}
    said = {name: run.communicate()[0] for name, run in runs.items()}
    for name, run in runs.items():
        if run.returncode:
            raise Problem(f"no se pudo copiar «{name}»: {said[name].strip()[-300:]}")


def copy(name):
    target = HOME / name
    if target.exists():
        raise Problem(f"ya existe {target}; usa otro nombre")
    HOME.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=HOME, prefix=".copiando-") as work:
        first, second = Path(work, "a"), Path(work, "b")
        for one in (first, second):
            one.mkdir(mode=0o700)
            pull(one)
        if digest(first) != digest(second):
            raise Problem("los datos cambiaron mientras se copiaban: cierra Al día en el iPhone y repite")
        read(second)
        second.rename(target)
    os.chmod(target, 0o700)
    return target


def rows(store):
    """Cada tabla con sus filas, leídas de una copia: abrir el original lo cambiaría."""
    with tempfile.TemporaryDirectory() as work:
        for part in store.parent.glob(store.name + "*"):
            if part.is_file() and not part.name.endswith("-shm"):
                shutil.copy(part, work)
        base = sqlite3.connect(Path(work, store.name))
        base.row_factory = sqlite3.Row
        try:
            if base.execute("PRAGMA integrity_check").fetchone()[0] != "ok":
                raise Problem(f"{store.name} está dañado")
            names = [r[0] for r in base.execute("SELECT name FROM sqlite_master WHERE type='table'")]
            # Las que empiezan con «Z_» y «A» son del sistema: su historial cambia en cada apertura.
            mine = [n for n in names if n.startswith("Z") and not n.startswith("Z_")]
            return {n: {r["Z_PK"]: {k: r[k] for k in r.keys() if k not in ("Z_OPT", "Z_ENT", "Z_PK")}
                        for r in base.execute(f'SELECT * FROM "{n}"')} for n in mine}
        except sqlite3.DatabaseError as error:
            raise Problem(f"{store.name} no se puede leer: {error}")
        finally:
            base.close()


def only(folder, name):
    found = [f for f in folder.rglob(name) if f.is_file()]
    if len(found) > 1:
        raise Problem(f"hay {len(found)} archivos {name} en {folder.name}")
    return found[0] if found else None


def read(folder):
    if not folder.is_dir():
        raise Problem(f"no existe {folder}")
    # En la parte de la app puede quedar un «default.store» de antes de que los gastos pasaran al grupo:
    # viene en la copia, pero la app ya no lo lee (visto en el ensayo del 24 dic 2026).
    expenses = only(folder / "grupo" if (folder / "grupo").is_dir() else folder, "default.store")
    if not expenses:
        raise Problem(f"{folder.name} no trae los gastos (default.store)")
    tables = rows(expenses)
    if "ZEXPENSE" not in tables:
        raise Problem(f"{folder.name}: default.store no trae gastos de Al día")
    settings = only(folder, APP + ".plist")
    if not settings:
        raise Problem(f"{folder.name} no trae los ajustes ({APP}.plist)")
    with open(settings, "rb") as file:
        kept = {k: v for k, v in plistlib.load(file).items() if k not in OWN and not k.startswith(SYSTEM)}
    money = only(folder, "dinero.store")
    return {"gastos": tables["ZEXPENSE"], "dinero": rows(money) if money else None, "ajustes": kept,
            "completa": (folder / "app").is_dir()}


def against(before, after):
    """Faltan, cambiados y nuevos. Una columna que estrena la versión nueva cuenta si trae algo."""
    changed = [k for k in before.keys() & after.keys()
               if any(before[k].get(c) != after[k].get(c) for c in before[k].keys() | after[k].keys() if c != MOVES)]
    return len(before.keys() - after.keys()), len(changed), len(after.keys() - before.keys())


def compare(first, second):
    """Las líneas para leer y si todo quedó igual."""
    a, b = read(first), read(second)
    lines, good = [], True

    def say(name, before, after):
        nonlocal good
        missing, changed, new = against(before, after)
        good = good and not missing and not changed
        lines.append(f"{'IGUAL' if not (missing or changed or new) else 'REVISAR'}  {name}: {len(before)} antes, {len(after)} después"
                     + (f"; faltan {missing}, cambiados {changed}, nuevos {new}" if missing or changed or new else ""))

    say("Gastos", a["gastos"], b["gastos"])
    if a["dinero"] is None:
        # Una copia de antes de esta herramienta no lo traía: eso no dice que esté vacío.
        lines.append("IGUAL  Mi dinero: no se ha usado" if a["completa"] and b["dinero"] is None
                     else "REVISAR  Mi dinero: no está en la primera copia, así que no se puede comparar")
        good = good and a["completa"]
    elif b["dinero"] is None:
        good = False
        lines.append("REVISAR  Mi dinero: ya no está")
    else:
        for table in sorted(a["dinero"].keys() | b["dinero"].keys()):
            say(f"Mi dinero, {table[1:].lower()}", a["dinero"].get(table, {}), b["dinero"].get(table, {}))
    gone = sorted(a["ajustes"].keys() - b["ajustes"].keys())
    other = sorted(k for k in a["ajustes"].keys() & b["ajustes"].keys() if a["ajustes"][k] != b["ajustes"][k])
    new = sorted(b["ajustes"].keys() - a["ajustes"].keys())
    good = good and not gone and not other
    lines.append(f"{'IGUAL' if not (gone or other) else 'REVISAR'}  Ajustes: {len(a['ajustes'])} antes"
                 + "".join(f"; {word}: {', '.join(names)}" for word, names in
                           (("faltan", gone), ("cambiados", other), ("nuevos", new)) if names))
    return lines, good


def check_app(app, now=None):
    now = now or datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
    if not (app / "Info.plist").is_file():
        raise Problem(f"no es una app: {app}")
    if subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], capture_output=True).returncode:
        raise Problem("la firma está rota: no se instalaría")
    signed = subprocess.run(["codesign", "-d", "--entitlements", "-", "--xml", str(app)], capture_output=True).stdout
    if GROUP.encode() not in signed:
        raise Problem("la firma no trae el grupo de la app: abriría sin gastos")
    profile = subprocess.run(["security", "cms", "-D", "-i", str(app / "embedded.mobileprovision")], capture_output=True).stdout
    try:
        permit = plistlib.loads(profile)
    except plistlib.InvalidFileException:
        raise Problem("no trae el permiso para instalarse en el iPhone")
    if permit["ExpirationDate"] <= now:
        raise Problem(f"el permiso venció el {permit['ExpirationDate']:%d/%m/%Y}: hay que firmarla otra vez")
    if IPHONE not in permit.get("ProvisionedDevices", []):
        raise Problem("el permiso no incluye este iPhone")
    info = plistlib.loads((app / "Info.plist").read_bytes())
    return (f"Se puede instalar: {info['CFBundleShortVersionString']} ({info['CFBundleVersion']}), "
            f"{info.get('CentavoCommit', 'sin commit')}; el permiso vence el {permit['ExpirationDate']:%d/%m/%Y}")


def place(text):
    return Path(text) if "/" in text else HOME / text


def main(arguments):
    try:
        if arguments and arguments[0] in ("copiar", "app") and not IPHONE:
            raise Problem(f"falta el identificador del iPhone: escríbelo en «{HOME / 'iphone'}» o en CENTAVO_IPHONE")
        # Not `match`: the Python that comes with Xcode doesn't know it.
        order, rest = (arguments or [""])[0], arguments[1:]
        if order == "copiar" and len(rest) == 1:
            target = copy(rest[0])
            kept = read(target)
            print(f"Copia lista: {target}\n{len(kept['gastos'])} gastos, {len(kept['ajustes'])} ajustes, "
                  f"Mi dinero {'sí' if kept['dinero'] is not None else 'sin usar'}")
        elif order == "comparar" and len(rest) == 2:
            lines, good = compare(place(rest[0]), place(rest[1]))
            print("\n".join(lines))
            print("Todo lo de antes sigue igual." if good else "ALTO: algo falta o cambió. No sigas; mira docs/DIA-DE-INSTALAR.md.")
            return 0 if good else 1
        elif order == "app" and len(rest) == 1:
            print(check_app(Path(rest[0])))
        else:
            print(__doc__)
            return 2
    except Problem as problem:
        print(f"ALTO: {problem}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
