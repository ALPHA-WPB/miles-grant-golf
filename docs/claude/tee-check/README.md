# Tee boxes 0.7.2: check images

Each `holeNN.jpg` shows the tee area straight down, at the same scale and over the same ground in every panel of a row:
the satellite photo (Esri), the 0.7.1 map (before) and the 0.7.2 map (new). `overview.jpg` puts the 18 new views side by
side, and `play-angle.jpg` shows holes 2, 13 and 16 from the normal start of the fly-through.

- 32 tee boxes were traced by hand from the satellite photos (`ios/tools/tee_boxes.json`). Holes 1, 4 and 9 have 3 boxes.
  Holes 2, 8, 11, 12, 13, 15 and 17 each have one long box shared by all three tees. The other holes have 2.
- 54 GPS tee points (18 holes x blue, white, red) in `holes.json`. All 54 marker pairs are drawn inside a box.
- 2 drawn marker pairs moved so they sit 1 m inside their box. Yardages still come from the GPS points.
  - Hole 10 white: 0.25 m.
  - Hole 18 red: 0.35 m.
- Hole 8's box runs under tree shade on the photo. Its middle and red end are less certain than the rest.

Rebuild the map after editing the tracing: `python3 ios/tools/draw_tee_boxes.py`.
