# Course audit, 2026-12-14

Every hole, tee to green, shot straight down in the iPhone 3D (0.7.3) and set beside the Esri satellite photo at the
same scale (240 m camera height, several frames per hole). Checked: bridges and docks, cart paths, water edges,
bunkers, buildings, tees, greens, fairways, trees, roads. Holes 18 and 1 first.

Pictures: `docs/claude/course-audit/` (satellite | 0.7.3 | 0.7.4 for each fix) and `docs/claude/bridge-check/`.

| Hole | Found | Fixed in 0.7.4 | Left, and why |
|---|---|---|---|
| 18 | Cart bridge was missing in 0.7.2 (fixed in 0.7.3). Concrete cart paths off both bridge ends missing. | Both bridge-end paths traced from the photo and drawn (`hole18-bridge-paths.jpg`). | — |
| 1 | Matches: tees, green, bunkers, water, paths, houses. | — | — |
| 2–5 | Match. | — | White rock landscape beds on 5 are not drawn (small, decorative). |
| 6 | Hard-edged dark photo patch by the condos (gap between the course and lawn areas). Sandy waste area near the 250 line not drawn. | Gap filled with grass (`hole06-fix.jpg`). | Waste area: needs tracing as its own surface; next pass. |
| 7 | Condo tile roofs too pale (washed peach / pink). | Roof colours taken off the scene sun (they were measured off a sunlit photo and lit again), three badly measured condo roofs reset to the condo median (`hole07-roofs.jpg`). | — |
| 8–10 | Match. | Roof colour fix applies. | White rock beds on 9 not drawn. |
| 11 | Dark wedge by the condos behind the tee. Small brown-roof shelter with an asphalt loop drive near the tee drawn only as a pale shape. | Wedge filled (`hole11-fix.jpg`). | Shelter and drive: needs tracing; next pass. |
| 12–13 | Match (13's dark wedge is the hole 11 one, now fixed). | — | White rock beds on 12 not drawn. |
| 14 | Dark sliver near the green under the condos. | Filled (it is the same gap as hole 15's tee; `hole14-fix.jpg`). | — |
| 15 | Dark slivers by the tee and left of the green. | Both filled (`hole15-fix.jpg`). | — |
| 16 | Matches: tees, green, three bunkers, lake, path, buildings. | — | — |
| 17 | Matches: long road-side bunker, lake edge, bridge at the green, road. | — | — |

## Tools added

- `ios/tools/add_cart_paths.py HOLE…` — draws `traced.json` cart paths for those holes into `course3d.json` (no numpy needed).
- `ios/tools/fill_ground_gaps.py` — grass fills for the photo gaps found here; re-running replaces earlier fills.
- `ios/tools/fix_condo_roofs.py` — resets the badly measured (pale) condo roof colours.

## Still open

- Enclosed areas with no surface: re-checked 2026-12-20 with `ios/tools/find_ground_pockets.py` (2 m raster, at least
  150 m²): 6 left. Each was checked against the Esri satellite photo:
  - 7,400 m² behind hole 9's green / east of 18 (27.14821, -80.17204): condo parking lots, carports and the trees
    between them. The photo is right here. Left as is.
  - 296 + 160 m² on hole 18 (27.14901, -80.17334): house yards on the lake shore. The photo is right. Left as is.
  - 784 m² on 6, 348 m² on 14, 156 m² on 2: condo and house yards. Left as is.
- Waste area on 6, shelter and drive on 11, white rock beds (5, 6, 9, 12).
