#!/usr/bin/env bash
# The one verification command: package tests + app build.
# Usage: Tools/verify.sh [package|app]   (no args = both)
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-all}"
# Design-system lint first: it takes a second and catches raw values before a long build.
Tools/lint-design.sh --quiet
# «Al día» in everything a person reads, never the internal name.
python3 Tools/check-nombre.py
# One contact address, in one line.
python3 Tools/check-correo.py
# What copies and compares the owner's data on the day of an install, with made-up expenses.
python3 Tools/test-dia-de-instalar.py 2>&1 | tail -1
if [[ "$mode" == all || "$mode" == package ]]; then
  (cd Packages/CentavoCore && swift test)
  # Again on GitHub's clock: at seven in the evening in Mexico it is already tomorrow there, and two
  # tests that forgot whose day it was failed only in the CI (2026-12-24).
  (cd Packages/CentavoCore && TZ=UTC swift test --skip-build)
fi
if [[ "$mode" == all || "$mode" == app ]]; then
  # On the owner's Mac `xcodebuild` waits its own turn (2026-12-23); counting builds here waited
  # for the ones in line too. One folder for every session of this project, so a build picks up
  # what the last one compiled.
  xcodegen generate -q
  log="$(mktemp -t centavo-verify)"
  xcodebuild -project Centavo.xcodeproj -scheme Centavo -destination 'generic/platform=iOS' \
    -derivedDataPath "${CENTAVO_DERIVED_DATA:-/tmp/dd-centavo}" CODE_SIGNING_ALLOWED=NO -jobs 4 -quiet build 2>&1 | tee "$log"
  # An expression the Mac type-checks slowly is one the CI's older compiler gives up on
  # (project.yml, OTHER_SWIFT_FLAGS): split it into stages before pushing.
  if grep -q "to type-check (limit" "$log"; then
    echo "verify: una expresión tarda demasiado en revisarse de tipo; pártela en etapas (la CI no la compila):"
    grep -B3 "to type-check (limit" "$log" | grep -E "\.swift:[0-9]+" | sort -u
    rm -f "$log"; exit 1
  fi
  # The tests too: they are compiled only when they run, so one that no longer builds was found
  # out by the CI (2026-11-11).
  xcodebuild build-for-testing -project Centavo.xcodeproj -scheme Centavo \
    -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "${CENTAVO_DERIVED_DATA:-/tmp/dd-centavo}" CODE_SIGNING_ALLOWED=NO -jobs 4 -quiet 2>&1 | tee -a "$log"
  # Zero warnings in Xcode (owner, 2026-11-16: 83 had piled up). Only what was recompiled shows,
  # so a new warning stops here the first time.
  if grep -qE "\.swift:[0-9]+:[0-9]+: warning:" "$log"; then
    echo "verify: Xcode da advertencias; corrígelas antes de subir:"
    grep -E "\.swift:[0-9]+:[0-9]+: warning:" "$log" | sed "s|$PWD/||" | sort -u
    rm -f "$log"; exit 1
  fi
  rm -f "$log"
fi
echo "verify: OK"
