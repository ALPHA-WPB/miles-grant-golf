#!/bin/zsh
# Archive the iPhone app (with its embedded Watch app) and export or upload it for TestFlight.
#
#   MGG_TEAM_ID=XXXXXXXXXX ios/tools/testflight.sh            # archive + export an .ipa to the build folder
#   MGG_TEAM_ID=XXXXXXXXXX MGG_UPLOAD=1 ios/tools/testflight.sh # archive + upload to App Store Connect
#
# Needs Xcode signed into an Apple ID on the team (Xcode > Settings > Accounts), or an App Store Connect API key:
#   MGG_ASC_KEY_PATH=/path/AuthKey_XXXX.p8 MGG_ASC_KEY_ID=XXXX MGG_ASC_ISSUER_ID=uuid
# Keys and team IDs stay outside the repo. Build output goes to MGG_BUILD_DIR (default /Volumes/MGGDev/Builds).
# MGG_BUILD_NUMBER sets CFBundleVersion (default: UTC timestamp, so every upload is unique).
set -euo pipefail

cd "$(dirname "$0")/.."
: "${MGG_TEAM_ID:?Set MGG_TEAM_ID to the Apple Developer team ID}"
BUILD_DIR="${MGG_BUILD_DIR:-/Volumes/MGGDev/Builds}"
BUILD_NUMBER="${MGG_BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}"
ARCHIVE="$BUILD_DIR/MilesGrantGolf-$BUILD_NUMBER.xcarchive"
mkdir -p "$BUILD_DIR"

auth=()
if [[ -n "${MGG_ASC_KEY_PATH:-}" ]]; then
  auth=(-authenticationKeyPath "$MGG_ASC_KEY_PATH" -authenticationKeyID "${MGG_ASC_KEY_ID:?}" \
        -authenticationKeyIssuerID "${MGG_ASC_ISSUER_ID:?}")
fi

xcodebuild archive -project MilesGrantGolf.xcodeproj -scheme MilesGrantGolf -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" \
  -derivedDataPath "${MGG_DERIVED_DATA:-/Volumes/MGGDev/DerivedData}" \
  -allowProvisioningUpdates "${auth[@]}" \
  DEVELOPMENT_TEAM="$MGG_TEAM_ID" CURRENT_PROJECT_VERSION="$BUILD_NUMBER"

destination=export
[[ "${MGG_UPLOAD:-0}" == 1 ]] && destination=upload

OPTIONS="$BUILD_DIR/ExportOptions.plist"
cat > "$OPTIONS" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$destination</string>
  <key>teamID</key><string>$MGG_TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>uploadSymbols</key><true/>
</dict>
</plist>
EOF

xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist "$OPTIONS" \
  -exportPath "$BUILD_DIR/export-$BUILD_NUMBER" -allowProvisioningUpdates "${auth[@]}"

echo "Done: build $BUILD_NUMBER ($destination). Archive: $ARCHIVE"
