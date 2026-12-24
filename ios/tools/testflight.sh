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
# The archive step is unsigned and the export step signs for distribution. That way no registered test
# device is needed (a signed archive wants a development profile, which Apple refuses for a team with no
# devices). Set MGG_SIGNED_ARCHIVE=1 for a signed archive.
# Caveat: the Watch app and its complication share the App Group "group.golf.milesgrant.app" (ios/Config/*.entitlements),
# as do the iPhone app and its widgets.
# An unsigned archive carries no entitlements, so that build's complication may only show the plain flag (nothing
# crashes). Once a device is registered on the team, use MGG_SIGNED_ARCHIVE=1 so the App Group is kept.
set -euo pipefail

cd "$(dirname "$0")/.."
: "${MGG_TEAM_ID:?Set MGG_TEAM_ID to the Apple Developer team ID}"
BUILD_DIR="${MGG_BUILD_DIR:-/Volumes/MGGDev/Builds}"
BUILD_NUMBER="${MGG_BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}"
ARCHIVE="$BUILD_DIR/MilesGrantGolf-$BUILD_NUMBER.xcarchive"
mkdir -p "$BUILD_DIR"

# Logo guard (owner, 2026-12-24): the app must use the MG GOLF "ball on the grass" logo, never the plain white
# golf ball that shipped in 1.0 (nobody approved it). Stop before archiving if the iPhone or Watch app icon, or the
# launch-screen logo, is still one of the white-ball files, or if an app icon is not a 1024x1024 opaque PNG.
WHITE_BALL=(ee08317c49de9656162af80258dad4e552cb8e84170a83da10e6d8af04a943af
            4d5762499b0721ea4270d651d65e4cbf020dd201bf1c8a5478fc812e3190647d
            6bea305059a55b0a0c7a89aa522751e4bc8fd55ce94df77301aedbf428e065cb)
for f in MilesGrantGolf/Assets.xcassets/AppIcon.appiconset/*.png MilesGrantGolfWatch/Assets.xcassets/AppIcon.appiconset/*.png \
         MilesGrantGolf/Assets.xcassets/LaunchLogo.imageset/*.png; do
  h=$(shasum -a 256 "$f" | cut -d' ' -f1)
  if (( ${WHITE_BALL[(Ie)$h]} )); then echo "ERROR: $f is the old plain white golf ball. Use the MG GOLF logo." >&2; exit 1; fi
done
for f in MilesGrantGolf/Assets.xcassets/AppIcon.appiconset/icon-1024.png MilesGrantGolfWatch/Assets.xcassets/AppIcon.appiconset/icon-1024.png; do
  info=$(sips -g pixelWidth -g pixelHeight -g hasAlpha "$f")
  [[ "$info" == *"pixelWidth: 1024"* && "$info" == *"pixelHeight: 1024"* && "$info" == *"hasAlpha: no"* ]] \
    || { echo "ERROR: $f must be 1024x1024 with no transparency." >&2; exit 1; }
done
echo "Logo check OK"

signing=(CODE_SIGNING_ALLOWED=NO)
[[ "${MGG_SIGNED_ARCHIVE:-0}" == 1 ]] && signing=()

# The App Store Connect API key (Admin access, needed for cloud signing) lives outside the repo:
# ~/.appstoreconnect/mgg-upload.env sets MGG_ASC_KEY_PATH / MGG_ASC_KEY_ID / MGG_ASC_ISSUER_ID.
if [[ -z "${MGG_ASC_KEY_PATH:-}" && -f "$HOME/.appstoreconnect/mgg-upload.env" ]]; then
  set -a; source "$HOME/.appstoreconnect/mgg-upload.env"; set +a
fi
auth=()
if [[ -n "${MGG_ASC_KEY_PATH:-}" ]]; then
  auth=(-authenticationKeyPath "$MGG_ASC_KEY_PATH" -authenticationKeyID "${MGG_ASC_KEY_ID:?}" \
        -authenticationKeyIssuerID "${MGG_ASC_ISSUER_ID:?}")
fi

xcodebuild archive -project MilesGrantGolf.xcodeproj -scheme MilesGrantGolf -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" \
  -derivedDataPath "${MGG_DERIVED_DATA:-/Volumes/MGGDev/DerivedData}" \
  -allowProvisioningUpdates "${auth[@]}" \
  DEVELOPMENT_TEAM="$MGG_TEAM_ID" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" "${signing[@]}"

# Purpose-string guard: Apple rejects an upload (ITMS-90683) when a usage key is missing, which has happened twice
# with NSMotionUsageDescription. Stop here, before export or upload, if any required key is missing or empty.
check_purpose_strings() { local plist=$1; shift; local k missing=()
  for k in "$@"; do
    [[ -n "$(/usr/libexec/PlistBuddy -c "Print :$k" "$plist" 2>/dev/null)" ]] || missing+=("$k")
  done
  if (( ${#missing[@]} )); then echo "ERROR: $plist is missing purpose strings: ${missing[*]}" >&2; exit 1; fi; }
IOS_APP="$ARCHIVE/Products/Applications/MilesGrantGolf.app"
check_purpose_strings "$IOS_APP/Info.plist" NSMotionUsageDescription NSLocationWhenInUseUsageDescription \
  NSCameraUsageDescription NSLocalNetworkUsageDescription NSFaceIDUsageDescription
check_purpose_strings "$IOS_APP/Watch/MilesGrantGolfWatch.app/Info.plist" NSMotionUsageDescription \
  NSLocationWhenInUseUsageDescription NSMicrophoneUsageDescription NSHealthShareUsageDescription NSHealthUpdateUsageDescription
echo "Purpose strings OK"

# An unsigned archive carries no entitlements, and the export step only keeps entitlements it finds in the archived
# signatures, so App Store Connect rejected the Watch app (ITMS-90701: workout-processing without HealthKit).
# Ad-hoc sign each bundle inside-out with its entitlements file; the export re-signs them for distribution.
if [[ "${MGG_SIGNED_ARCHIVE:-0}" != 1 ]]; then
  APP="$ARCHIVE/Products/Applications/MilesGrantGolf.app"
  adhoc() { local bundle=$1 ent=${2:-}
    find "$bundle" -depth \( -name '*.framework' -o -name '*.dylib' \) -not -path "*/PlugIns/*" -not -path "*/Watch/*" \
      -exec codesign -f -s - {} \; 2>/dev/null || true
    if [[ -n "$ent" ]]; then codesign -f -s - --entitlements "$ent" "$bundle"; else codesign -f -s - "$bundle"; fi; }
  adhoc "$APP/Watch/MilesGrantGolfWatch.app/PlugIns/MilesGrantGolfWatchWidgets.appex" Config/WatchWidgets.entitlements
  adhoc "$APP/Watch/MilesGrantGolfWatch.app" Config/Watch.entitlements
  [[ -d "$APP/PlugIns/MilesGrantGolfWidgets.appex" ]] && adhoc "$APP/PlugIns/MilesGrantGolfWidgets.appex" Config/iOSWidgets.entitlements
  adhoc "$APP" Config/iOS.entitlements
fi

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
