# iPhone change list 3 (HELD: do not code until the owner says "recode")

1. Radar (Weather > Radar): the base map shows for ~1 s, then when the radar frames start looping the map goes black and only the rain clouds show. The map must stay visible under every frame. (Owner screenshot, 2026-12-13.)

2. Owner's fix list P1-P9 (pasted 2026-12-13 17:33 UTC), verbatim below. Note P4 replaces the earlier low (3-4.5 m) fly-through: now ~30 ft up, 100 ft orbit.

## Miles Grant Golf iPhone app: fixes after testing the TestFlight build

## P1. Overhead map: panning stutters (most important)
- After the fly-through ends and the overhead view appears, **dragging to pan stutters**. Pinch-to-zoom is smooth, but the next pan after a pinch stutters again.
- A screen recording from the owner (iPhone 13 Pro Max, hole 1) shows the map redrawing only about **15 times a second, unevenly, with pauses up to about 0.13 s** while panning. The phone can redraw 120 times a second. This points to how panning is coded, not a lack of power.
- Find and fix the cause. Likely suspects to check:
  - camera moves driven through SwiftUI state (the whole view re-evaluating on every drag event)
  - the 3D view not rendering continuously during the drag (redrawing only when something else changes)
  - pan and pinch gestures fighting, or pan math using the zoom level from before the last pinch
  - an animation, camera constraint or "follow" behavior pulling the camera back while the finger moves
- **Done when:** panning follows the finger at the display's full frame rate with no hitches, before and after a pinch, with a natural glide after letting go. Prove it with a screen recording measured frame by frame.

## P2. Overhead view: frame the whole hole, no wasted space
- After the fly-through it zooms out much too far.
- Frame each hole so the **farthest (back) tee box is at the bottom of the screen and the back of the green is at the top**, with the hole running bottom to top.
- No wasted space: fit the hole's full outline (tees, fairway, doglegs, green) into the part of the screen not covered by the app's buttons and cards.

## P3. Remove the big yardage sign over the green
- Remove the large "502 yds to the green" sign floating over the green. It is too distracting. Remove it from every map view.

## P4. Redo all 18 fly-throughs
- **Start behind the tee box** and fly **straight toward the pin**.
- **Doglegs:** follow the **middle of the fairway** (the hole's centerline). At the turn, slowly and fluidly turn the camera toward the pin.
- **Height:** about **30 ft above the ground**, along the line you'd want to hit the ball.
- **Trees blocking the tee view:** start higher, looking at the whole hole, then slowly come down to the tee, then continue at about 30 ft.
- **At the green:** come in, **hover about 100 ft from the pin**, make a **circular orbit around the pin** (one full, slow circle, about 10 s), then go to the overhead view framed as in P2.
- **Every camera move very smooth:** eased starts and stops, no jerks, steady frame rate the whole way.
- **Flag, same rules as the website:** a large flag marker at the pin while it's far away. As the camera gets close, the large marker goes away and a normal-size pin stands in the cup with its **flag waving in the wind's direction**.

## P5. Plays-like yardage (added on Claude's recommendation)
- When there's wind, show a **plays-like** distance to the pin next to the real one (e.g. "Plays 164"), adjusted for wind and elevation, with a small breakdown on tap.
- Reuse the shared plays-like calculation the Watch uses. The December status file lists plays-like as already built on the iPhone; if it exists but isn't visible on the main screen, make it visible there.
- Add a **Tournament mode** switch that hides plays-like, slope and club suggestions. The Rules of Golf don't allow them in official competitions.

## P6. Lock Screen Live Activity: the shot button seems to do nothing
- Tapping the shot button on the Lock Screen Live Activity shows no response; the screen then times out. The shot does seem to get recorded (the app later showed 6 shots), so the golfer can't tell whether it worked and taps again.
- **Fix: everything works from the Lock Screen, and the phone stays locked.**
  1. **First tap (at the ball, before or after the swing):** record the GPS spot at once. The Live Activity shows clear confirmation ("✓ Shot 6 marked"), with a haptic. The phone stays locked.
  2. **At the ball, tap "Tap at ball" again:**
     - register that the golfer is at the ball and record the shot
     - **say out loud** how far the ball was hit and how far it is to the pin ("Shot 6, 162 yards. 148 to the pin."), and show both on the Live Activity
     - the button is then ready for the next tap; this at-ball spot also starts the next shot
  3. **Tapping anywhere else on the Live Activity** opens the app, unlocking with Face ID as usual.
- **Verify on a real iPhone** that speech can play while the phone is locked during a round. If iOS doesn't allow it, show the numbers on the Live Activity with a haptic instead, and report it.
- **Stop accidental doubles:** taps within about 10 s at the same spot (within about 5 yd) count as one, and the confirmation says so.

## P7. Slope overlay wording
- Remove the "2018/2019 LiDAR" information from the slope display. Say only: **"Arrows pointing downhill are approximate."**
- If the elevation data's license asks for credit, move the credit to the app's About/credits page.

## P8. Hole 1 trial: slope heat map on the real 3D green
- **Hole 1 only for now.** Paint the slope heat map and downhill arrows **onto the 3D green itself** in the 3D course view, so golfers can pan, zoom and orbit around it, instead of a flat overlay image.
- **When it shows:** when the golfer taps **Slope**, and automatically when GPS shows they're standing on the green. Tapping Slope again hides it.
- True scale: never exaggerate the terrain. Use a fixed color scale (a set height per color band) so a flat green looks flat.
- Holes 2–18 keep the current overlay until the owner approves the hole 1 trial.

## P9. Fly-through loading screen
- Today the map's buttons and cards (To Pin, Shots, Set pin, the right-side buttons, the shot button) sit **on top of** the loading screen, so it looks like a background.
- Make it a proper loading screen that feels native to the app:
  - It **covers the map area**. The hole header, score bar and bottom tabs stay as they are.
  - The map's buttons and cards stay visible but **dimmed and not tappable** until loading finishes, then return to normal.
  - The loading content (spinning ball, progress ring, percentage, "Hole 14", par and yards, "Loading the fly-through…") sits in the clear space between the left and right button columns, so nothing overlaps it.
- **Fluid:** the ball spins smoothly at the display's frame rate, and the progress ring and percentage glide between updates instead of jumping.
- **Background:** close-up, top-down golf turf, filling the screen. Dense, vivid green blades with natural light and dark variation and a few thin tan/yellow dead blades mixed in. Use an original texture or a CC0 (public-domain) one, with its source recorded in the repo; never a watermarked stock photo. Very high resolution so it's sharp on every iPhone.
- **Contrast:** a **white outline stroke** around "Hole 14", the percentage and any other text that needs it to stay readable on the grass.
