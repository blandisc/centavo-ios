#!/usr/bin/env python3
"""Prueba dia-de-instalar.py con gastos inventados y un iPhone de mentira. No toca ningún aparato."""
import importlib.util
import os
import plistlib
import re
import shutil
import sqlite3
import sys
import tempfile
import unittest
from pathlib import Path

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("dia", Path(__file__).with_name("dia-de-instalar.py"))
dia = importlib.util.module_from_spec(spec)
spec.loader.exec_module(dia)

FAKE = """#!/bin/bash
while [ $# -gt 0 ]; do case "$1" in --domain-type) kind=$2;; --destination) to=$2;; esac; shift; done
[ -f "$PHONE/falla-$kind" ] && { echo "sin conexión" >&2; exit 1; }
mkdir -p "$to"; cp -R "$PHONE/$kind/." "$to/"
[ -f "$PHONE/escribe" ] && [ "$kind" = appGroupDataContainer ] && sqlite3 "$PHONE/$kind/Application Support/default.store" "UPDATE ZEXPENSE SET ZAMOUNT=ZAMOUNT+1"
exit 0
"""


class Day(unittest.TestCase):
    def setUp(self):
        self.work = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.work)
        self.phone, tools = self.work / "iphone", self.work / "bin"
        self.group = self.phone / "appGroupDataContainer/Application Support"
        self.app = self.phone / "appDataContainer"
        for folder in (self.group, self.app / "Application Support", self.app / "Preferences", tools):
            folder.mkdir(parents=True)
        (tools / "xcrun").write_text(FAKE)
        (tools / "xcrun").chmod(0o755)
        old = dict(os.environ)
        self.addCleanup(lambda: (os.environ.clear(), os.environ.update(old)))
        os.environ.update(PATH=f"{tools}:{old['PATH']}", PHONE=str(self.phone))
        dia.HOME = self.work / "respaldos"
        self.sql("CREATE TABLE ZEXPENSE (Z_PK INTEGER PRIMARY KEY, Z_OPT INTEGER, ZAMOUNT DECIMAL, ZMERCHANT VARCHAR, ZREPEATSTHROUGH TIMESTAMP);"
                 "CREATE TABLE ACHANGE (Z_PK INTEGER PRIMARY KEY);"
                 "INSERT INTO ZEXPENSE VALUES (1,1,129.5,'ONDAS',10),(2,1,350,'COMEDOR',NULL),(3,1,350,'COMEDOR',NULL);")
        self.sql("CREATE TABLE ZMONEYACCOUNT (Z_PK INTEGER PRIMARY KEY, Z_OPT INTEGER, ZNAME VARCHAR);"
                 "INSERT INTO ZMONEYACCOUNT VALUES (1,1,'Ahorro');", self.money)
        self.settings(monthlyBudget="8000", suscripciones="[]", widgetSnapshot=b"1")

    @property
    def money(self):
        return self.app / "Application Support/dinero.store"

    def sql(self, text, store=None):
        base = sqlite3.connect(store or self.group / "default.store")
        base.executescript(text)
        base.close()

    def settings(self, **values):
        (self.app / "Preferences/com.blandisc.centavo.plist").write_bytes(plistlib.dumps(values))

    def after(self, change=None):
        """Copia, cambia algo en el iPhone, copia otra vez y compara."""
        first = dia.copy("antes")
        if change:
            change()
        lines, good = dia.compare(first, dia.copy("despues"))
        return "\n".join(lines), good

    def test_the_iphone_is_read_from_the_mac(self):
        os.environ.pop("CENTAVO_IPHONE", None)
        self.assertEqual(dia.phone(), "")
        dia.HOME.mkdir()
        (dia.HOME / "iphone").write_text("DE-PRUEBA\n")
        self.assertEqual(dia.phone(), "DE-PRUEBA")
        # El repositorio es público: ningún guion lo trae escrito.
        written = [f.name for f in Path(__file__).parent.iterdir()
                   if f.is_file() and re.search(rb"0000\d{4}-[0-9A-F]{16}", f.read_bytes())]
        self.assertEqual(written, [])

    def test_nothing_changed(self):
        text, good = self.after(lambda: self.sql("UPDATE ZEXPENSE SET Z_OPT=2; INSERT INTO ACHANGE VALUES (9)"))
        self.assertTrue(good, text)
        self.assertNotIn("REVISAR", text)

    def test_a_missing_expense_stops(self):
        text, good = self.after(lambda: self.sql("DELETE FROM ZEXPENSE WHERE Z_PK=3"))
        self.assertFalse(good)
        self.assertIn("faltan 1", text)

    def test_two_changes_that_add_up_the_same_stop(self):
        text, good = self.after(lambda: self.sql("UPDATE ZEXPENSE SET ZAMOUNT=ZAMOUNT+1 WHERE Z_PK=2; UPDATE ZEXPENSE SET ZAMOUNT=ZAMOUNT-1 WHERE Z_PK=3"))
        self.assertFalse(good)
        self.assertIn("cambiados 2", text)

    def test_a_payment_that_arrives_meanwhile_is_said_and_does_not_stop(self):
        text, good = self.after(lambda: self.sql("INSERT INTO ZEXPENSE VALUES (4,1,20,'NUEVO',NULL)"))
        self.assertTrue(good)
        self.assertIn("nuevos 1", text)

    def test_a_fixed_expense_that_moves_on_does_not_stop(self):
        self.assertTrue(self.after(lambda: self.sql("UPDATE ZEXPENSE SET ZREPEATSTHROUGH=20 WHERE Z_PK=1"))[1])

    def test_a_new_empty_column_is_the_same_and_one_with_something_is_not(self):
        self.assertTrue(self.after(lambda: self.sql("ALTER TABLE ZEXPENSE ADD COLUMN ZNEW VARCHAR"))[1])
        self.sql("UPDATE ZEXPENSE SET ZNEW='x' WHERE Z_PK=1")
        self.assertFalse(dia.compare(dia.HOME / "antes", dia.copy("otra"))[1])

    def test_my_money_gone_or_changed_stops(self):
        self.assertFalse(self.after(self.money.unlink)[1])
        self.sql("CREATE TABLE ZMONEYACCOUNT (Z_PK INTEGER PRIMARY KEY, ZNAME VARCHAR); INSERT INTO ZMONEYACCOUNT VALUES (1,'Otro')", self.money)
        self.assertFalse(dia.compare(dia.HOME / "antes", dia.copy("otra"))[1])

    def test_an_old_store_left_in_the_app_is_not_taken_for_the_expenses(self):
        old = self.app / "Application Support/default.store"
        self.sql("CREATE TABLE ZEXPENSE (Z_PK INTEGER PRIMARY KEY, ZAMOUNT DECIMAL); INSERT INTO ZEXPENSE VALUES (1,5)", old)
        self.assertEqual(len(dia.read(dia.copy("con-viejo"))["gastos"]), 3)

    def test_my_money_never_used_is_fine(self):
        self.money.unlink()
        self.assertTrue(self.after()[1])

    def test_a_copy_without_the_app_part_says_it_cannot_compare_my_money(self):
        first = dia.copy("antes")
        (first / "app").rename(first / "ajustes-sueltos")
        (first / "ajustes-sueltos/Application Support/dinero.store").unlink()
        lines, good = dia.compare(first, dia.copy("despues"))
        self.assertFalse(good)
        self.assertIn("no se puede comparar", "\n".join(lines))

    def test_settings(self):
        text, good = self.after(lambda: self.settings(monthlyBudget="8000", suscripciones="[]", widgetSnapshot=b"2", otra="1"))
        self.assertTrue(good, text)
        self.settings(monthlyBudget="9", otra="1")
        lines, good = dia.compare(dia.HOME / "antes", dia.copy("mal"))
        self.assertFalse(good)
        self.assertIn("faltan: suscripciones; cambiados: monthlyBudget", lines[-1])

    def test_nothing_private_is_printed(self):
        text, _ = self.after(lambda: (self.sql("UPDATE ZEXPENSE SET ZAMOUNT=777"), self.settings(monthlyBudget="4321")))
        for secret in ("777", "350", "129.5", "COMEDOR", "ONDAS", "Ahorro", "8000", "4321"):
            self.assertNotIn(secret, text)

    def test_a_failed_copy_leaves_nothing_behind(self):
        for part in ("appGroupDataContainer", "appDataContainer"):
            (self.phone / f"falla-{part}").touch()
            with self.assertRaises(dia.Problem):
                dia.copy("antes")
            (self.phone / f"falla-{part}").unlink()
        self.assertEqual(list(dia.HOME.iterdir()), [])

    def test_a_copy_while_the_app_writes_is_refused(self):
        (self.phone / "escribe").touch()
        with self.assertRaisesRegex(dia.Problem, "cierra Al día"):
            dia.copy("antes")

    def test_a_copy_never_replaces_another(self):
        dia.copy("antes")
        with self.assertRaisesRegex(dia.Problem, "ya existe"):
            dia.copy("antes")

    def test_a_damaged_store_is_refused(self):
        (self.group / "default.store").write_bytes(b"no es una base" * 100)
        with self.assertRaises(dia.Problem):
            dia.copy("antes")

    def test_what_is_only_in_the_journal_counts(self):
        """Con la app abierta, lo último vive en el archivo -wal: copiar solo el .store lo perdería."""
        base = sqlite3.connect(self.group / "default.store")
        base.executescript("PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0; INSERT INTO ZEXPENSE VALUES (5,1,9,'ULTIMO',NULL);")
        target = dia.copy("antes")
        base.close()
        self.assertEqual(len(dia.read(target)["gastos"]), 4)

    def test_a_broken_app_is_refused(self):
        app = self.work / "Centavo.app"
        app.mkdir()
        with self.assertRaises(dia.Problem):
            dia.check_app(app)
        (app / "Info.plist").write_bytes(plistlib.dumps({"CFBundleIdentifier": "x"}))
        with self.assertRaises(dia.Problem):
            dia.check_app(app)


if __name__ == "__main__":
    unittest.main()
