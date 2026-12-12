#!/bin/bash
# Archives the iPhone app (with its Watch app and widgets) and the Apple TV app and uploads them to TestFlight.
# Signs with the Xcode account for team CLFMJM5GY3. Needs each app's record in App Store Connect (docs/signing.md).
# Usage: scripts/testflight.sh [ios|tv]   (both when omitted)
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-$(git describe --tags --abbrev=0 --match 'v*' 2>/dev/null || echo 0.0)}"
VERSION="${VERSION#v}"
BUILD="$(git rev-list --count HEAD)"   # rises with every commit, as App Store Connect needs
out=build/testflight
rm -rf "$out"; mkdir -p "$out"
cat > "$out/export.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>CLFMJM5GY3</string>
  <key>signingStyle</key><string>automatic</string>
  <key>testFlightInternalTestingOnly</key><true/>
</dict></plist>
EOF

ship() { # scheme, platform
  echo "Archiving $1 $VERSION ($BUILD)"
  xcodebuild -project JuiceTrackerTV/JuiceTrackerTV.xcodeproj -scheme "$1" -destination "generic/platform=$2" -configuration Release \
    -archivePath "$out/$1.xcarchive" -allowProvisioningUpdates MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD" -quiet archive
  xcodebuild -exportArchive -archivePath "$out/$1.xcarchive" -exportOptionsPlist "$out/export.plist" \
    -exportPath "$out/$1" -allowProvisioningUpdates
}
case "${1:-all}" in
  ios) ship JuiceTrackeriOS iOS ;;
  tv) ship JuiceTrackerTV tvOS ;;
  *) ship JuiceTrackeriOS iOS; ship JuiceTrackerTV tvOS ;;
esac
