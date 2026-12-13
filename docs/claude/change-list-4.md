# iPhone change list 4 (RECODE given 2026-12-13 20:10 UTC: code all of it)

1. Daily opening screen (2026-12-13 18:11 UTC): even when signed in, the first open each day shows the MG GOLF opening
   screen with "Signed in as <name>" and a button to continue into the app, plus a Sign out button. Later opens the same
   day go straight back to where they left off (never interrupt a game). Add "Continue your last round" on that screen
   when there's an unfinished/partial round (e.g. front 9 yesterday, back 9 today); it reopens it (the server reopens an
   auto-closed round when a new score is posted).

2. Sounds across the iPhone app (and the Watch app; coordinate with the Watch thread) (2026-12-13 18:14 UTC):
   - BUG: turning Sound on plays nothing on the opening screen.
   - Opening screen: when it first loads, a clean, loud driver "ping" hitting the ball.
   - Opening screen birds: a short, quick, not-annoying bird chirp at alternating 12 s / 15 s gaps, cycling through
     three different bird sounds (A, B, C, repeat).
   - Fountain in the opening image: gentle water dripping/splashing sound.
   - Tapping any sign-in button (Google, Apple, email, guest): a golf ball dropping into a cup and rattling around.
     (This swaps the earlier plan: cup sound on sign-in, driver sound on screen load.)
   - Sounds through the rest of the app too (to propose at recode). All respect the Sound on/off pill.

3. Haptics and tap sounds (2026-12-13 18:16 UTC), phone and Watch:
   - Haptics ONLY on: Tap before swing / Tap at ball, In the hole, Set new pin location.
   - Almost every tap gets a sound: an app "click" for buttons like Weather. Bottom tab bar items get a different sound
     from the right-side map buttons; viewing a shot location gets its own sound; "View from here" plays a whoosh, as if
     flying into the 3D view.
4. View from here (2026-12-13 18:16 UTC): REMOVE the phone-motion/compass look-around (not fluid). Always face the pin;
   look/move around with finger drags only. (Motion permission may then be unneeded; keep NSMotionUsageDescription only if
   motion is still used elsewhere, e.g. the Watch swing.)

5. Simple / Pro mode (2026-12-13 18:20 UTC): a Settings choice plus an on-screen toggle. Simple (accessibility, for older
   players) shows only: distance to the pin, distance from the last shot, and one BIG tap square at the bottom for
   Tap before swing / Tap at ball. Everything larger and easy to read. Shots still measured. No 3D: a 2D overhead map
   only. Most other icons hidden. (More Simple-mode items may be added from the coordinator's suggestions.)
6. Handicap (2026-12-13): owner doesn't know handicaps; include easy handicap tracking/posting however we judge best
   (e.g. a WHS-style handicap index estimate from completed rounds, clearly labelled unofficial; link out for official
   GHIN posting).
   Simple-mode extras chosen by the owner (18:21 UTC; #6 Help button NOT wanted):
   a. Big end-of-hole score entry (large −/+ and Save).
   b. Auto next hole on reaching the next tee.
   c. Voice on by default, slower; says the pin distance when stopped at the ball.
   d. Front, middle and back as three large numbers; no plays-like or slope.
   e. Full-screen lightning/heat warnings with a strong haptic.
   f. No timeouts or pop-ups (tour, auto-return and fly-through off).
   g. High contrast, no glass, readable in sun.
   h. "Where's my ball?": the 2D map marks the last shot.
   i. Buttons at least twice normal size, well spaced.

7. Tab bar (2026-12-13 18:23 UTC): the Play tab goes in the MIDDLE of the bottom bar and is slightly bigger than the
   other tabs.
8. Pause / end round (18:23 UTC): one small "Pause" button on the main Play screen; tapping it asks "Pause this round"
   or "End round". On the next app open with a paused round, ask "Continue this round" or "Start a new round"
   (ties in with item 1's daily opening screen). Always say "round", never "game", anywhere in the app.

9. Email round as PDF (2026-12-13 18:30 UTC): on the round summary, an "Email round" button (plus Share) that builds a
   PDF on the phone: page 1 = score summary (to par, front/back, birdies/pars/bogeys, putts, longest shot, weather,
   duration); then one page per hole with the 2D overhead map and every recorded shot drawn as lines/dots with yards,
   and the hole score. Opens the Mail compose sheet with the PDF attached (share sheet fallback). Built on the existing
   shared round report.

10. More / Me / Admin screens (2026-12-13 18:33 UTC):
   - More: replace the top banner/segmented tabs with big, graphical, attractive buttons (icon + label tiles) that are
     easy for older players to see and navigate between More's areas.
   - Me and Admin: much nicer layout; each box/card gets a thin white stroke so it separates from the green-on-green
     background.

11. Me page redesign (2026-12-13 18:37 UTC):
   - Not an "editing" look: show the real name with the email underneath as plain text (no "Name:" / "Email:" fields).
     Editing goes behind an Edit button.
   - Everything as graphical tiles with picture backgrounds: Round history, Friends, Settings, etc. as square buttons
     side by side, easy to see.
   - Delete account at the very bottom, with a clear warning after it's pressed that it fully deletes the account and
     all data.
   (Friends / play with friends: options being given to the owner by the coordinator; NOT on the list yet.)

12. Friends (owner picked options 1, 2, 4 at 18:38 UTC):
   - Every account has a real display name chosen at sign-up (Apple private relay emails can't identify people).
   - "My golf code" QR on the Me page and on the Add a friend screen.
   - Opening screen: one big "Add a friend" tile -> screen with your QR at the top, then two large buttons:
     "Scan a friend's code" (in-app camera) and "Add nearby" (phones close together, Bluetooth/Nearby Interaction or
     MultipeerConnectivity), plus a small "Text an invite" link (invite URL).
   - Scanning the QR with the normal iPhone Camera also works: universal link opens the app, or the App Store/TestFlight
     if not installed.
   - Play with friends: start a round together with one live shared scorecard.
   - Server: friends/invite-link changes need live DB changes -> ask the owner with a card at recode time.
   Update 18:40 UTC: friend options (QR, Scan, Add nearby, Text invite) live under More > Friends AND on the Me page.
   Opening screen top-left: a small QR icon button (not a permanent full QR; too small to scan), tapping it opens the
   full-size code with Scan / Add nearby.

13. Fly-through, flag and slope mode (2026-12-13 19:08 UTC, from build 202612131903):
   Fly-through (all holes):
   - Too many twists and turns. Fly a DIRECT, straight line; almost no left/right turning. Change ELEVATION to clear
     obstacles (fly over trees), stay well away from obstacles. Flying between two trees is fine only if the trees are
     outside the tee-to-flag line (e.g. hole 18: through the 2 trees on the way to the tee box, straight to the dogleg
     turn, then a very slight pan left to face the flag).
   - Near the green: keep a straight line to the pin (today it heads at palm trees in the middle of the fairway).
   - At the pin: back out slightly, then a full orbit with the ENTIRE green visible the whole time; then fly backwards
     in reverse all the way back to the first tee box.
   - Per hole: #1 twisting; #2 goes around a tree then straight, should go straight over it; #3 goes hard left first,
     should fly over the trees then lower and hover to the pin; #4 swings out of the course into another hole before
     heading to the flag; #5 moves left before going straight; #6 start farther back, straight until the slight dogleg left.
   - Verify numerically: max heading change per second, total turning, and clearance from every tree, per hole; send a
     short clip per hole.
   Flag and pin: black outline (stroke) on flag and pin; slightly bigger, visible from anywhere on the hole; big flag when
   far away, shrinking to the real flag near the green.
   Slope mode:
   - Camera limited to the green only: about 100 ft circle around the pin; pinch/two-finger can't move you across the
     course (too sensitive today on hole 1).
   - Heat map smooth (no square blocks) and covering the whole green including the fringe/collar, not just the top.
   - Auto-off: if slope isn't touched for 10 s, slope mode turns itself off.
   - Stop fly-through (19:09 UTC): while a fly-through plays, the bottom-left fly-through icon becomes "Stop"; tapping it
     jumps straight to the post-fly-through overview framed from the farthest tee to the flag (hole 1's current framing is
     "perfect"; keep it).

## Server API for friends and shared rounds (cloud session, live on main; no database change needed)
- `GET /api/friends/code` -> `{code, url, name}`. `code` goes in the "My golf code" QR and is what "Add nearby" sends
  between phones (MultipeerConnectivity/NearbyInteraction). `url` (https://www.milesgrant.golf/api/invite/<code>) is the
  "Text an invite" link. The page it opens has an "Open in the MG GOLF app" button using `mggolf://friend/<code>`:
  register the `mggolf` URL scheme, and add a universal link for `/api/invite/*` (applinks entitlement plus
  `public/.well-known/apple-app-site-association` with the team ID; check that the file gets served).
- `POST /api/friends/code {code}` -> adds AND accepts the friendship at once (it was in person or by invite) ->
  `{status:"accepted", friend:{id,name}}`. In-app camera QR scanning uses AVFoundation (camera usage string needed).
- Play with friends: the round creator's `round.join_code` (4 chars) is shown as a QR/code. Others call
  `POST /api/rounds/join {joinCode, teeSelection}` -> `{round, roundPlayer}` (max 4 players). Then each player posts
  their own scores as now. `GET /api/rounds/:id/card` -> `{round, players:[{name, me, holes:[{hole,strokes,putts}]}]}`
  gives the live shared scorecard: poll it about every 15 s during a shared round.
- Display name: sign-up must ask for a real name (users.full_name), which is what friends see.
