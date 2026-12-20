# iPhone change list 11: FINAL build before App Store launch (version 1.0)

Owner, 2026-12-20 11:39 AM ET: "code everything for hopefully what will be the final test flight app before we
launch it." (Items from his 2026-12-20 2:28 AM ET message; the bug fixes from it shipped in 0.9.1.)

1. **View from here = clean screen.** After tapping a spot on the fairway and "View from here", hide ALL other
   icons, boxes and the tab bar; show one "Close view" button. If nothing is touched for 5 seconds, return to the
   normal screen with all icons and distances. (The website got the same in PR 127; match it.)
2. **Weather on the opening screen.** At the very top, between the QR code and Help: temperature + current
   conditions icon, "Rain in N h" (hours until rain is next expected; "No rain expected" if none in the forecast
   window) and "Last rain N h ago" (hours since it last rained, Open-Meteo past_days hourly precipitation).
   Small, readable on the photo, no overlap with QR/Help on iPhone SE through Pro Max. Same data source as the
   Weather tab. (Website did this in PR 127; match its wording.)
3. **Remove guest login.** The opening screen offers only Apple, Google and email. Remove "Continue as guest"
   and any guest entry points (Me "Playing as a guest", guest prompts after 4-5 holes, etc.). An existing guest
   on an installed build lands on the opening screen to sign in (their phone-only rounds may stay local; don't
   delete data). The website already dropped its guest button (this PR). Note the App Review 5.1.1(v) risk
   (accounts required for non-account features); if Review objects, we bring guest back.
4. Version **1.0**. What's new: the three items above plus a one-line "Ready for launch".

Also include whatever the Watch thread merges for its final list (it goes to main without archiving).
Do ONE final archive from main after both are merged; tell me before archiving. Screenshots of each item,
put live, upload TestFlight, report the build number.
