#!/bin/bash
# Builds a Release JuiceTracker.app and packs it into dist/JuiceTracker.dmg.
set -euo pipefail
cd "$(dirname "$0")/.."

# Version shown in the app: $VERSION if set, else the latest v* tag (v1.4 -> 1.4). Build number: commit count.
VERSION="${VERSION:-$(git describe --tags --abbrev=0 --match 'v*' 2>/dev/null || echo 0.0)}"
VERSION="${VERSION#v}"
BUILD="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
echo "Building JuiceTracker $VERSION ($BUILD)"

# Signing (docs/signing.md): with a Developer ID certificate the app is signed for Gatekeeper and notarized; without
# one it's ad-hoc signed as before. CI gets the certificate from secrets; on this Mac it's in the login keychain.
TEAM=CLFMJM5GY3
if [ -n "${MAC_CERT_P12:-}" ]; then  # CI: a throwaway keychain holding the certificate
  kc="$RUNNER_TEMP/signing.keychain-db"; kcpw="$(uuidgen)"
  security create-keychain -p "$kcpw" "$kc"; security set-keychain-settings -lut 3600 "$kc"; security unlock-keychain -p "$kcpw" "$kc"
  echo "$MAC_CERT_P12" | base64 --decode > "$RUNNER_TEMP/cert.p12"
  security import "$RUNNER_TEMP/cert.p12" -k "$kc" -P "$MAC_CERT_PASSWORD" -T /usr/bin/codesign; rm "$RUNNER_TEMP/cert.p12"
  security set-key-partition-list -S apple-tool:,apple: -s -k "$kcpw" "$kc" >/dev/null
  security list-keychains -d user -s "$kc" $(security list-keychains -d user | tr -d '"')
fi
SIGN=()
ID="$(security find-identity -v -p codesigning | grep -o "\"Developer ID Application: [^\"]*($TEAM)\"" | head -1 | tr -d '"' || true)"
if [ -n "$ID" ]; then
  SIGN=(CODE_SIGN_IDENTITY="$ID" DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_STYLE=Manual
        ENABLE_HARDENED_RUNTIME=YES OTHER_CODE_SIGN_FLAGS=--timestamp)
  echo "Signing with Developer ID ($TEAM)"
elif [ -n "${REQUIRE_SIGNING:-}" ]; then
  # a release must be signed: once you run a signed copy, the updater only installs signed ones (Services.swift)
  echo "No Developer ID Application certificate for $TEAM: a release must be signed (docs/signing.md)" >&2; exit 1
fi

rm -rf dist
xcodebuild -project JuiceTracker.xcodeproj -scheme JuiceTracker -configuration Release \
  -derivedDataPath build/DerivedData CONFIGURATION_BUILD_DIR="$PWD/build/Release" \
  MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD" ${SIGN[@]+"${SIGN[@]}"} build

# Themed DMG window (background, icon positions) via dmgbuild, kept in a local venv under build/.
venv=build/.venv-dmg
[ -x "$venv/bin/dmgbuild" ] || { python3 -m venv "$venv" && "$venv/bin/pip" install -q dmgbuild==1.6.5; }
tiffutil -cathidpicheck design/dmg-background.png design/dmg-background@2x.png -out build/dmg-background.tiff >/dev/null
mkdir -p dist
"$venv/bin/dmgbuild" -s scripts/dmg-settings.py -D app=build/Release/JuiceTracker.app -D background=build/dmg-background.tiff \
  "Juice Tracker" dist/JuiceTracker.dmg
if [ ${#SIGN[@]} -gt 0 ]; then
  codesign --sign "$ID" --timestamp dist/JuiceTracker.dmg
  # notarize: an App Store Connect API key in CI, a saved notarytool profile on this Mac
  if [ -n "${NOTARY_KEY:-}" ]; then
    echo "$NOTARY_KEY" > "$RUNNER_TEMP/notary.p8"
    xcrun notarytool submit dist/JuiceTracker.dmg --key "$RUNNER_TEMP/notary.p8" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER" --wait
    rm "$RUNNER_TEMP/notary.p8"
  else
    xcrun notarytool submit dist/JuiceTracker.dmg --keychain-profile "${NOTARY_PROFILE:-juicetracker-notary}" --wait
  fi
  xcrun stapler staple dist/JuiceTracker.dmg
  spctl -a -t open --context context:primary-signature -v dist/JuiceTracker.dmg
fi
echo "Wrote dist/JuiceTracker.dmg"
