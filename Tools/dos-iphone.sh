#!/bin/bash
# Historias al azar de dos iPhone con la misma cuenta, sin simulador. Ver Tools/dos-iphone/README.md.
set -euo pipefail
cd "$(dirname "$0")/.."
REF="" ARGS=()
while [ $# -gt 0 ]; do
    case "$1" in
        --ref) REF="$2"; shift 2 ;;
        *) ARGS+=("$1"); shift ;;
    esac
done
DIR="${CENTAVO_DOS_IPHONE:-/tmp/dd-centavo/dos-iphone}/${REF:-actual}"
mkdir -p "$DIR/Sources/DosIPhone"
FILES="RecurringExpenses Expense FixedExpenses PairedSave CurrencyPreference BudgetStore ExpenseRow SetAside RepeatSwitch ChargeWays"
traer() { if [ -n "$REF" ]; then git show "$REF:$1"; else cat "$1"; fi; }
poner() { local t="$DIR/.nuevo"; cat > "$t"; if ! cmp -s "$t" "$1" 2>/dev/null; then mv "$t" "$1"; else rm "$t"; fi; }
for f in $FILES; do
    if traer "Centavo/Model/$f.swift" > "$DIR/.trae" 2>/dev/null; then sed -E -e 's/UUID\(\)/Azar.uuid()/g' -e 's/random\(in: ([A-Za-z0-9_.<]+)\)/random(in: \1, using: \&Azar.app)/g' "$DIR/.trae" | poner "$DIR/Sources/DosIPhone/$f.swift"
    else rm -f "$DIR/Sources/DosIPhone/$f.swift"; fi
done
rm -f "$DIR/Sources/DosIPhone/AppClock.swift"
# Las suscripciones, hasta donde empieza lo que se dibuja; y lo que la hoja del gasto hace al prender «Se repite».
{ traer Centavo/Model/SubscriptionBook.swift | sed '/For the budget: which of/,$d'; echo '}'; } | poner "$DIR/Sources/DosIPhone/SubscriptionBook.swift"
{ printf 'import CentavoCore\nimport Foundation\nenum ExpenseEditorView {\n'; traer Centavo/Screens/ExpenseEditorView.swift | sed -n '/static func setRepeats(/,/^    }$/p'; echo '}'; } \
    | sed 's/enum ExpenseEditorView/@MainActor enum ExpenseEditorView/' | poner "$DIR/Sources/DosIPhone/HojaDelGasto.swift"
rm -rf "$DIR/CentavoCore.nuevo"; mkdir -p "$DIR/CentavoCore.nuevo" "$DIR/CentavoCore"
if [ -n "$REF" ]; then git archive "$REF" Packages/CentavoCore | tar -x --strip-components 2 -C "$DIR/CentavoCore.nuevo"
else rsync -a --exclude .build Packages/CentavoCore/ "$DIR/CentavoCore.nuevo/"; fi
rsync -rc --delete --exclude .build "$DIR/CentavoCore.nuevo/" "$DIR/CentavoCore/"; rm -rf "$DIR/CentavoCore.nuevo"
for f in Tools/dos-iphone/*.swift; do poner "$DIR/Sources/DosIPhone/$(basename "$f")" < "$f"; done
# Las reglas de la 454, con otro nombre, para un iPhone que todavía la trae (`--con-454`).
if [ -f "$DIR/Sources/DosIPhone/SetAside.swift" ]; then
    { git show b22080c:Centavo/Model/RecurringExpenses.swift; git show b22080c:Packages/CentavoCore/Sources/CentavoCore/FixedTwins.swift | grep -v '^import'; } \
        | sed -e 's/RecurringExpenses/Reglas454/g' -e 's/FixedTwins/Gemelos454/g' -e 's/UUID()/Azar.uuid()/g' | poner "$DIR/Sources/DosIPhone/Reglas454.swift"
else rm -f "$DIR/Sources/DosIPhone/Reglas454.swift"; fi
FLAGS=""
[ ! -f "$DIR/Sources/DosIPhone/Reglas454.swift" ] || FLAGS='.define("CON_454"),'
[ -f "$DIR/CentavoCore/Sources/CentavoCore/AnsweredCharges.swift" ] || FLAGS="$FLAGS .define(\"SIN_AVISOS\"),"
[ -f "$DIR/Sources/DosIPhone/SetAside.swift" ] || FLAGS="$FLAGS .define(\"SIN_APARTADO\"),"
[ ! -f "$DIR/CentavoCore/Sources/CentavoCore/ChargeName.swift" ] || FLAGS="$FLAGS .define(\"CON_NOMBRE\"),"
[ ! -f "$DIR/Sources/DosIPhone/ChargeWays.swift" ] || FLAGS="$FLAGS .define(\"CON_FORMA\"),"
poner "$DIR/Package.swift" <<P
// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "DosIPhone", platforms: [.macOS("26.0")], dependencies: [.package(path: "CentavoCore")], targets: [
    .executableTarget(name: "DosIPhone", dependencies: ["CentavoCore"], swiftSettings: [.swiftLanguageMode(.v5), $FLAGS])
])
P
swift build --package-path "$DIR" -c release 2>&1 | { grep -E "error|warning: unre|Compiling|Build" || true; } | tail -"${CENTAVO_LINEAS:-15}"
BIN="$DIR/.build/release/DosIPhone"
[ -x "$BIN" ] || { echo "dos-iphone: no compiló"; exit 1; }
export TZ=America/Mexico_City SWIFT_DETERMINISTIC_HASHING=1
exec "$BIN" ${ARGS[@]+"${ARGS[@]}"}
