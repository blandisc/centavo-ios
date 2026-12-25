#!/usr/bin/env bash
# Installs Al día on the owner's iPhone as the app a person gets: the Release build (optimized,
# symbols stripped), with the app's full entitlements (paid account since 2026-11-18).
# Never install without the App Group: SwiftData keeps the expenses in the group's container,
# so an install without it opens an empty store and the expenses seem gone (2026-12-10).
# The Debug build that the Mac compiles all day is five times heavier and not optimized.
#
# Usage: Tools/instalar.sh            (the iPhone connected and unlocked)
#        CENTAVO_IPHONE=<udid> CENTAVO_TEAM=<team> Tools/instalar.sh
# The free account's signature lasts 7 days: run it again to renew it.
set -euo pipefail
cd "$(dirname "$0")/.."
# Which iPhone: this repository is public, so its identifier is kept on the Mac.
saved="$HOME/Library/Application Support/al-dia-respaldo-iphone/iphone"
iphone="${CENTAVO_IPHONE:-$(cat "$saved" 2>/dev/null || true)}"
if [[ -z "$iphone" ]]; then
  echo "instalar: falta el identificador del iPhone. Escríbelo en «$saved» o en CENTAVO_IPHONE." >&2
  exit 1
fi
team="${CENTAVO_TEAM:-B7KRCF776Z}"
data="${CENTAVO_DEVICE_DERIVED_DATA:-/tmp/dd-centavo-device}"

# What «Ajustes» shows, to tell whether the iPhone has the latest: how many commits, and which
# one («+» when installed with changes not committed yet).
build="$(git rev-list --count HEAD)"
commit="$(git rev-parse --short HEAD)"
if [[ -n "$(git status --porcelain)" ]]; then commit="$commit+"; fi
xcodegen generate -q
xcodebuild -project Centavo.xcodeproj -scheme Centavo -configuration Release \
  -destination "id=$iphone" -derivedDataPath "$data" -allowProvisioningUpdates \
  DEVELOPMENT_TEAM="$team" \
  DEPLOYMENT_POSTPROCESSING=YES \
  CURRENT_PROJECT_VERSION="$build" CENTAVO_COMMIT="$commit" -jobs 4 -quiet build
app="$data/Build/Products/Release-iphoneos/Centavo.app"
echo "Peso: $(du -sh "$app" | cut -f1)"
# Without the App Group the app opens an empty store and the expenses seem gone (2026-12-10).
if ! codesign -d --entitlements - "$app" 2>/dev/null | grep -q "group.com.blandisc.centavo"; then
  echo "instalar: la firma no trae el App Group; no se instala para no esconder tus gastos." >&2
  exit 1
fi
xcrun devicectl device install app --device "$iphone" "$app"
echo "instalar: OK ($(/usr/libexec/PlistBuddy -c 'Print :CentavoCommit' "$app/Info.plist"))"
