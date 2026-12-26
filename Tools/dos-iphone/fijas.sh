#!/bin/bash
# Historias que alguna vez fallaron, cada una con sus opciones. Corre después de compilar con `Tools/dos-iphone.sh`.
set -u
BIN="${CENTAVO_DOS_IPHONE:-/tmp/dd-centavo/dos-iphone}/actual/.build/release/DosIPhone"
export TZ=America/Mexico_City SWIFT_DETERMINISTIC_HASHING=1
bad=0
while read -r seed options; do
  # shellcheck disable=SC2086
  "$BIN" --semilla "$seed" $options > /dev/null || { echo "falla: $seed $options"; bad=1; }
done <<'LISTA'
45 --cambia
636 --cambia
744 --cambia
120 --cambia --detiene
138 --cambia --detiene
972 --cambia
1128 --cambia --uno
1436 --cambia --uno
6302 --cambia --uno
9781 --cambia --uno
700406
701720
704120
724028 --zonas
2022 --iguales --uno
2668 --iguales --uno
2968 --iguales --uno
3272 --iguales --uno
5638 --iguales --uno
2069 --iguales
4610 --iguales
4712 --iguales
5006 --iguales
LISTA
[ $bad = 0 ] && echo "fijas: todas bien"
exit $bad
