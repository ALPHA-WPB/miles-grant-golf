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

20. **Putts and handicap on the website.** They are on the phone only today. Default: leave the server alone for version 1; later add `putts` to scores and a handicap to the profile (a database change, so it needs your OK). Answer:
21. **Course handicap.** Without the course's slope and rating, handicap strokes = your index rounded (half for 9 holes), given out by hole handicap. Default: keep that; if you send the white-tee slope and rating, Claude will use the full formula. Answer:

## Steps that need your hands (not questions)
- Sign in to Xcode with your developer Apple ID: Xcode > Settings > Accounts.
- OK to deploy the Worker sign-in change (merging PR 5 does it).
- Claude app: Settings > Claude Code > allow bypass permissions; then set the hourly task's mode to Bypass.
