#!/usr/bin/env python3
# usage: find_ground_pockets.py ios/MilesGrantGolf/course3d.json ios/MGGKit/Sources/MGGKit/Resources/holes.json
# Finds enclosed areas with no surface in course3d.json (2 m raster), largest first, with the nearest hole.
import json, math, sys
d = json.load(open(sys.argv[1])); holes = json.load(open(sys.argv[2]))
polys = []
for f in d['features']:
    g = f['geometry']
    if g['type'] == 'Polygon': polys.append(g['coordinates'])
    elif g['type'] == 'MultiPolygon': polys += g['coordinates']
pts = [p for poly in polys for p in poly[0]]
lng0 = min(p[0] for p in pts); lat0 = min(p[1] for p in pts)
k = math.cos(math.radians(lat0)); R = 2.0
X = lambda lng: (lng - lng0) * 111320 * k / R; Y = lambda lat: (lat - lat0) * 111320 / R
W = int(max(X(p[0]) for p in pts)) + 2; H = int(max(Y(p[1]) for p in pts)) + 2
grid = bytearray(W * H)
for poly in polys:
    rings = [[(X(a), Y(b)) for a, b in r] for r in poly]
    ys = [p[1] for p in rings[0]]
    for j in range(max(0, int(min(ys))), min(H, int(max(ys)) + 1)):
        yc = j + 0.5; xs = []
        for r in rings:
            for (x1, y1), (x2, y2) in zip(r, r[1:]):
                if (y1 <= yc) != (y2 <= yc): xs.append(x1 + (yc - y1) * (x2 - x1) / (y2 - y1))
        xs.sort()
        for a, b in zip(xs[::2], xs[1::2]):
            for i in range(max(0, int(a + 0.5)), min(W, int(b + 0.5))): grid[j * W + i] = 1
seen = bytearray(W * H); comps = []
for s in range(W * H):
    if grid[s] or seen[s]: continue
    stack = [s]; seen[s] = 1; cells = []; edge = False
    while stack:
        c = stack.pop(); cells.append(c); i, j = c % W, c // W
        if i == 0 or j == 0 or i == W - 1 or j == H - 1: edge = True
        for n in ((c - 1) if i else -1, (c + 1) if i < W - 1 else -1, c - W, c + W):
            if 0 <= n < W * H and not grid[n] and not seen[n]: seen[n] = 1; stack.append(n)
    if not edge and len(cells) * R * R >= 150: comps.append(cells)
comps.sort(key=len, reverse=True)
for cells in comps[:20]:
    ci = sum(c % W for c in cells) / len(cells); cj = sum(c // W for c in cells) / len(cells)
    lng = lng0 + ci * R / (111320 * k); lat = lat0 + cj * R / 111320
    near = min(holes, key=lambda h: (h['green']['lat'] - lat) ** 2 + ((h['green']['lng'] - lng) * k) ** 2)
    print(f"{len(cells) * R * R:7.0f} m2  at {lat:.7f},{lng:.7f}  near hole {near['number']}")
