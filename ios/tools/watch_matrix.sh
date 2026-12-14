#!/bin/zsh
# Screenshot matrix for the Watch app: every screen on every watch size (40, 41, 42, 44, 45, 46, 49 mm), at the default
# text size and the largest accessibility text size. Output: ios/AppStore/watch-matrix/<size>mm-<text>/<screen>.png
#
#   ios/tools/watch_matrix.sh            # build once (Debug, simulator) and shoot everything
#   MGG_SKIP_BUILD=1 ios/tools/watch_matrix.sh
#
# Uses the Watch app's DEBUG demo mode (-watchDemo YES -watchScreen ...; see MilesGrantGolfWatch/WatchDemo.swift), so
# no GPS or phone is needed. Simulators are created if missing ("MGG Watch 40mm" ...) and deleted again at the end.
set -euo pipefail
cd "$(dirname "$0")/.."

DERIVED="${MGG_DERIVED_DATA:-/Volumes/MGGDev/DerivedData}"
OUT="AppStore/watch-matrix"
SCREENS=(${=MGG_SCREENS:-tee moving stopped atball green card scorecard map map-sat map-3d round round-idle offcourse
         holes permission-location permission-health permission-motion permission-microphone permission-notifications})  # MGG_SCREENS="tee map" for a few
EXTRA=("stopped:lightning8:-watchLightning 8" "tee:lightning15:-watchLightning 15" "moving:toast-shot:-watchToast shot"
       "moving:toast-pending:-watchToast pending" "tee:toast-round:-watchToast round" "moving:toast-saved:-watchToast saved"
       "moving:toast-gps:-watchToast gps" "tee:toast-ready:-watchToast ready" "moving:inflight:-watchInFlight YES"
       "map:map-far:-watchMapCrown 0.6" "map-sat:map-sat-far:-watchMapCrown 0.6" "map-3d:map-3d-far:-watchMapCrown 0.6")
SIZES=(${=MGG_SIZES:-40 41 42 44 45 46 49})  # MGG_SIZES="40 49" for a quick pass
TEXTS=("default:large:UICTContentSizeCategoryL" "ax5:accessibility-extra-extra-extra-large:UICTContentSizeCategoryAccessibilityXXXL")

runtime=$(xcrun simctl list runtimes -j | python3 -c '
import json,sys
r=[x for x in json.load(sys.stdin)["runtimes"] if x["platform"]=="watchOS" and x["isAvailable"]]
print(sorted(r,key=lambda x:[int(p) for p in x["version"].split(".")])[-1]["identifier"])')

devtype() {  # newest device type with this case size
  xcrun simctl list devicetypes -j | python3 -c "
import json,sys
t=[d for d in json.load(sys.stdin)['devicetypes'] if d.get('productFamily')=='Apple Watch' and '($1mm)' in d['name']]
print(t[0]['identifier'] if t else '')  # simctl lists newest first"
}

if [[ "${MGG_SKIP_BUILD:-0}" != 1 ]]; then
  xcodebuild build -project MilesGrantGolf.xcodeproj -scheme MilesGrantGolfWatch -configuration Debug \
    -destination 'generic/platform=watchOS Simulator' -derivedDataPath "$DERIVED" CODE_SIGNING_ALLOWED=NO | tail -3
fi
APP=$(find "$DERIVED/Build/Products/Debug-watchsimulator" -maxdepth 1 -name 'MilesGrantGolfWatch.app' | head -1)
BUNDLE=golf.milesgrant.app.watchkitapp
[[ -d "$APP" ]] || { echo "Watch app not built"; exit 1; }

created=()
for size in $SIZES; do
  type=$(devtype $size)
  [[ -z "$type" ]] && { echo "no simulator type for ${size}mm"; continue; }
  name="MGG Watch ${size}mm"
  udid=$(xcrun simctl list devices -j | python3 -c "
import json,sys
for r,ds in json.load(sys.stdin)['devices'].items():
  for d in ds:
    if d['name']=='$name' and d['isAvailable']: print(d['udid']); raise SystemExit")
  if [[ -z "$udid" ]]; then udid=$(xcrun simctl create "$name" "$type" "$runtime"); created+=$udid; fi
  xcrun simctl boot "$udid" 2>/dev/null || true
  xcrun simctl bootstatus "$udid" -b >/dev/null
  xcrun simctl install "$udid" "$APP"
  # The first launch on a fresh simulator can come up on the real first-run screen; throw one launch away.
  xcrun simctl launch "$udid" $BUNDLE -watchDemo YES -watchScreen tee >/dev/null 2>&1 || true; sleep 4
  for text in $TEXTS; do
    tname=${text%%:*}; rest=${text#*:}; tval=${rest%%:*}; tcat=${rest#*:}
    xcrun simctl ui "$udid" content_size "$tval" 2>/dev/null || true
    dir="$OUT/${size}mm-$tname"; mkdir -p "$dir"
    shoot() {  # screen, file name, extra args
      xcrun simctl terminate "$udid" $BUNDLE 2>/dev/null || true
      # simctl's content_size doesn't reach watchOS apps; the launch argument does.
      xcrun simctl launch "$udid" $BUNDLE -watchDemo YES -watchScreen "$1" -UIPreferredContentSizeCategoryName "$tcat" ${=3} >/dev/null
      sleep 3
      xcrun simctl io "$udid" screenshot "$dir/$2.png" >/dev/null 2>&1
    }
    for s in $SCREENS; do shoot "$s" "$s" ""; done
    for e in $EXTRA; do s=${e%%:*}; rest=${e#*:}; f=${rest%%:*}; a=${rest#*:}; shoot "$s" "$f" "$a"; done
    echo "${size}mm $tname done"
  done
  xcrun simctl ui "$udid" content_size large 2>/dev/null || true
  xcrun simctl shutdown "$udid" 2>/dev/null || true
done
for u in $created; do xcrun simctl delete "$u"; done
echo "Screenshots in ios/$OUT"
