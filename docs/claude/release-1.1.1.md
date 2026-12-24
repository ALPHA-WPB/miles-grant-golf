# Release 1.1.1 to the App Store (owner, 2026-12-24)

Owner: "move all those updates to the latest update and resubmit an update to the working iOS App Store", and triple
check the MG GOLF logo is used instead of the blank white golf ball, which nobody approved.

Must run on the Mac mini (Xcode). Steps:
1. Fresh clone of `main` (it holds change list 12, the 1.1.1 hole-picker / Back 9 fixes, and every merged PR since 1.0).
   Check `git log` for any finished iPhone/Watch branch not yet on `main` and merge it first.
2. Logo: put the full-size MG GOLF "ball on the grass" logo (1024x1024, no transparency) into
   - `ios/MilesGrantGolf/Assets.xcassets/AppIcon.appiconset/icon-1024.png`
   - `ios/MilesGrantGolfWatch/Assets.xcassets/AppIcon.appiconset/icon-1024.png`
   - `ios/MilesGrantGolf/Assets.xcassets/LaunchLogo.imageset/launch-logo@2x.png` (480 px) and `@3x` (720 px)
   The original was made on the Mac mini the week of 2026-12-21; only a 400 px copy is in git (`public/get/icon.jpg`).
   Do not upscale that copy. If the original can't be found, stop and ask the owner.
3. Check 1: open each file and look at it. Check 2: `ios/tools/testflight.sh` logo guard passes. Check 3: after
   archiving, look at the icon inside the archived .app (iPhone and Watch) and at the launch screen in the Simulator.
4. Version 1.1.1 is already set. Archive and upload with `MGG_UPLOAD=1 ios/tools/testflight.sh`.
5. In App Store Connect, create version 1.1.1, attach the build, write "What's New" from change lists 12 and 13, and
   submit for review. Optional queued item: a better first Watch screenshot (show the owner the choice first).
6. Update `ios/STATUS.json` and tell the owner the result.
