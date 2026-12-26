# examen5.sh <desde> <registro>: la puerta. Semillas nunca usadas. Una parte incompleta cuenta como falla.
cd ~/trabajo/centavo/gemelos; export CENTAVO_DOS_IPHONE=$HOME/trabajo/dos-iphone; L=~/trabajo/$2; F=$1
r() { echo "## $*"; nice -n 15 Tools/dos-iphone.sh "$@" --procesos 4 2>&1 | grep -vE "^Build|Compiling"; echo "sale ${pipestatus[1]} · $(date +%H:%M)"; memory_pressure | tail -1; }
{ git log -1 --oneline; r --historias 6 --desde 1 >/dev/null; echo "## fijas"; Tools/dos-iphone/fijas.sh; echo "sale $?"
r --cortas 2; r --cortas 3; r --uno --cortas 5
r --cambia --detiene --uno --historias 8000 --desde $((F+200000))
r --iguales --uno --historias 8000 --desde $((F+300000))
r --cambia --detiene --historias 16000 --desde $((F+220000))
r --iguales --historias 16000 --desde $((F+320000))
r --cambia --detiene --zonas --historias 8000 --desde $((F+240000))
r --iguales --zonas --historias 4000 --desde $((F+340000))
r --uno --historias 8000 --desde $((F+100000))
r --historias 16000 --desde $F
r --zonas --historias 16000 --desde $((F+20000))
echo "FIN $(date +%H:%M)"; } > $L 2>&1
