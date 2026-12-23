# Change list 12 (version 1.1): TestFlight only, NO App Store update

Owner, 2026-12-22 11:30 PM ET: "start rebuilding those, but don't upload it to the iTunes store for an update yet."
TestFlight builds are fine (standing rule). Do **not** submit 1.1 to App Review until the owner says so.

1. **Green slope painted on the 3D green on all 18 holes**, the same as the hole 1 trial: full screen, colours and
   arrows on the green, auto-on when standing on the green, Exit button, 10 s auto-off. `PlayScreen.slopeOn3D` is now
   `is3D` (it was `is3D && currentHole == 1`). Check every green in the simulator (screenshot each), and check memory and
   frame rate on the biggest greens.
2. **Opening screen weather: one thin line across the whole top** (both opening screens). Temperature, conditions,
   rain in / last rain on a single 28 pt capsule, full width, shrinking text to fit. QR code, Help and sound sit below it.
3. **Sound control is just a small speaker icon** (36 pt circle) that toggles on/off, no "Sound on/off" words.
   VoiceOver label unchanged.

Held, not in this list: new app icon, Watch weather map.

## Added 2026-12-22 11:34 PM ET (same 1.1 batch)

4. **Wind button on Play (top right) opens a wind compass overlay**, not the 6-hour forecast and not the Weather tab:
   the Weather tab's dial that turns with the phone, big in the middle. Tap anywhere to close; closes by itself after
   5 s. (`WindCompassOverlay` in PlayScreen.swift.) Temperature and Rain buttons still open the forecast.
5. **Weather tab: last rain / last 24 h / last 7 days moved up** from the bottom to right under the temperature + compass card.
