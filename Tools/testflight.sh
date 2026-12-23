#!/usr/bin/env bash
# Leaves in build/testflight/ the .ipa that goes to TestFlight, checked, and uploads nothing:
# sending it is a decision of the owner's (Transporter, or Xcode › Organizer).
#
# Usage: Tools/testflight.sh                    (everything committed)
#        CENTAVO_ACTUALIZAR_FIRMA=1 Tools/testflight.sh   (lets Xcode create or renew the
#                                                App Store profiles in the Apple account)
set -euo pipefail
cd "$(dirname "$0")/.."
team="${CENTAVO_TEAM:-B7KRCF776Z}"
data="${CENTAVO_DEVICE_DERIVED_DATA:-/tmp/dd-centavo-device}"
out="build/testflight"
fail() { echo "testflight: $1" >&2; exit 1; }

# The number testers see in «Ajustes» has to lead back to one exact commit.
[[ -z "$(git status --porcelain --untracked-files=no)$(git status --porcelain -- Centavo CentavoWidgets Packages)" ]] || fail "hay cambios sin commit; guárdalos primero."
build="$(git rev-list --count HEAD)"
commit="$(git rev-parse --short HEAD)"
signing=()
if [[ -n "${CENTAVO_ACTUALIZAR_FIRMA:-}" ]]; then signing=(-allowProvisioningUpdates); fi

while [[ "$(pgrep -x xcodebuild | wc -l)" -ge 2 ]]; do echo "Esperando a que termine otro build…"; sleep 5; done
xcodegen generate -q
rm -rf "$out"; mkdir -p "$out"
xcodebuild archive -project Centavo.xcodeproj -scheme Centavo -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$data" -archivePath "$out/Centavo.xcarchive" \
  DEVELOPMENT_TEAM="$team" CURRENT_PROJECT_VERSION="$build" CENTAVO_COMMIT="$commit" \
  ${signing[@]+"${signing[@]}"} -jobs 4 -quiet

cat > "$out/export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>export</string>
  <key>teamID</key><string>$team</string>
  <key>signingStyle</key><string>automatic</string>
  <key>iCloudContainerEnvironment</key><string>Production</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>uploadSymbols</key><true/>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath "$out/Centavo.xcarchive" -exportPath "$out" \
  -exportOptionsPlist "$out/export.plist" ${signing[@]+"${signing[@]}"} -quiet \
  || fail "la app compiló, pero falta la firma de App Store. Si dice «No profiles», repite con CENTAVO_ACTUALIZAR_FIRMA=1 (crea los perfiles en la cuenta de Apple)."

# What Apple rejects, or what would leave a tester without their expenses, checked in the .ipa itself.
unpacked="$(mktemp -d)"; trap 'rm -rf "$unpacked"' EXIT
unzip -q "$out"/*.ipa -d "$unpacked"
app="$unpacked/Payload/Centavo.app"
rights="$(codesign -d --entitlements - --xml "$app" 2>/dev/null | plutil -convert xml1 -o - -)"
has() { grep -A3 "<key>$1</key>" <<<"$rights" | grep -q "$2" || fail "la firma no trae $1 = $2."; }
has com.apple.security.application-groups group.com.blandisc.centavo
has com.apple.developer.icloud-container-identifiers iCloud.com.blandisc.centavo
has com.apple.developer.icloud-container-environment Production
has aps-environment production
if grep -A1 "<key>get-task-allow</key>" <<<"$rights" | grep -q "<true/>"; then fail "va firmada para desarrollo."; fi
python3 Tools/check-intents.py "$app" || fail "App Store rechazaría la versión por el texto de una acción de Atajos."
[[ -f "$app/PrivacyInfo.xcprivacy" ]] || fail "falta la declaración de privacidad de la app."
for extension in "$app"/PlugIns/*.appex; do
  [[ -f "$extension/PrivacyInfo.xcprivacy" ]] || fail "falta la declaración de privacidad de $(basename "$extension")."
  [[ "$(plutil -extract CFBundleVersion raw "$extension/Info.plist")" == "$build" ]] \
    || fail "$(basename "$extension") lleva otro número de versión que la app."
  codesign -d --entitlements - --xml "$extension" 2>/dev/null | plutil -convert xml1 -o - - | grep -q group.com.blandisc.centavo \
    || fail "$(basename "$extension") va sin el App Group."
done
echo "testflight: OK, lista para subir (no se subió nada): $(ls "$out"/*.ipa)"
echo "Versión $(plutil -extract CFBundleShortVersionString raw "$app/Info.plist") ($build), commit $commit, $(du -h "$out"/*.ipa | cut -f1)"
