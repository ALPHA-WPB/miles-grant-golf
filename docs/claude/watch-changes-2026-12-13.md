# Miles Grant Golf Watch app: changes after testing the TestFlight build

## How to use this
- The Watch app was rebuilt from the "Watch app redo" instructions, included in full at the end of this message for reference. The owner installed the TestFlight build on their Apple Watch and tested it. The changes below (A1 to A12) come from that test.
- **Where these changes and the original instructions disagree, these changes win.**
- Same ground rules as section 0 of the original:
  - work on the iOS branch, never `main`
  - no server or database changes
  - keep `ios/STATUS.json` and `ios/QUESTIONS.md` up to date
  - ask questions one at a time as clickable multiple choice, recommended option first
  - finish with one TestFlight build
- First, compare the current build with the original instructions and list anything from them that is missing or done differently (A11's satellite photo is one known case). Then make the changes below.

## A1. Pin distance replaces hole length
- The main screen shows the hole's length (e.g. 502 on hole 1). Remove it.
- Show the distance from the golfer to **today's actual pin** (the pin set on the website; if none is set, the green center).

## A2. Units
- Under 1,000 yards: whole yards (e.g. 158).
- 1,000 yards or more: miles with one decimal (e.g. 0.6 mi, 1.2 mi, 12.4 mi).

## A3. Main screen layout
- Left side: the pin distance, smaller than today.
- Right side: one shot button ("Ball here"), available for every shot, not only on the tee.
  - Tap it at your ball **before or after** you swing; both record the same spot.
  - The next tap, at your next ball, ends the last shot and shows its distance.
  - This one button replaces the separate "Tap at ball" (tee only) and "At ball" buttons from the original list.
  - The at-ball reminder settings from the original list (e.g. "Flash when you stop") now pulse this button.

## A4. Grass background with dark glass bubbles
Replaces the "dark background" part of the original list's look (section 2). Gold accents stay.
- **Background:** close-up, top-down golf turf, filling every page edge to edge.
  - Look: dense, vivid green blades with natural light and dark variation and a few thin tan/yellow dead blades mixed in, like the owner's reference photo.
  - **Do not use the owner's reference photo.** It is a stock image with a watermark. Make an original texture, or use a CC0 (public-domain) grass texture and record its source and license in the repo.
  - Very high resolution and seamless, at least twice the pixel size of the largest watch screen (49 mm Ultra), so it is sharp on every size. Compressed in the bundle, with decoded memory measured against the 3D map's memory cap.
  - Where a map or the green heat map fills the screen, it covers the grass.
- **Glass bubbles behind every piece of text, every number, icon and button,** so the grass never interferes:
  - dark smoked glass: background blur plus about 60% black tint
  - rounded or capsule shapes, with a thin light edge (about 20% white) so they read as glass
  - white text with gold accents, bold weights
  - On watchOS 26+ the system glass effect may be used only if it is just as readable with the dark tint; on older watchOS use a material plus the black tint.
- **Readable in direct sun:** text in each bubble must reach at least 7:1 contrast against the bubble when it sits over the brightest part of the grass. Front/back colors become a bright light blue and a bright red so they stay readable on dark glass. Check screenshots of every page on every watch size.
- **Lightning:** the 10-mile red edge glow must still be clearly visible over the green grass (stronger than over black if needed). It still never blocks touches.
- **Wrist down (Always-On):** keep the full grass background. The owner accepts the extra battery use; watchOS dims the screen as usual.

## A5. Designed for older golfers (applies to every change)
- Many users are older and won't know to use the Digital Crown. **Every page must be reachable by tapping a labeled button**; the Crown and swipes are optional shortcuts only.
- Large text, large tap targets (at least 44 pt), a picture **and** a word on every navigation button.
- Every page opened from a button has a large, clearly labeled **Back** button, so nobody gets stuck on a page.

## A6. Info strip becomes a scrolling ticker
- The strip on the main page keeps the same items: hole number, shot number, wind direction and speed, front and back of the green, and the rest from the original list.
- It now **scrolls continuously right to left, like a stock ticker**, instead of flipping between items.
- **Touch and hold pauses it; it resumes on release.** (This replaces the earlier left/right swipe with a 10-second pause.)
- Default speed is **Slow**: each item stays fully readable for about 3 seconds as it passes. iPhone setting: Slow / Medium (about 2 s) / Fast (about 1.75 s) / Off. Off shows the items as a still, readable list.
- Text and numbers in the ticker sit on the dark glass from A4.

## A7. Main page: Scorecard and Map buttons
- Main page layout, top to bottom:
  1. pin distance on the left (A1–A3) and the **Ball here** button on the right
  2. the ticker (A6)
  3. a bottom row of two big buttons side by side: **Scorecard** (scorecard picture + the word "Scorecard") and **Map** (map picture + the word "Map")
- Tapping either one opens that page; no Crown needed.
- The bottom buttons stay inside the screen's safe area on every watch size (original section 2 rule: nothing under the curved corners).

## A8. Scorecard page: simple and large
- **Remove the 18-hole grid.** The hole numbers are far too small to read.
- Show only, in large type:
  - **score vs par**: one big number, e.g. "+3", "Even", "−1"
  - **total strokes and holes played**, e.g. "41 strokes · thru 9"
- No per-hole detail on the watch; golfers see hole-by-hole scores on the iPhone.
- Scores are still entered with the end-of-hole card from the original list ("5 on Hole 7?" with − / + and Save).
- Large **Back** button to the main page (A5).

## A9. Auto-return to the main screen
- The owner got stuck on the Map page and didn't know swiping was the way out.
- **Any page or card other than the main screen goes back to the main screen after 8 seconds with no touch.** A touch is any tap, swipe or Crown turn.
  - Each touch restarts the 8 seconds, so someone actively using the map (scrolling, tapping for distances) is never cut off.
  - Applies to Scorecard, Map, Round & workout, lightning details, the club picker, and anything added later.
- **Exception: the green view** stays up while the golfer is on the green. Once GPS shows they've walked off the green (with the same small buffer and dwell used to open it), the main screen returns.
- **End-of-hole score card** ("5 on Hole 7?"): if it times out, **save the auto-counted score as shown** and show a short "Hole 7: 5 saved" note on the main screen. The golfer can change it later on the iPhone. (The watch Scorecard page has no per-hole editing; see A8.)
- The Back buttons from A5 still work at any time.

## A10. Markers on every map (2D, satellite, 3D)
- The original list (section 8) shows the golfer only on the 2D hole map. Now **all three map views** show:
  - **The golfer's GPS location:** a clear "you are here" dot (blue with a white ring, pulsing gently), updating as they walk or ride. It must stay easy to see over the satellite photo and the 3D ground.
  - **Their shots on this hole:** small numbered dots where each shot was marked, joined by a line in shot order.
- The 2D hole map keeps the pin, as in the original list.

## A11. Fix: Satellite must be a real aerial photo
- **Bug in the current build:** the Satellite option shows a drawn, digital-looking map, not a photo. The original list (section 8) asked for a real satellite image.
- **With a connection** (phone nearby, or watch Wi-Fi/LTE): show **Apple Maps satellite imagery** of the hole.
  - Verify it is available in SwiftUI `Map` on the app's minimum watchOS.
  - If it isn't, have the iPhone make satellite snapshots of each hole with MapKit and send them to the watch, after checking that Apple's MapKit terms allow this.
- **Without a connection:** show **real aerial photos of each hole stored on the watch**, so a photo always appears.
  - Use public-domain aerial imagery (for example USDA NAIP, or county aerial photos if they are public domain). Record the source and license in the repo.
  - Each hole is cropped and turned so the tee is at the bottom and the green at the top, sharp enough to see greens, bunkers and water.
- The Satellite view keeps everything else the other maps have: the Crown scroll from the golfer toward the pin, tap for distance, and the markers from A10.
- **Check:** on a real watch, the Satellite view must show a photo both with a connection and in airplane mode. Include screenshots of both.

## A12. Asking permission: plain explanations, and a microphone that never keeps sound
### Explainer screens before each system permission prompt
- Show them at the moment the permission is first needed (the first round start), not at app launch.
- One screen per permission: large text in plain words (A5), **one button labeled "Continue"** that always leads straight to Apple's permission prompt.
  - No "Not now", close or exit button, and no "Allow" or "Enable" wording. App Review has rejected pre-permission screens that let people skip the system prompt or used that wording.
  - The golfer says yes or no in Apple's own prompt.
- These screens are **exempt from the 8-second auto-return (A9)**, so nobody is rushed while reading.
- **Verify on the minimum watchOS which system prompts each feature actually triggers,** and make the screens match. Never claim something that isn't true. Possible prompts:
  - Location (yardages)
  - Health (the round as a workout)
  - Motion & Fitness (swing and movement detection)
  - Microphone (shot sound)
- Use the same wording in the app's usage-description strings, in a **Privacy** part of the iPhone's Watch settings, and in the privacy policy.

### Suggested wording (adjust only to stay accurate)
- **Automatic shot marking (motion).**
  - "Miles Grant can notice when you swing and mark where your ball was, so you don't have to tap. It uses your watch's motion sensors during your round."
  - "If you say no, everything else still works. You just tap **Ball here** yourself for each shot."
- **Shot sound check (microphone).**
  - "Miles Grant can listen for the click of your club hitting the ball, to tell a real shot from a practice swing and rate how clean the strike sounded."
  - "The microphone turns on only for a moment while you swing. The sound stays on your watch, is never recorded, saved or sent anywhere, and is not used to listen to conversations."
  - "If you say no, everything else still works. You just won't get the shot sound rating, and now and then a practice swing may count as a shot (you can undo it)."
- **Keep working with your wrist down (Health/workout), only if verification shows it is needed.**
  - "Miles Grant runs your round as a golf workout, so yardages and shot marking keep working when you lower your wrist. Heart rate, calories and steps go to the Health app."
  - "If you say no, yardages, maps and scores still work while the screen is on."
  - Say exactly what stops, as found in testing.

### Microphone rules (changes the original list's section 6)
- **No round-long listening.** Replace the original "rolling ~1.5 s buffer during the round" with **swing-triggered listening**:
  - The microphone opens only when the real-time motion stream sees a backswing start.
  - It keeps about 1 second around the impact, then closes.
  - Verify the microphone starts fast enough during the backswing. If it doesn't, report it rather than going back to round-long listening.
- **Analysis only:** measure loudness, timing and pitch of the impact sound in memory, then erase it right away.
  - Never write audio to a file, never send it to the phone or the internet.
  - No speech recognition, transcription or voice analysis of any kind.
  - Only the resulting grade (e.g. "Pure") is kept.
- **App Store privacy label:** Apple counts data as "collected" only when it is sent off the device. Audio that is processed on the watch and discarded is therefore not declared as collected. The privacy manifest and policy must say exactly this.
- **Turning it off:**
  - The microphone and auto swing detection each have an iPhone setting (and the watch quick toggle for swing detection).
  - If the golfer declined in Apple's prompt, the iPhone setting says so in plain words and opens the system Settings page where it can be turned on.
- **Tests: deny each permission one at a time on a real watch** and confirm everything else still works:
  - **Microphone off:** only the sound grade and sound-based practice-swing filtering stop.
  - **Motion off:** only auto swing detection stops; movement states (moving/stopped) fall back to GPS speed alone.
  - **Health off:** record exactly what stops, and put that in its explainer screen.
  - Write the results in `ios/STATUS.json`.
- **Legal caution:** Florida requires everyone's consent to "intercept" a conversation, meaning to acquire its contents with a device. The swing-only window, the no-speech rule and never saving audio exist to stay clearly outside that. **Have a Florida lawyer review the microphone feature before the public App Store release.**

---

# Original instructions (for reference)

## 0. Context and ground rules
- Repo: `ALPHA-WPB/miles-grant-golf`. The iOS + Watch code is on branch `ios-app` under `ios/`. `main` is the live website, and a push to `main` deploys it, so never push there.
- Work on a new branch made from `ios-app` (suggested name: `watch-redo`). Follow `CLAUDE.md` and `ios/README.md`. Ask questions one at a time, as clickable multiple choice with the recommended option first. Never use `git add -A`. The repo is public, so commits must contain no secrets, emails or personal details.
- The current Watch app on TestFlight is unusable. **Build a new Watch app** (target `MilesGrantGolfWatch`): replace all of its screens, view models and feature logic.
- **Keep the shared engine** in `ios/MGGKit`: `Course`, `Geo`, `HoleDrawing`, `PlaysLike`, `Wind`, `Lightning`/`LightningNotifier`, `Scoring`, `ShotTracker` (clubs, tracked shots), `SyncMessage`, `APIClient`, `TokenStore`, `Voice`, `LocationTracker`, `RoundWorkoutTrigger`. Also keep the course data (`public/course3d/course.json`: tee/green/fairway/bunker/water/spine polygons per hole) and the 1 m LiDAR terrain file `terrain.mggt`. Extend these instead of duplicating them, and add tests for anything you change.
- Keep the watch-face complication (`MilesGrantGolfWatchWidgets`) and the Smart Stack Live Activity working on the new data model. Carry over the existing Siri/App Intents and the Ultra Action Button intent, but don't add new ones.
- The iPhone app redesign is on hold. On the iPhone, change only: (a) a new **Watch settings** section, (b) **club distances**, (c) the sync and round-start plumbing below.
- The website server stores strokes only. Putts, penalties, fairway hit and green in regulation stay on the phone and watch (synced between them). **No server or database changes.**
- Minimum is watchOS 11, as today.
- **Delivery:** build everything below, then upload **one TestFlight build** at the end. Keep `ios/STATUS.json` (milestones, log) and `ios/QUESTIONS.md` up to date as you go.

## 1. Works alone or with the phone
- **Without the iPhone** (left in the cart or at home), the watch runs a full round: yardages, shot marking, at-ball distances, green view, map, scoring and lightning.
- If the watch has **Wi-Fi or cellular**, it uploads scores straight to the website server (existing `APIClient` endpoints) and checks the lightning feed (`/api/lightning`) itself. Otherwise it queues everything and syncs when it reconnects.
- **No sign-in on the watch.** The phone hands its sign-in token to the watch over WatchConnectivity; the watch keeps it in its Keychain. Without a token, the watch still works as a guest; only uploads wait.
- **Sync phone ↔ watch, both ways:**
  - settings and club distances (set on the phone)
  - round started/ended, current hole
  - shots (start and end GPS spots, club, auto/manual)
  - per-hole scores: strokes, putts, penalties, fairway hit, green in regulation
  - Use `updateApplicationContext` for the latest state, `transferUserInfo` for queued events (scores, shots), and `sendMessage` when the other device is reachable.
  - Each hole carries an edit timestamp, and the newest edit wins. Uploads are de-duplicated by round + hole, so the phone and watch never double-post.

## 2. Screen layout: every watch size, nothing under the curves
This is the main complaint about the current build: text at the bottom runs into the rounded corners and can't be read.
- Support **every watch that runs watchOS 11+**: SE 40/44 mm, Series 6 40/44 mm, Series 7/8/9 41/45 mm, Series 10/11 42/46 mm, Ultra 1/2/3 49 mm.
- Delete the fixed small/large split (`WatchSize.isLarge`) and the `.padding(.trailing, 10)` patches. Lay out from the real container size and safe area:
  - Use `NavigationStack` toolbar placements (`.topBarLeading`, `.topBarTrailing`, `.bottomBar`) for corner controls, so the system places them correctly on each bezel.
  - Use `.scenePadding()`, `ViewThatFits` for shorter alternatives, `lineLimit(1)` + `minimumScaleFactor`, and `@ScaledMetric` with caps.
- **No text in the curved bottom corners.** The bottom-most element is either a full-width button or nothing. Long text shrinks or shortens; it never wraps under a corner.
- Must still fit when the golfer turns on **larger text** (Dynamic Type, including accessibility sizes).
- **Look:**
  - The website's dark background with gold (`#D4AF37`) accents.
  - Giant pin yardage, readable at arm's length in sun; at most about 3 lines of text per screen.
  - Distances color-coded: **front blue, middle white, back red**.
- **Proof:** simulator screenshots of every screen on 40, 41, 42, 44, 45, 46 and 49 mm, at default and the largest accessibility text size, saved in the repo (e.g. `ios/AppStore/watch-matrix/`). Check each one: no clipped or overlapping text.

## 3. Screens (kept simple; most features live on the iPhone)
Vertical pages; Digital Crown and vertical swipe move between them:
1. **Main**: a smart screen that changes by itself (section 4).
2. **Scorecard**: current hole entry, plus a compact round summary.
3. **Map**: 2D / satellite / 3D toggle (section 8).
4. **Round & workout**: start/end round, heart rate, calories, steps, and the only two quick toggles on the watch: **Voice mute** and **Auto swing detection** on/off.

**Lightning** shows over every page (section 10). Everything else (all other settings, sign-in, leaderboard, full 3D flyover, handicap, pins) stays on the iPhone.

## 4. Main screen states (the core experience)
Movement comes from GPS speed and Core Motion activity. Use tunable constants, starting at: moving > 0.6 m/s for 3 s; stopped < 0.3 m/s for 3 s.
- **On the tee** (inside the hole's tee-box polygon, before the tee shot): Hole · Par, giant middle-of-green yardage, front/back, plays-like, wind arrow + mph, and a **Tap at ball** button for marking manually.
- **Moving** (walking or riding after a shot):
  - Top, always shown: live distance from the last shot spot, in large type.
  - Below it, an **auto-rotating strip** that advances every **1.75 s**. The speed is an iPhone setting (1.75 / 3 / 4 / 6 s / off). The golfer can **swipe left/right** through it; a swipe pauses auto-rotation for 10 s.
  - Strip items: (a) front / middle / back to the green from here; (b) "Hole 7 · Shot 2 · +3 today"; (c) wind + weather.
  - The strip uses horizontal swipes only, because the Crown is reserved for page changes and the map.
- **Stopped** (stopped at least 20 yd from the shot spot): static view showing distance to the pin (large), distance from the last shot, and the **At ball** button.
- **At ball tapped:** record the ball's resting spot, then **show and say**:
  - shot distance ("Drive, 247 yards" for a tee shot on a par 4/5; otherwise "Shot 2, 162 yards")
  - distance to the pin, plays-like, front and back
  - a **club suggestion**: the club whose distance (from the golfer's club distances, section 9) is nearest the plays-like yardage
  - This at-ball spot becomes the start of the next shot.
- **On the green**: switch to the green view (section 7) if that setting is on.
- **Hole finished** (left the green toward the next tee, or entered the next tee box): the scoring card appears (section 6), then the screen moves to the next hole. The hole also auto-advances when the golfer enters the next tee box; manual next/previous controls remain.

**At-ball reminder settings** (on the iPhone; all four are switches):
| Setting | Default |
|---|---|
| Flash when you stop: At ball pulses gold, plus one haptic | **ON** |
| Always show At ball button, even while moving | OFF |
| Auto-mark on next swing: if At ball was never tapped, the next swing's spot ends the previous shot | **ON** |
| Flash only once per shot | OFF |

## 5. Marking shots: auto swing detection, screen tap, Action Button
- **Ways to mark a shot's start:** auto swing detection (default ON), the **Tap at ball** button, and the **Ultra Action Button**. No Double Tap gesture.
- Every auto-marked shot shows "Shot 2 marked · Undo" for about 5 s with a light haptic.
- **GPS quality:** reject fixes worse than 15 m horizontal accuracy; wait up to 3 s for a better fix before marking.
- **Sensors:**
  - The round runs as an HKWorkoutSession (golf), which keeps GPS and motion running with the wrist down.
  - On **Series 8+ and Ultra**, use **CMBatchedSensorManager**: 800 Hz accelerometer and 200 Hz device motion. It only works during a workout, and Apple's WWDC23 session uses exactly this for golf swings: find impact in the 800 Hz accelerometer, and the swing start from rotation about gravity in device motion.
  - On **SE 2 and Series 6/7**, fall back to CMMotionManager device motion at 100 Hz, which gives lower confidence and makes the microphone matter more.
  - Handle the watch on **either wrist** (`WKInterfaceDevice.wristLocation`, crown orientation); signs flip between the lead and trail arm.
- **Swing profile.** Build a small state machine or classifier, not a single g threshold. Phases:
  1. address: near-still ≥ 0.5 s (helpful, not required)
  2. backswing: smooth rotation, about 0.7–1.2 s
  3. top: rotation reverses
  4. downswing: very fast; top to impact is about 0.23–0.29 s in published wrist-sensor work
  5. impact: a sharp, very short shock/vibration spike in the 800 Hz accelerometer at the bottom of the downswing
  6. follow-through and finish: deceleration, then still
- **Swing classes:**
  - full swing (driver, wood, iron)
  - partial swing (chip, pitch)
  - putt (slow pendulum, low rotation, small impact tick)
  - not a swing (walking, waving, cart bumps, club in bag)
  - Each detection gets a confidence score.
- **Where swings count:**
  - **Tee box** (golfer inside the tee polygon from course.json): a fast full swing is the **tee shot** (driver or iron off the tee).
  - **Fairway and rough:** full swings anywhere on the hole count too.
  - **Chips and putts are also detected.** They are less reliable, so mark them as *pending*: a gentle haptic plus a one-tap confirm/undo. On the green, putts feed the putt count.
  - Ignore swings while moving faster than walking (in a cart).
- **Practice swings:** if there are several swings within about 10 m in a short window, keep the one with a real impact (motion jolt and/or microphone click). If none had an impact, keep the last one.
- **Tuning:**
  - Keep thresholds as named constants. Locally store per-swing **features only** (no raw audio) from confirmed and undone shots, so thresholds can adapt to the golfer over time.
  - Add a DEBUG-only capture that saves motion traces, plus unit tests that replay recorded traces in MGGKit.
  - Start from published research, but treat every number as a starting point to calibrate on real swings.

## 6. Microphone: real hit check and strike grade
- An iPhone setting, **ON by default**, listening on **every full swing** (not only on the tee).
- Ask for microphone permission at the first round start. If it's denied, fall back to motion only.
- **On-device only:** a rolling audio buffer of about 1.5 s during the round, analyzed and thrown away. **No audio is ever saved or sent.** Update the privacy manifest and usage string.
- **Real hit vs practice swing:** look for a loud, very short broadband transient lined up (within about ±30 ms) with the motion impact spike. A practice swing has only a "whoosh" with no transient.
  - Another golfer's hit can have a transient too, but it won't line up with **your** motion, so ignore it. This matters when playing in a group.
- **Strike grade:** Pure / Good / Thin or Fat / Miss, shown after the shot. These are heuristics to calibrate, not ground truth:
  - **Pure:** one crisp transient with a fast decay, energy in the higher band (clean click or ping).
  - **Off-center (toe or heel):** harsher and lower-pitched, with more ringing. Research ties off-center hits to a harder feel, and clubface ring below about 3–3.8 kHz to unpleasant sound. The 800 Hz accelerometer also shows more shaft vibration.
  - **Thin:** sharp, thin, clicky.
  - **Fat:** a dull low "thud", often ground contact just before the ball (a two-part or smeared transient).
  - **Miss/whiff:** a full swing with no transient.
  - Show a grade only when confidence is high; otherwise show none. Label it "Sound check (beta)".
- **Verify on a real watch** whether the microphone keeps working with the wrist down during the workout. If watchOS blocks it, document that and fall back to motion only when the screen is off.

## 7. Green view (heat map)
- Auto-opens when GPS puts the golfer **inside the green polygon**, with a small buffer and about 3 s of dwell so GPS jitter doesn't flicker it. An iPhone setting turns the auto-switch on/off; it is always reachable by tapping.
- **Heat map** of the green from `terrain.mggt` (1 m LiDAR) at **true scale. Never exaggerate terrain** (an owner rule). Use a fixed color scale with a fixed height per color band (e.g. 3 inches), never stretched to fill the colors, so a flat green looks flat. Label the real high-to-low drop.
- **Slope arrows** show which way the green drains (arrow length = % slope).
- **Break line** from where the golfer stands to the hole: likely putt path, "breaks left/right", "uphill/downhill X in". Label it as an estimate.
- **Distance to the hole in feet** on the green. Use today's pin from the website if one is set, else the green center. Note that watch GPS is ±3–5 m.

## 8. Map (one swipe away)
- A toggle between: **2D hole map** (drawn from course.json: fairway, green, bunkers, water, golfer, pin), **2D satellite** (pre-shrunk per-hole tiles bundled or cached on the watch), and **3D low-detail**.
- **Digital Crown:** starts **zoomed in at the golfer's position** and scrolls along the hole's centerline (the `spine` feature) **toward the pin**. The map isn't freely pannable, so vertical page swipes still work.
- **Tap the map for distance:** tap, or move the Crown target, to see yards from the golfer to the target and from the target to the pin.
- **3D low-detail:**
  - current hole only
  - low-poly ground decimated from `terrain.mggt`, painted surfaces, no trees or buildings
  - loaded on hole change and released when leaving
  - SceneKit (available on watchOS) or a lighter custom renderer
  - **must not crash:** measure memory on the smallest supported watch, set a hard cap, and fall back to 2D on a memory warning
  - the iPhone keeps the full-detail 3D

## 9. Club distances (iPhone setting, synced)
- An editable table; the golfer can turn off clubs they don't carry. Starting values: Driver 220, 3W 180, 5W 170, Hybrid 165, 3i 160, 4i 155, 5i 150, 6i 140, 7i 130, 8i 120, 9i 110, PW 100, GW 85, SW 70, LW 55 (yards).
- Used for the club suggestion at the ball.
- Optionally show the golfer's average tracked distance per club next to each entry as a hint; it never changes the table automatically.

## 10. Lightning on the watch
- **Within 20 mi:** a small bolt with miles and direction, plus **one haptic tap**. No tint.
- **Within 10 mi:**
  - a soft, slow (about 2 s) **red glow pulsing around the screen edge** at low opacity, plus a **lightning bolt button** showing miles and direction
  - it must **never block touches** (the overlay passes touches through) or hide the yardages
  - no extra haptic beyond the standard alert
  - **Tapping the bolt dismisses** the red glow; a small static bolt stays while lightning is within 20 mi
  - It **comes back** after dismissal if a new strike is 3+ mi closer than at dismissal, or within 5 mi.
- **Clearing:** the alert ends quietly using the phone's existing 30-minute rule (30 min with no strike in range). No spoken all-clear.
- **Data:** from the phone when it's reachable, otherwise the watch polls `/api/lightning` itself over Wi-Fi/LTE. Reuse `MGGKit/Lightning` rules and add the 10 mi tier to them.

## 11. Voice
- Plays through **AirPods if connected, otherwise the watch speaker**.
- **iPhone settings:** Voice on/off (default ON), voice volume, "Mute when wrist down" (default ON: speak only when the wrist is raised or the golfer just tapped, so it never talks during someone else's swing).
- **Watch quick toggle:** Voice mute.
- Reuse `MGGKit/Voice` for wording.

## 12. Scoring on the watch (syncs both ways)
- **Strokes are auto-counted:** marked shots + putts + penalties. At the end of a hole, a card asks "5 on Hole 7?" with +/- and **Save**.
- **Putts:** counted from on-green putt detections (confirmed), editable with +/-.
- **Penalties:** one-tap "+1 penalty" (water, OB).
- **Fairway hit and green in regulation** are auto-guessed from GPS and editable:
  - fairway hit: the tee shot (par 4/5) ended inside the fairway polygon
  - green in regulation: on the green in par − 2 strokes
- The watch guides the golfer: shows which shot they're on, and on the card says what's counted ("3 shots + 2 putts").
- Scores go to the server as strokes only (existing API), from the phone or directly from the watch on Wi-Fi/LTE. Everything else stays on the devices.

## 13. Round start and end
- A round starts **when started on the iPhone** (the watch follows), or **automatically when the golfer arrives at the 1st or 10th tee** (inside the tee polygon for about 20 s). Auto-start shows "Round started · Hole 1 · Undo" and also starts the round on the phone if it's reachable. A watch start or end always mirrors to the phone, and vice versa.
- Starting a round starts the golf **workout** (GPS and swing detection with the wrist down; heart rate, calories, steps to Health).
- The round ends after the last hole's score is saved, when the phone finishes the round, or with End round on the Round page. Ending saves the workout.
- **No battery-saving modes.**

## 14. Tests and checks before the TestFlight upload
- **MGGKit unit tests:**
  - swing classifier on recorded traces (full, chip, putt, practice, walking, cart)
  - mic/motion alignment logic
  - the main-screen state machine (tee → moving → stopped → at ball → green → hole done)
  - auto stroke count, fairway hit, green in regulation
  - lightning tiers and the return-if-closer rule
  - sync merge (newest edit wins, no double upload)
  - club suggestion
- The screenshot matrix from section 2.
- Watch builds with no warnings. 3D map memory is measured on the smallest watch and stays under the cap across all 18 holes.
- Then one TestFlight build. In `ios/STATUS.json`, add the build number and a short "what to try on the course" list for the owner: swing auto-marking, At ball flash and voice, green view, lightning glow, scoring card.

## Research basis (for calibrating the swing and sound logic)
- Apple WWDC23 "What's new in Core Motion" (CMBatchedSensorManager, golf swing example): https://developer.apple.com/videos/play/wwdc2023/10179
- Notes on that session: https://wwdcnotes.com/notes/wwdc23/10179
- Wrist-worn IMU golf swing tracking (Scientific Reports, 2024): https://www.nature.com/articles/s41598-024-59949-w
- Smartwatch IMU golf swing reconstruction (top-to-impact about 0.23–0.29 s): https://arxiv.org/pdf/2606.22876
- Driver acoustics and vibration modes (Penn State): https://www.psu.edu/news/research/story/problem-noisy-driver
- Golf impact sound and feel (Journal of Sound and Vibration papers): https://core.ac.uk/download/288382442.pdf and https://core.ac.uk/download/288382443.pdf
- Impact and sound analysis for golf equipment (patent): https://patents.google.com/patent/US9245457
