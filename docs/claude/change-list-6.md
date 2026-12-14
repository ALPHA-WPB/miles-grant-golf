<!-- Owner said "recode" 2026-12-14 11:37 AM ET. This is version 0.5. -->
# iPhone change list 6 (held until Richard says "recode")

Items sent after the final list 4 + 5 build (202612132352).

1. **Lock Screen Live Activity timeout** (2026-12-13 11:33 PM ET)
   - End the Live Activity as soon as the round ends.
   - Also end it 15 minutes after the app was last used or closed. Show it again when the app is active again.
   - Implementation notes: track last-used time. During a round, the background location updates can end the activity once 15 minutes pass with no app use. Also set the activity's staleDate to last use + 15 min, so the system greys or ends it even if the app is suspended. Use dismissalPolicy .immediate on end.

2. **Fly-through finish at the green** (2026-12-14 11:31 AM ET; fly-throughs are otherwise "okay")
   - When the fly-through stops at the green, drop the camera 25% lower before the circular pan.
   - Make the circular pan around the hole twice as fast.
   - During the circular pan, show the green slope heat map on the green.
   - Finish the circle back at its starting point, then reverse to the tee as it does now.

3. **Friends screen fits on one screen** (2026-12-14 11:34 AM ET, screenshot of More > Friends > My golf code)
   - The QR and every option below it (Scan a friend's code, Add nearby, Text an invite) must show without scrolling on every iPhone, SE included. Shrink the QR as needed; it stays scannable.
   - Also seen in the screenshot: two back controls stacked ("< More" plus an extra "<" circle bar). Keep only one.

4. **About: real version numbers and "What's new"** (2026-12-14 11:34 AM ET)
   - The version must go up with each revision; it is still 0.1. Each "recode" version raises the minor number. The recodes so far count as 0.1 to 0.4, so lists 4 + 5 are 0.4 and the next recode is 0.5. Fix builds in between raise a third number (0.4.1, 0.4.2).
   - Under the version on About, list the main public-facing changes since the previous version, in plain words.

5. **Simple and Tournament off the Play screen** (2026-12-14 11:36 AM ET)
   - Remove the Simple button from Play's right strip. Put the Simple/Pro switch under More > Accessibility and under Me > Settings.
   - Tournament mode: a toggle only in Me (Settings) with a clear explanation of what it does. No Tournament control on Play.
   - Slope is always on Play, never greyed out. (Already done in the slope fix build, 2026-12-14.)

6. **Skippable first fly-through** (2026-12-14 11:36 AM ET)
   - Keep the automatic fly-through the first time a hole opens, since people play the holes several times a week and shouldn't be stuck in it.
   - For the first second, show a very basic translucent layer with a "Tap to stop flyby" button near the middle of the screen, then fade the layer away. Tapping anywhere on it stops the fly-through.
