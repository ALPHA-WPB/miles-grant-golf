# Questions for Richard (iOS + Watch app)

Answer by number, or say "use your defaults". Until answered, the build follows the **default** shown.
Write answers on the `Answer:` lines (or reply in the project thread and Claude will copy them here).

1. **Home-screen name.** Default: "Miles Grant". Answer:
2. **Who can download it.** Public on the App Store, free; anyone can see yardages, sign-in needed for scores and leaderboard. Default: yes. Answer:
3. **Sign-in options.** Apple and Google, same accounts as the website. Default: yes. Answer:
4. **3D course view in the app.** Default: not in version 1 (satellite map instead); add the 3D flyover later. Answer: YES, 3D course view in version 1 (Richard, 2026-11-30). Plan: reuse public/course3d/course.json and the web app's 3D shapes, rendered natively (SceneKit/RealityKit) on iPhone; Watch stays 2D.
5. **What a score records.** Default: strokes per hole, with optional putts. (Other options: fairways hit, greens in regulation, penalties.) Answer: (Built on the default 2026-12-01. Putts are kept on the phone: the server stores strokes only.)
6. **Game formats.** Default: stroke play with gross and net. (Others: Stableford, match play, skins.) Answer: (Built on the default 2026-12-01: gross and net on the scorecard and round summary.)
7. **Handicap.** Default: use the handicap from the website profile to show net scores. Answer: (The website profile has no handicap yet, so the golfer types their index in the Me tab; the app will use the profile's if the Worker ever sends `handicap_index`.)
8. **Leaderboard.** Default: same views as the website. Answer:
9. **Tees.** Default: all tees from the website, white selected first, remembered per golfer. Answer:
10. **Watch without the phone.** Default: yardages, scoring and shot marking work on the Watch alone; sign-in and sending scores go through the phone. Answer:
11. **Watch face complication** (yardage to the green on the watch face). Default: yes. Answer: (Built on the default 2026-12-01: hole + middle yardage in round, corner, wide and one-line styles. Add it by long-pressing a watch face > Edit > Complications > Miles Grant.)
12. **Shot tracking.** Default: distance of each marked shot only; no club-by-club stats in version 1. Answer:
13. **Lightning alerts.** Default: on for everyone, within 20 miles, with 10 and 5 mile updates and the 30-minute all clear. Answer:
14. **Look.** Default: same colors and style as the website (dark with gold buttons). Answer:
15. **Setting today's pins from the app.** Default: only admins, same as the website. Answer:
16. **App Store listing.** Default: free, Sports category, age 4+, support page www.milesgrant.golf, privacy policy at www.milesgrant.golf/privacy (Claude drafts it). Answer:
17. **TestFlight testers.** Default: just you first, then members you add by email in App Store Connect. Answer:
18. **Your devices.** Which iPhone and Apple Watch models do you use? (No default; helps test on the right screen sizes.) Answer: iPhone 13 Pro Max and Apple Watch Ultra 3 (Richard, 2026-11-30). Both supported by iOS 18 / watchOS 11 targets; simulators of both are set up and the apps run on them.

19. **Wind on the map.** Richard asked (2026-11-30) for moving wind lines drawn on the map in the wind's direction, faster for stronger wind. Done on the iPhone hole map; will also go on the 3D view. Default: also show a small arrow + mph on the Watch yardage screen (no moving lines there, to save battery). Built on this default 2026-12-01; 3D view has wind streaks too. Answer:

20. **Putts and handicap on the website.** They are on the phone and Watch only today (the Watch sends putts to the phone). Default: leave the server alone for version 1; later add `putts` to scores and a handicap to the profile (a database change, so it needs your OK). Answer:
21. **Course handicap.** Without the course's slope and rating, handicap strokes = your index rounded (half for 9 holes), given out by hole handicap. Default: keep that; if you send the white-tee slope and rating, Claude will use the full formula. Answer:
22. **App Privacy: account ID.** Apple counts an account ID as "User ID". The privacy manifests list name, email, scores and precise location but not User ID. Default: declare User ID (linked, app functionality, no tracking) in App Store Connect, and the app stream adds it to both `PrivacyInfo.xcprivacy` files. Precise location stays declared even though no app screen sets pins yet (admins do it on the website). Answer:
23. **Delete account inside the app.** Apple requires apps with sign-in to let people start account deletion in the app (guideline 5.1.1(v)); review may reject version 1 without it. Default: add a "Delete account" button on the Me tab that opens the website's contact page (plus a Worker endpoint later); the privacy policy says to contact through the website for now. Answer: GO (Richard, 2026-12-01: approve everything). Built: Me tab > Delete account (with confirmation) calls DELETE /api/me; server side is PR 8, merge after PR 7.
24. **Leaderboard screenshot.** The live leaderboard is empty (no finished rounds yet) and real golfers' names shouldn't go in a public repo, so there is no leaderboard screenshot. Default: ship with hole map, 3D, fly-over, scorecard and Me screenshots; add a leaderboard shot later from a test account. Answer:
25. **Privacy page.** `docs/privacy-policy.md` is a draft for www.milesgrant.golf/privacy; the website's current Privacy & Terms popup says location is "never sent to us", which is still true for golfers. Default: publish the draft as its own page at /privacy before App Review (Apple checks the URL). Answer:

26. **Phone starting the Watch workout.** When a round starts on the phone, the Watch starts its golf workout as soon as the Watch app is open (or is already open). Waking the Watch app from the phone on its own needs HealthKit on the iPhone app too (`startWatchApp`). Default: leave the phone alone for version 1; start with the phone round, the Watch's Start round page, or the Action button. Answer:
27. **"End round" on the Watch.** It ends and saves the workout in Health; the scorecard is still finished on the phone (finishing there also ends the Watch workout). Default: keep it that way. Answer:
28. **GPS route in Health.** The workout saves heart rate, calories and steps, not the walking route map. Default: no route in version 1. Answer:
29. **Lightning push: Time Sensitive.** Pushes and the app's own alerts ask for "time-sensitive" delivery so they break through Focus modes, but that only works with the Time Sensitive Notifications capability. Default: leave it off for now (alerts still arrive, just not through Focus); add the capability later if you want it. Answer:
30. **Lightning push: server setup.** The Worker side is written (docs/apns.md): it needs a new APNs key from the Apple Developer portal, two Worker secrets (APNS_KEY_ID, APNS_KEY_P8), your OK for the new `push_devices` / `push_state` tables in D1, and merging the push PR. Default: the app ships with push registration on; until the server is live the app keeps using its own on-device alerts, exactly as today. Answer:
31. **Lightning push: Workers and HTTP/2.** Apple's push servers only speak HTTP/2, and it isn't confirmed yet that a Cloudflare Worker reaches them that way. Default: try it as built after deploy (logs show "push:" lines); if Apple refuses, add a small relay. Answer:
32. **Lock Screen yardage while the phone is locked.** For the Live Activity's yardage to follow you while the phone is in your pocket, the iPhone app now keeps GPS on in the background during a round only (blue location pill in the status bar; it stops when you finish the round). This adds the "location" background mode, which App Review asks about and which uses more battery. Default: keep it (it's what golf GPS apps do; location still never leaves the phone). Other option: no background GPS, so the Lock Screen only updates the hole, score and lightning, and the yardage refreshes when you open the app. Answer:
33. **3D yardage over the flag.** The 3D view floats "N yds to the green" over the flag, measured from your tee marker to the middle of the green on the course data (e.g. hole 7 white: 106 measured vs 125 on the card). Default: keep the measured distance (true scale, same as the website's yardages from the tee); the card's yardage stays in the header. Answer:
34. **3D detail on the phone.** The 3D hole is now built on the 1 m LiDAR ground with a painted ground picture (about 0.35 m a pixel), 0.47-0.72 million triangles a hole, capped at 60 fps; simulator memory stays 100-160 MB while walking all 18 holes. Default: one detail level for all iPhones (no Low/High switch) until it is tried on your 13 Pro Max. Answer:
35. **Siri: "Score 4 on hole 7" in one breath.** Apple allows only one spoken value per Siri phrase, so naming a hole takes two steps: "Score hole 7 in Miles Grant", then Siri asks "How many strokes?" and you say "4". "I made a 5 in Miles Grant" (current hole) is one step. Default: keep it that way. Other option: a list of every "N on hole H" combination (216 values) so it's one phrase, which may make Siri mishear more often. Answer:
36. **Siri scoring with no round going.** "I made a 5" only records when a round is on in the app; otherwise Siri says to start a round first (so a stray command never creates a scorecard). Default: keep it. Other option: start a "just play" round automatically. Answer:

## Steps that need your hands (not questions)
- Sign in to Xcode with your developer Apple ID: Xcode > Settings > Accounts.
- Merge PR 7, then PR 8, then PR 9 (app sign-in, delete account, lightning push) on GitHub.
- Lightning push: create the APNs key and Worker secrets in docs/apns.md, then merge the push PR.
- Siri: once the app is on your iPhone (TestFlight), try "Hey Siri, how far to the green in Miles Grant" and "I made a 5 in Miles Grant" during a round. (The Simulator's unsigned build lists the shortcuts but refuses to run them.)
- Claude app: Settings > Claude Code > allow bypass permissions; then set the hourly task's mode to Bypass.
