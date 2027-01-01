# App review results: iPhone + Apple Watch (2026-12-31)

Done from the MacBook (no Xcode): a read of all 133 Swift files plus the current screenshots (App Store 1.0, brochure,
change list 12). **Not done yet, needs the Mac mini:** live simulator walk-through, speed/memory/battery measurements,
real-user crash reports (Xcode Organizer). Review only: no code was changed. The owner picks items for the next change list.

Effort: S = under an hour, M = a few hours, L = a day or more.

## Top 10

| # | Area | What's wrong | Why it matters to a golfer | Suggested fix | Effort |
|---|---|---|---|---|---|
| 1 | Safety | The forecast panel says "No lightning within 20 miles" if a lightning check EVER worked, even hours ago with no signal since (PlaySheets.swift:209). Expired alerts can show an "all clear" time already past. | A stale all-clear during a storm. | Show "last checked N min ago / can't check now" when the check is over 2-3 min old; drop expired alerts. | S |
| 2 | Lost scores | Finishing a round with weak signal: unsent holes are marked sent even if the upload failed, and the app can say "Your scores are saved" (AppModel.swift:494-505). | Holes silently missing from history, handicap and leaderboard. | Keep unsent holes in a saved queue and retry until they go through. | M |
| 3 | Lost scores | Start a round with no signal on the first tee and it is never attached to the account, even after signal returns (AppModel.swift:334). | Whole round missing from history. | Retry creating the round in the background once online. | S |
| 4 | Slow on weak signal | No short timeout on app network calls (60 s default); score uploads run before the lightning check and one after another. | Lightning checks delayed; finishing a round can hang for minutes. | 10-15 s timeout, lightning first, stop at the first failed upload. | S |
| 5 | Gloves / sunlight | Score +/- buttons 38 pt, putts +/- about 24 pt, "pick up" is small text next to the score, small close buttons (PlayScreen.swift:801-873). Apple's minimum is 44 pt. | Mis-taps every hole. | Make every play control at least 44 pt. | S |
| 6 | Crowded Play screen | 11 small side buttons (Help, Feels, wind, Rain, Radar, Sat/3D, Sound, Slope, Angle, Fly, Reset) with labels like "15h" and "RAIN" in tiny type, plus a 3-row score bar. | Hard to read in sun; the map is half covered. | Group the rarely used buttons (Radar, Sound, Angle, Reset) into one "more" button; bigger labels. | M |
| 7 | Text size | 333 fixed text sizes on iPhone, 41 of them under 12 pt (e.g. "Stay hydrated" at 6.5 pt); text ignores the phone's text-size setting. The Watch already handles this. | Older golfers and sunlight. | Switch to sizes that follow the setting, starting with Play and Scorecard. | L |
| 8 | Battery | During a round the phone checks the shared scorecard every 15 s even in solo rounds, plus lightning every 30 s; GPS runs at full accuracy from launch, even at home, and the Watch never switches GPS off after a round. | Phone or Watch battery running low by the back nine. | Only poll the scorecard when others are in the round; low-power GPS off the course; stop Watch GPS after the round. | M |
| 9 | Logo | Opening screen still shows "MG / GOLF" in gold serif letters, not the new ball-on-the-grass logo; the swing button ball says "MG GOLF 1972" in another style. | Brand doesn't match the new App Store icon. | Use the new logo on the opening screen (swing ball: owner's call). | S |
| 10 | Silent sign-out | Any "not signed in" answer from the server deletes the saved sign-in and signs the Watch out too, with no message (APIClient.swift:145). | Mid-round, scores stop syncing and nobody knows why. | Only sign out when the account check itself says so, and say why. | S |

## The rest

| # | Area | What's wrong | Suggested fix | Effort |
|---|---|---|---|---|
| 11 | Reliability | Starting a new round while the last one is still finishing can wipe the new card. | Clear the old round before uploading it. | M |
| 12 | Lost putts | Putt changes are sent once and never retried if that fails. | Queue them like scores. | S |
| 13 | Menus | Round history and Friends appear in both More and Me; Simple/Pro is in Me and in More > Accessibility; settings are split between the top of Me and Me > Settings. | One home for each item. | M |
| 14 | Friends | Five separate ways to add a friend (My golf code, Scan a code, Add nearby, Play together, Your friends). | Fold into "Add a friend" and "Play together". | M |
| 15 | Accessibility | The main swing button flashes every 0.6 s forever, plus about 9 other endless animations, ignoring Reduce Motion. | Honour Reduce Motion. | S |
| 16 | Accessibility | The forecast panel can only be closed by tapping it; VoiceOver users get stuck; weather icons unlabeled. One close button has no label. | Add a Close action and labels. | S |
| 17 | Battery | Celebration confetti keeps redrawing at full speed for as long as the round summary is open. | Stop it after 5 s. | S |
| 18 | Settings text | Settings still explains "Club tracking" although that feature is switched off. | Hide the text while it's off. | S |
| 19 | Watch wording | Shot toast says "Sound check (beta): Pure" — unclear to golfers. | e.g. "Clean strike" or hide until out of beta. | S |
| 20 | 3D smoothness | Every 3D frame searches the whole scene for the flag and labels. | Look them up once. | S |
| 21 | Tidy-up | An unused 3D view and a duplicated radar download. | Remove duplicates. | S |
| 22 | App Store page | Screenshots have no captions, the first is a busy map, and no Watch or scorecard highlight among the iPhone shots. | Short captions ("Yardages to the pin", "Green slope", "Apple Watch"). | S |

## What's good (no action)
Crash risk is low: no unsafe shortcuts on paths golfers hit; memory leaks handled; the 3D draws only when something
changes and heavy work is off the main thread; most icon buttons have VoiceOver labels; widgets, Watch screens, round
summary and weather are clear and readable.

## Still to do on the Mac mini
Simulator walk-through of every screen (large and small iPhone and Watch), first-time-user test, measured load time /
memory / frame rate on holes 1 and 18, battery over 18 holes, largest text size and VoiceOver pass, Xcode Organizer
crash and battery reports for 1.0 and 1.1.1. Add findings to this file.
