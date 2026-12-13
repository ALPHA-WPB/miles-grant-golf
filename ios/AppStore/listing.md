# App Store listing: Miles Grant Golf (iPhone + Apple Watch)

Copy-and-paste text for App Store Connect, version 1.0. Based on what the app does today (December 2026) and on
Richard's defaults in `ios/QUESTIONS.md` question 16: free, Sports, age 4+, support page www.milesgrant.golf,
privacy policy www.milesgrant.golf/privacy. Character limits are Apple's; counts are given where it matters.

Bundle IDs: `golf.milesgrant.app` (iPhone), `golf.milesgrant.app.watchkitapp` (Watch). iPhone only (no iPad).
Home-screen name: "Miles Grant".

---

## App information

| Field | Value |
| --- | --- |
| Name (30 max) | **Miles Grant Golf** (16) |
| Subtitle (30 max) | **Yardages, 3D holes & scores** (27) |
| Primary category | Sports |
| Secondary category | Health & Fitness (optional; leave blank if unsure) |
| Price | Free, no in-app purchases |
| Availability | All countries (the course is in Florida, but there is no reason to limit it) |
| Content rights | Does not contain, show or access third-party content that needs rights (map imagery is Apple Maps; weather and lightning are public data) |
| Copyright | 2026 Miles Grant Golf |
| Support URL | https://www.milesgrant.golf |
| Marketing URL | https://www.milesgrant.golf |
| Privacy Policy URL | https://www.milesgrant.golf/privacy (draft text in `docs/privacy-policy.md`; the page must be live before submitting for review) |

## Promotional text (170 max)

> GPS yardages, a 3D fly-over of every hole, live wind and lightning alerts for Miles Grant. On your iPhone and Apple Watch. Free and unofficial.

(146 characters. Can be changed any time without a new build.)

## Description (4000 max)

> The free, unofficial golf companion for the Miles Grant course in Stuart, Florida.
>
> YARDAGES THAT FOLLOW YOU
> See front, middle and back of the green from where you stand, updated as you walk. When today's pin has been
> set, the big number is to the pin. Off the course, distances are shown from your tee so you can plan ahead.
>
> EVERY HOLE ON THE MAP
> A satellite view of each hole, turned so the tee is at the bottom and the green at the top, with a line from you
> to the flag.
>
> 3D HOLE VIEW AND FLY-OVER
> Switch to 3D to see the hole built from real elevation data at true scale: fairways, greens, bunkers, water,
> trees and houses. Drag to look around, pinch to zoom, or tap "Fly the hole" to glide from the tee to the green.
>
> WIND YOU CAN SEE
> Moving wind lines drift across the hole the way the wind is blowing, faster when it is stronger, with the
> speed in mph and an arrow showing whether it is helping or into you.
>
> LIGHTNING ALERTS
> If lightning strikes within 20 miles, you get an alert and a buzz, another when it moves closer, and an
> all-clear 30 minutes after the last nearby strike.
>
> SCORECARD AND LEADERBOARD
> Keep score hole by hole with simple + and - buttons. Sign in with Apple or Google (the same account as
> www.milesgrant.golf) to save your rounds and appear on the club leaderboard. Scores are kept on your phone if
> you lose signal and upload on their own when you are back in coverage. No account? You can still score a round
> on your phone.
>
> APPLE WATCH
> Big, glanceable yardages on your wrist; turn the Digital Crown to change holes. Enter your score, mark a shot
> and walk to your ball to see how far it went, count your swings, and see a wind arrow. Add the watch face
> complication to see the hole and yardage to the green without opening the app.
>
> PRIVATE BY DESIGN
> No ads and no tracking. Your location is used on your device to work out distances; it is not stored or shared.
>
> Distances are GPS estimates for casual play and can be off by a few yards. Not for tournament use.
>
> This is an unofficial app created by a member's son, free for all members and guests. It is not affiliated with, endorsed by, or operated by Miles Grant
> Country Club.

## Keywords (100 max, comma separated, no spaces)

```
golf,gps,yardage,rangefinder,scorecard,leaderboard,flyover,3d,wind,lightning,stuart,florida,course
```

(98 characters. Apple already indexes the name and subtitle, so "Miles", "Grant", "golf" there count too.)

## What's New in This Version (version 1.0)

> First release: GPS yardages, satellite and 3D hole views with fly-over, live wind, lightning alerts, scorecard,
> leaderboard and an Apple Watch app with a watch face complication.

---

## Age rating answers (result: 4+)

Apple's age rating questionnaire (2025+ version). Answer **None / No** to everything:

| Question | Answer |
| --- | --- |
| Cartoon or fantasy violence | None |
| Realistic violence | None |
| Prolonged graphic or sadistic realistic violence | None |
| Profanity or crude humor | None |
| Mature or suggestive themes | None |
| Horror or fear themes | None |
| Medical or treatment information | None |
| Alcohol, tobacco or drug use or references | None |
| Simulated gambling | None |
| Sexual content or nudity | None |
| Graphic sexual content and nudity | None |
| Contests | None |
| Unrestricted web access | No (sign-in opens Apple's or Google's sign-in page in a system sheet only) |
| User-generated content | No (golfers' names appear on the leaderboard, but there is no posting, chat or free text) |
| Messaging and chat | No |
| Advertising | No |
| Gambling | No |
| Loot boxes | No |
| Parental controls / age assurance | No |
| Health or wellness topics | No |

Made for Kids: **No** (it is a general-audience golf app; "4+" is only the content rating).

---

## App Privacy ("nutrition label") answers

Matches `ios/MilesGrantGolf/PrivacyInfo.xcprivacy` and `ios/MilesGrantGolfWatch/PrivacyInfo.xcprivacy`, and what
the code sends (`ios/MGGKit/Sources/MGGKit/APIClient.swift`, `Wind.swift`).

**Do you or your third-party partners collect data from this app?** Yes.

**Tracking:** No. The app does not track users, has no ads, no analytics SDK and no third-party SDKs at all.
No tracking domains.

### Data types to declare

| Apple category > type | Collected | Linked to user | Used for tracking | Purpose | Why |
| --- | --- | --- | --- | --- | --- |
| Contact Info > Name | Yes | Yes | No | App Functionality | Shared by Sign in with Apple / Google when you sign in; shown on the leaderboard and in "Me" |
| Contact Info > Email Address | Yes | Yes | No | App Functionality | Shared by Sign in with Apple / Google; identifies the account; never shown to other golfers |
| Location > Precise Location | Yes | Yes | No | App Functionality | Declared to match the privacy manifests and the admin pin feature (`APIClient.setPin`, `PUT /api/pins/{hole}` sends an admin's GPS spot for today's pin). No screen calls it yet, so today the app never sends anyone's location |
| User Content > Gameplay Content | Yes | Yes | No | App Functionality | Rounds and hole-by-hole scores, saved to the account and used for the leaderboard (`/api/rounds`, `/api/scores`) |
| Identifiers > User ID | Yes | Yes | No | App Functionality | The account ID and sign-in session token (see note below) |

Not collected: health and fitness data (swing counting runs on the Watch and is never sent), coarse location,
contacts, photos, browsing or search history, purchases, financial info, usage data, diagnostics, device ID,
advertising data, sensitive info.

Notes for whoever fills in the form:
- **Precise location** is declared because the privacy manifests declare it and the shared API client can send an
  admin's pin position. As of this build no screen sets pins (admins do it on the website), so the app sends no
  location at all. Over-declaring is safe for review; under-declaring is not. For golfers the location never
  leaves the phone or Watch: yardages are worked out on the device, and requests for wind
  (Open-Meteo) and lightning use the course's fixed coordinates, not yours.
- **User ID** is not in the privacy manifests yet (those files belong to the app streams). Apple counts an account
  ID as "User ID", so declaring it in App Store Connect is the safe answer. See `ios/QUESTIONS.md` question 22.
- Signed-out golfers send nothing personal: the app only fetches today's pins, the leaderboard, wind and
  lightning, and a signed-out round stays on the phone.
- Network calls made by the app: `www.milesgrant.golf` (the Worker API: sign-in, me, rounds, scores, history,
  leaderboard, pins, lightning) and `api.open-meteo.com` (current wind at the course, fixed coordinates, no key,
  no personal data). Map tiles come from Apple Maps.

### Account deletion (App Review guideline 5.1.1(v))
Apps that let people create an account must let them start deleting it from inside the app. Today the app has
Sign in / Sign out only. Until an in-app "Delete account" exists, App Review may reject the build. See
`ios/QUESTIONS.md` question 23 for the default plan.

---

## Screenshots

In `ios/AppStore/screenshots/`, made in the Simulator from this branch's code (iPhone status bar set to 9:41, full
battery, dark mode; the Watch simulator cannot override its clock). iPhone shots are JPEG (quality 80) because
satellite imagery makes PNGs 6 MB each; App Store Connect accepts JPEG or PNG. Watch shots are PNG.

| Slot in App Store Connect | Device used | Size (px) | Files |
| --- | --- | --- | --- |
| iPhone 6.9" display (required) | iPhone 17 Pro Max, iOS 26.5 | 1320 x 2868 | `iphone-6.9-1..5-*.jpg` |
| iPhone 6.5" display (optional when 6.9" is given; Apple scales 6.9" down otherwise) | iPhone 13 Pro Max, iOS 26.5 | 1284 x 2778 | `iphone-6.5-1..5-*.jpg` |
| Apple Watch (any one size; Ultra 3 is accepted) | Apple Watch Ultra 3 (49mm), watchOS 26.5 | 422 x 514 | `watch-ultra-1..2-*.png` |

Upload order and suggested captions (captions are not part of the images):
1. `1-hole-map`: "Yardages that follow you" (hole 1 satellite map, front/middle/back from your spot, wind lines + 8 mph)
2. `2-3d-view`: "Every hole in true-scale 3D"
3. `3-flyover`: "Fly the hole from tee to green" (end of the fly-over, flag in view)
4. `4-scoring`: "Score as you play" (hole 9 map with the + / - score buttons)
5. `5-3d-scoring`: "3D view, wind and your score together"
- Watch 1 `yardages`: hole 1 from the fairway with the wind arrow; Watch 2 `from-tee`: off the course, distances from the tee.

Not captured (no tap automation was available in this run, and launch arguments only reach the Play tab):
Scorecard, Leaderboard and Me tabs, the Watch score / shot pages, the watch face complication, and the lightning
banner (it only shows when real lightning is within 20 miles). The live leaderboard is also empty and would show
real names. Re-take after the iPhone and Watch streams merge so the shots match the build that is submitted.

How they were made (repeatable): build with `xcodebuild ... -derivedDataPath /Volumes/MGGDev/DerivedData-C build`,
`simctl install`, `simctl privacy <id> grant location golf.milesgrant.app`, `simctl location <id> set <lat>,<lng>`
(a point on the hole's fairway), `simctl status_bar <id> override --time 9:41 ...`, launch with `-show3D YES|NO`
(and `-MGGAutoFly YES` in Debug for the fly-over), seed a round in progress with
`simctl spawn <id> defaults write golf.milesgrant.app round -data <hex of {"scores":{...},"hole":9}>`, then
`simctl io <id> screenshot`. Use a separate simulator for the Watch: other streams install their builds on the
shared ones.

## App Review notes (paste into "Notes")

> Unofficial golf companion for the Miles Grant course (Stuart, FL, USA). Yardages are only live on the course; elsewhere the
> app shows distances from the tee, so every screen can be reviewed from anywhere. No account is needed to try
> yardages, the 3D view, wind and scoring. Sign in with Apple or Google is optional and only needed to save rounds
> to the leaderboard. Lightning alerts appear only when real lightning is within 20 miles of the course, using
> NOAA GOES satellite lightning data.

Sign-in required for review: No (all main features work signed out).
