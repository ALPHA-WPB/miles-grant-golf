#!/usr/bin/env python3
"""Draw a hole's traced cart paths (tools/course3d/traced.json "cartPaths") into the app's course3d.json, the
way build.py does: 2.6 m of paving ("cartpath") on a 3.2 m edge ("cartedge"), as round-ended ribbons.
Used when paths are traced after the last build.py run (no numpy/shapely needed). Replaces only the
cartpath/cartedge features of the holes named.   usage: add_cart_paths.py 18 [more holes]"""
import json, math, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
TRACED = os.path.join(ROOT, 'tools', 'course3d', 'traced.json')
C3D = os.path.join(ROOT, 'ios', 'MilesGrantGolf', 'course3d.json')
K = math.cos(math.radians(27.148)); M = 111320

def ribbon(line, w):
    """Outline of a polyline buffered by w/2 with round joins and ends (convex-hull per segment is enough for
    the straight, gently bending paths we trace; segments are unioned by walking both sides)."""
    p = [(x * M * K, y * M) for x, y in line]
    r = w / 2; left, right = [], []
    for i in range(len(p)):
        a = p[max(i - 1, 0)]; b = p[min(i + 1, len(p) - 1)]
        dx, dy = b[0] - a[0], b[1] - a[1]; L = math.hypot(dx, dy) or 1
        nx, ny = -dy / L, dx / L
        left.append((p[i][0] + nx * r, p[i][1] + ny * r)); right.append((p[i][0] - nx * r, p[i][1] - ny * r))
    def cap(c, d, sgn):   # half circle round the end c, facing direction d
        a0 = math.atan2(d[1], d[0])
        return [(c[0] + r * math.cos(a0 + sgn * (math.pi / 2 - math.pi * k / 8)), c[1] + r * math.sin(a0 + sgn * (math.pi / 2 - math.pi * k / 8))) for k in range(1, 8)]
    e = p[-1]; de = (p[-1][0] - p[-2][0], p[-1][1] - p[-2][1])
    s = p[0]; ds = (p[0][0] - p[1][0], p[0][1] - p[1][1])
    ring = left + cap(e, de, 1) + right[::-1] + cap(s, ds, 1)
    ring.append(ring[0])
    return [[round(x / (M * K), 6), round(y / M, 6)] for x, y in ring]

holes = [int(h) for h in sys.argv[1:]]
traced = json.load(open(TRACED))
c3d = json.load(open(C3D))
feats = [f for f in c3d['features'] if not (f['properties'].get('kind') in ('cartpath', 'cartedge') and f['properties'].get('hole') in holes)]
n = 0
for h in holes:
    for cp in traced['holes'][str(h)].get('cartPaths', []):
        feats.append({'type': 'Feature', 'properties': {'kind': 'cartedge', 'hole': h}, 'geometry': {'type': 'Polygon', 'coordinates': [ribbon(cp, 3.2)]}})
        feats.append({'type': 'Feature', 'properties': {'kind': 'cartpath', 'hole': h}, 'geometry': {'type': 'Polygon', 'coordinates': [ribbon(cp, 2.6)]}})
        n += 1
c3d['features'] = feats
json.dump(c3d, open(C3D, 'w'), separators=(',', ':'))
print(n, 'cart paths drawn on holes', holes)
