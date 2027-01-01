# Full app review: iPhone + Apple Watch (owner chose this, 2026-12-31)

Goal: a ranked list of improvements for MG GOLF on iPhone and Watch. **Review only: change no code.** The owner picks
items afterwards; picked items go on the next change list (the "recode" rule in CLAUDE.md applies).

Runs on the Mac mini (Xcode + simulators). Use the current `main` build (1.1.1).

## What to go through
1. **Every screen, both devices:** opening/sign-in, hole picker, Play (2D, 3D, satellite, fly-through, slope, wind),
   scorecard, round summary, history, friends, weather and radar, More, Me (settings, delete account), widgets,
   lock screen, Live Activity, and every Watch screen (yardages, maps, Tap at ball, hole picker, workout, complication).
   Try iPhone 17 Pro, a small iPhone (17e), and Apple Watch 46 mm plus a small Watch.
2. **First-time user:** fresh install, no account: is it clear what to do in the first 30 seconds?
3. **On the course:** one-handed use, sunlight readability (contrast), glove-sized tap targets, how many taps to
   record a score or mark a shot.
4. **Speed and stability:** cold start time, hole load time, memory footprint and frame rate on holes 1 and 18
   (signature holes first), battery over a simulated 18 holes, any hangs or warnings in the console.
5. **Accessibility:** largest Dynamic Type, VoiceOver labels on all buttons, Reduce Motion, colour contrast.
6. **Consistency:** the same words, icons and colours for the same things on iPhone, Watch and the website;
   the MG GOLF ball-on-the-grass logo everywhere (never the old white ball or MGG badge).
7. **Crashes from real users:** Xcode Organizer crash, hang and battery reports for 1.0 and 1.1.1.
8. **App Store page:** listing text, screenshots order, keywords, What's New.

## Output
`docs/claude/app-review-results.md`: one table ranked by impact, columns: #, area, what's wrong or could be better,
why it matters to a golfer, suggested fix, effort (S/M/L), with a screenshot for each visual item
(`docs/claude/app-review/`). Top 10 first, then the rest. Plain words, no code. Then tell the owner it's ready.
