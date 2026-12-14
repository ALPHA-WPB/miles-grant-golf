# Tee boxes redo (version 0.7.2)

Owner, 2026-12-14 (after 0.7.1): "It looks like you just built big squares around some of them that now looks worse
than before... redo those tee boxes to similarly match the satellite images, while again having the tee markers
within those boundaries."

0.7.1 (`ios/tools/fix_tee_pads.py`) only grew each traced oval into a rounded rectangle big enough for the markers.
That is NOT acceptable. Undo that approach and trace the boxes again from the photos.

## What to do
1. For every hole, get the satellite photo of the tee area at the highest zoom available (Esri World Imagery z20
   if it has it, else z19, as `tools/course3d/trace_kit.py crop N` does; compare with Apple's satellite view).
2. Trace each tee box's REAL outline as seen on the photo: the mown, lighter/striped pad with its own edges.
   - Real tees are clean rectangles (or long strips) with gently rounded corners (about 1-2 m radius), or ovals
     where the photo clearly shows an oval. Follow the photo's length, width and direction.
   - Separate boxes stay separate, with the grass gap the photo shows (hole 16 for example). One long strip
     with several tees stays one strip only if the photo shows one strip.
   - Never bigger than the photo's pad. No "padding" boxes.
   - Smooth outline (no jagged pixel edges): fit a rounded rectangle/oval to the traced corners.
3. Tee markers (the coloured ball pairs, 1.52 m each side of the tee point, across the line to the green) must sit
   INSIDE their box, at least ~1 m from its edge.
   - If a GPS tee point falls outside its photo box (GPS is a few metres off), keep the photo box and move only
     the DRAWN marker pair to the nearest spot inside the box (on the same box the tee belongs to). Keep yardages
     from the GPS point unless the shift is over 3 m; then also move the yardage point and list it.
   - List every tee whose markers were moved and by how much.
4. Replace `fix_tee_pads.py` with the tracing data (e.g. `ios/tools/tee_boxes.json` in photo-traced metres or
   lat/lng + a small script that writes the `kind: "tee"` features into `ios/MilesGrantGolf/course3d.json`).
5. Check EVERY hole before shipping: straight-down 3D view (`-MGGLookTees`) beside the same-scale satellite crop.
   Also look at a normal play angle on a few holes so the boxes read clean in 3D (flat, sharp edge, slightly
   raised/cut like a real tee, not a big blob).

## Pictures for the owner
Save in `docs/claude/tee-check/` one image per hole: `holeNN.jpg` = three panels side by side, same scale and
framing: satellite photo | 0.7.1 (before) | new (after). Plus `overview.jpg` = a grid of the 18 "after" panels.
Keep each image under ~400 KB. Commit them with the change.

## Ship
- Version 0.7.2. About / What's new: "Tee boxes redrawn from the satellite photos on all 18 holes: real shapes,
  with the tee markers inside."
- Build, run tests, put it live (merge to main), upload to TestFlight automatically.

## Owner follow-up (2026-12-14 3:05 PM ET)
"Take your time and do this right. Don't rush it... when you feel that you have them all properly, all 58 of them."
- Quality over speed. Do every hole carefully; redo any hole that doesn't match the photo.
- He counts 58. Count the tee boxes and tee positions visible on the photos hole by hole; trace EVERY tee box the
  photo shows, even one with no GPS tee in the app data, and report the counts (boxes traced, tees with markers,
  GPS tees in holes.json) so we can explain any difference to him.
