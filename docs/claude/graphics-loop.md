# iPhone 3D graphics improvement loop

Richard (2026-12-13): "run nonstop and make sure that the graphics are getting higher resolution and better."
The Mac mini session works through this list without waiting for a change list. An hourly scheduled task on the Mac
picks the loop up again if it stops ("if a loop is already running, do nothing").

## The loop

0. Touch `/Volumes/MGGDev/graphics-loop.lock` at least every 30 minutes while working (the hourly backstop
   does nothing while it is fresh).
1. Pull `main`; work on branch `claude/project-thread-0f9uzl` (restart it from `main` after each merge).
2. Take the next open item below and implement it.
3. Build (own derived data: `/Volumes/MGGDev/DerivedData-P`) and run in the iPhone 17 Pro simulator
   (`CBFB09DF-9F94-436E-A48A-96A7A590A24E`).
4. Take before and after screenshots on 2-3 holes. Check memory (`os_proc_available_memory`, or the process
   footprint), fps and that nothing broke. Run the MGGKit tests when MGGKit changed.
5. Commit (stage files by name), push, open a PR to `main`, merge it, and tick the item here.
6. After every 2-3 merged improvements (or at least every ~3 hours), archive, export and upload a TestFlight
   build (Richard's standing auto-upload rule). Confirm it reaches VALID / in testing, then report in plain words
   what got better, with the build number.
7. Next item. When the list is done, start again with whatever looks weakest in the screenshots.

## SIGNATURE HOLES FIRST (owner, 2026-12-14, standing)

Holes 1 and 18 are the course's signature holes. Most 3D work always starts on hole 18 and hole 1, and they get
checked first and most carefully against the satellite photo; other holes come after.

Open now (owner, 2026-12-14): the cart bridge over the water on hole 18 is missing in the iPhone 3D. course3d.json
only has it as a flat `bridge` ground polygon (LiDAR deck ~1.77 m, `tools/course3d/lidar/bridges.json`), which the
water hides. Build a real 3D bridge: deck at the LiDAR height over the water, matching the photo's length, width,
direction and colour, with railings and supports, joined to the path at both ends, visible in the fly-through and
from the tee. Check every other bridge/dock on holes 1 and 18 (and the course) the same way.

Then (owner, 2026-12-14: "check all of the other holes ... to make sure everything is good"): FULL AUDIT of all 18
holes, 18 and 1 first, iPhone 3D vs the satellite photo: bridges/docks, cart paths, water/lake edges, bunkers,
buildings, tees, greens, fairways, trees, roads. Fix everything missing or wrong. Write a hole-by-hole table in
`docs/claude/course-audit-2026-12-14.md` (found / fixed / left as is and why), with top-down 3D vs satellite
pictures for any hole that changed.

## Rules

- 60 fps on an iPhone 13 Pro Max-class phone; step quality down with heat (thermal state).
- Measure memory before raising any texture, pattern or shadow size, or the pixel ratio.
- Accuracy over looks: true scale, never exaggerate terrain.
- iPhone files only. Never touch `ios/MilesGrantGolfWatch*`. The Watch session also uses this Mac: use your own
  derived-data folder and simulator, and never stop its processes.
- Any new sensor needs its Info.plist usage string.
- No secrets, emails or personal details in commits (the repo is public).

## Change list 3 (owner said "recode now", 2026-12-13 17:34 UTC)

Coding docs/claude/change-list-3.md first (radar + P1-P9), then back to this loop.

## Fly-through, flag and slope (change list 4, item 13, done 2026-12-13)

The owner said "recode" at 20:10 UTC; the paused work is now done: straight fly-throughs that climb over trees,
the whole-green orbit, reverse back to the tee, Stop button, flag/pin outline, smooth slope map and slope lock.

## Backlog (in order)

- [x] 1. (Already in: all ponds get reflecting, rippling water; measured houses with roofs; hedges.) Showpiece on every hole: water with reflections and ripples on all ponds, buildings near each hole from
      course.json with real roofs, hedges and landscaping.
- [~] 2. (Sharper: the hole's ground in up to 4 strips, up to 6 px/m, 8 Mpx cap.) Ground: real aerial colours blended with high-res grass detail (fairway mowing stripes, rough, green,
      collar, tee box), crisp edges between surfaces, cart paths.
- [~] 3. (Already the 1 m LiDAR grid at 1-1.3 m mesh near the hole; 0.76 m would barely show.) Terrain: full 0.76 m LiDAR near the current hole, level of detail further out. True scale.
- [~] 4. (Rake lines and a shaded lip in the ground picture.) Bunkers: proper lips, sand texture, rake lines.
- [~] 5. (Rounder 80-face leaf masses, lighter, about 40% more leaf cards on near trees. 2026-12-20: bark normal maps on palm and broadleaf trunks, 64x512 and 64x256, about 0.2 MB.) Trees: more species, detailed palm fronds and leaflets, bark, normal maps, varied sizes from course.json.
- [~] 6. (Done: real sun from the time of day, cloud sky dome that turns with the camera. Ambient occlusion tried 2026-12-13 and dropped: strong settings speckle the house roofs at this scene depth, clean settings show no visible change.) Lighting and sky: sun from the real time of day at the course, soft shadows, ambient occlusion, sky dome
      with clouds, light distance haze.
- [~] 7. (Cup at true size with a white liner, mowing passes on the greens, rippling flag.) Greens: fringe, a real cup, the flag's shadow, subtle sheen.
- [x] 8. (Done in change list 4: straight lines, over the trees, whole-green orbit, reverse.) Fly-throughs: review all 18 from screenshots; tune speed, height and the green orbit to look cinematic.
- [x] 9. (Done 2026-12-14: the Watch's grass picture tiled at the Watch's blade size, lighter mowing stripes.) Flat grass backgrounds on the iPhone (shot result, loading screen, round summaries, tiles) match the Watch's
  `ios/Shared/grass-c.jpg` look.

## Log

- 2026-12-13: loop started. Ground strips: about 17 cm a pixel instead of 30 cm near the hole.
- 2026-12-13: sky dome with clouds (cube map, 1.5 MB) and the real sun position (MGGKit SunPosition, tested). Hole 18 in 3D: 276 MB footprint, 316 MB peak.
- 2026-12-13: TestFlight 202612131508 (sharper ground, sky, sun). Then: Apple satellite photo as the ground's base layer outside the course (the Indian River, streets and yards were plain grass), bunker rake lines, unlit far plane. 273 MB in 3D.
- 2026-12-13: water sheen on photo water (PR 34). TestFlight 202612131519 VALID, in testing (PRs 31-33).
- 2026-12-13: fuller leaf cover (PR 36); fly-through keeps 1.5 m more room from bare trunks (a palm trunk filled the screen on 18).
- 2026-12-13: TestFlight 202612131604 VALID, in testing (PRs 34-38).
- 2026-12-13: hole load overlaps the flight plan with the photo download (hole 1, debug simulator: 9.9 s to 6.3 s).
- 2026-12-13: change list 3 finished, TestFlight 202612131846 VALID, in testing. Ambient occlusion tried and dropped (speckles or no visible change).
- 2026-12-14: iPhone grass backgrounds now use the Watch's grass picture (grass-c.jpg), blades about a fifth of the screen wide. 62 MB footprint on the hole picker. Website 3D work stopped (owner); this loop is iOS only.
- 2026-12-14: 0.5, 0.6, 0.7 shipped (change lists 6-8). Loop: wind streaks fade out within 25-40 m of the camera (they showed as white bars across the tee view and fly-through), thinner and fainter; ground photo 16x anisotropic filtering, grass/sand detail 8x (sharper toward the horizon at eye height, no memory cost).
- 2026-12-14: 0.7.2 tee boxes traced from the satellite photos (32 boxes, raised sharp-edged pads, all 54 marker pairs inside; TestFlight 202612142111). Wind streaks are now soft wisps fading at both ends (crossed thin strips) instead of 10 cm white boxes that read as ruled lines across tees and greens from above. 317 MB in 3D, unchanged.
