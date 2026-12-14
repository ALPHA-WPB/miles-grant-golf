<!-- Owner said "recode" 2026-12-14 (after 1:15 PM ET). This is version 0.7 (after 0.6 = list 7). Coded in the cloud, not yet built: the Mac mini builds and uploads it to TestFlight. -->
# iPhone change list 8 (held until Richard says "recode")

Items sent after the list 7 recode (2026-12-14 11:56 AM ET). When he says "recode", this becomes version 0.7.

1. **Clean fly-through screen** (2026-12-14 1:15 PM ET)
   - While the fly-through (fly-over) plays, hide every button, box and icon on Play: the right strip, the top bar,
     the score bar, the swing button, the rangefinder badge, everything. Only the 3D flight shows.
   - Instead, one permanent "Tap to stop flyby" button at the top of the screen, below the status bar / Dynamic Island
     (inside the safe area), centred, big and easy to hit. Nothing may sit on top of it or cover it.
   - It stays for the whole flight (replaces list 6 item 6's one-second fading layer, `FlyStopOverlay`).
   - Tapping it stops the flight and goes to the whole-hole view, as `skipFly()` does now. All the normal buttons come
     back as soon as the flight ends or is stopped.
   - A tap anywhere else on the 3D view can still skip the flight, as now.
