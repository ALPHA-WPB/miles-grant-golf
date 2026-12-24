# The picture people see when the app link is shared

- **App Store link** (apps.apple.com/app/id6841231327): Apple picks the picture and gives no setting for it. In version 1.0
  Messages shows `live-1.0/watch-01.png`, the first Apple Watch screenshot. Apple requires Watch screenshots for an app
  with a Watch app, so they cannot simply be removed.
- **Our link** (www.milesgrant.golf/get): the picture is ours, `public/get/share.jpg`. Use this one for sharing.

## Queued for the next App Store update: OWNER APPROVED 2026-12-24, ship in 1.1.1
1. New app icon "Ball on the grass" (the MG GOLF logo, made the week of 2026-12-21) in both the iPhone and Watch AppIcon sets
   AND the launch-screen logo (`LaunchLogo.imageset`). It is also the small logo in the link preview (`public/get/icon.jpg`,
   400 px only). Use the full-size 1024 original, not an upscale. `ios/tools/testflight.sh` now refuses to build while any
   icon or launch logo is still the old plain white golf ball.
2. Put a better-looking real Watch screen first in the Watch screenshots, since that is the one Messages shows today.
   Show the owner the choice first. Whether Messages then picks it up is expected, not documented by Apple: check after release.
