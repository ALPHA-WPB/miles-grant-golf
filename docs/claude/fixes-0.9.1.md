# 0.9.1 fixes (Richard, 2026-12-20 2:28 AM ET; bugs in shipped work, coded now)

1. **Slope mode trap.** In full-screen slope mode, tapping the green opens "View from here" and he can't get out.
   In slope mode a tap on the green must not start View from here (or anything that hides the Exit button).
   Exit must always work. Check in the simulator: slope mode, tap green several times, Exit works.
2. **No sound unless the app is open on screen.** The opening screen's sounds (birds, fountain, ambience) keep
   playing after the screen dims/locks or the app goes to the background. Every sound (opening ambience, birds,
   taps, voice except a spoken shot result the golfer just asked for while the app is active) must stop when
   scenePhase is not .active, and must not start while inactive. Also stop when the opening screen isn't the
   visible screen. Check: open the opening screen, lock the phone / swipe home → silence.
3. **Background activity after 10 minutes.** The blue location indicator around the lock-screen clock stays on
   long after the app was last used. If the app has not been opened/used for 10 minutes (and no shot was
   marked in that time), stop background location updates and end the Live Activity; start again when the app
   is opened or a round action happens (including Lock Screen Tap before swing, if still active). Keep the
   existing 15-minute-after-close Live Activity rule consistent (make it 10).

Ship as 0.9.1 (What's new: "Slope mode no longer gets stuck in View from here. No sounds when the app isn't on
screen. Background location and the Lock Screen activity stop after 10 minutes without use."). Put live, upload.
