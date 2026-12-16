# iPhone change list 10 (version 0.9; Richard said recode 2026-12-15 11:01 PM ET)

1. **Club suggestion on the iPhone, like the Watch** (2026-12-15 10:39 PM ET)
   - Watch today: after "At ball" it suggests the club in your bag whose distance is closest to the plays-like
     distance to the pin (club distances from Me > Apple Watch > Club distances; WatchSettings.swift 153-161,
     PlayState.swift 306-315). Phone today only has the club-tracking chip ("Your 7i ≈ 152 yd").
   - How to integrate on the phone: asking Richard (where it shows, spoken or not, tie to tracking chip,
     Tournament mode).
   - Decided: shows next to the To pin box ("Suggested: 7 iron"), always visible, updates as you walk.
   - Spoken: default = only after Tap at ball (he skipped the question; his to change).
   - On/off switch for club suggestions in Settings and in the profile (Me).
   - First-time question: on the FIRST hole, after the first shot (the drive) is marked, pop up: "Would you like club
     suggestions on or off?" (can be changed later in Settings). Briefly explain that club yardages can be set in
     Settings, and say exactly how to get there (e.g. Me > Settings > Club distances). Ask once.
   - Fit with club tracking (decided): pre-select the suggested club in the club pick; once enough shots are tracked
     for a club, use the golfer's real average for that club instead of the typed-in distance.
   - Tournament mode (decided): hides the suggestion and its spoken line.

2. **3D view gets lost / Reset view** (2026-12-15 10:42 PM ET)
   - Panning/pinching took him "halfway across the map" until he only saw sky or ground; he had to pinch a lot to
     get back. Fix the camera so it can never leave the hole area or point at only sky/ground (clamp target,
     distance and tilt). AND add a "Reset view" button on the Play screen that snaps back to the hole's normal
     view (he asked for it unless the drift can be fixed; do both).

3. **Back to the opening screen** (2026-12-15 10:56 PM ET)
   - A way to get back to the opening screen (MG GOLF photo, sign-in buttons) from More and from Me.
   - Decided: an "Opening screen" button in More and in Me shows the opening screen while staying signed in
     ("Signed in as …" + Continue, like the daily welcome). Nothing lost; Continue goes to Play.

## Ship
Version 0.9. What's new lists the club suggestion, Reset view / steadier 3D camera, and the Opening screen button.
Screenshots: the To pin box with a suggestion, the first-hole question, club pick pre-selected, Tournament mode
without it, Reset view before/after a lost camera, Opening screen from More and Me. Put it live, upload TestFlight.
