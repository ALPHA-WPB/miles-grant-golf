#!/usr/bin/env python3
"""Closes gaps in the app's ground data (ios/MilesGrantGolf/course3d.json) where neither the course nor the
surrounding lawn reaches, so the raw aerial photo (dark tree shadows, a hard straight edge) showed through on
the iPhone 3D. Found in the 2026-12-14 course audit (docs/claude/course-audit-2026-12-14.md). Each fill is a
plain "course" polygon (painted first, under every other surface), traced in local metres around an anchor.
Re-running replaces the earlier fills.   usage: fill_ground_gaps.py"""
import json, math, os
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
C3D = os.path.join(ROOT, 'ios', 'MilesGrantGolf', 'course3d.json')
FILLS = [
    # hole 6, left of the 150-yard line: between the course edge and the lawn round the condos (lawn cut off straight)
    {'hole': 6, 'at': (27.1465144, -80.1826115), 'ring': [(-30.5, 12.8), (28.4, 12.8), (18.3, -15.2)]},
    # hole 11, behind the tee: the same kind of wedge by the condo block
    {'hole': 11, 'at': (27.1488688, -80.1789736), 'ring': [(-4.1, 2.8), (-7.0, -3.8), (10.8, -3.8)]},
    # hole 15 tee / hole 14 green: under the condo by the 15th tee
    {'hole': 15, 'at': (27.1492330, -80.1753600), 'ring': [(-16.0, 1.9), (16.0, 1.9), (1.2, -3.9), (-8.0, -2.5)]},
    # hole 15, left of the green: by the condo corner
    {'hole': 15, 'at': (27.1501091, -80.1748571), 'ring': [(-3.4, 8.6), (2.6, 6.2), (-3.4, -9.0)]},
]
c3d = json.load(open(C3D))
feats = [f for f in c3d['features'] if f['properties'].get('s') != 'gapfill']
for g in FILLS:
    lat0, lng0 = g['at']; k = math.cos(math.radians(lat0))
    ring = [[round(lng0 + x / (111320 * k), 7), round(lat0 + y / 111320, 7)] for x, y in g['ring']]
    ring.append(ring[0])
    feats.append({'type': 'Feature', 'properties': {'kind': 'course', 's': 'gapfill', 'hole': g['hole']},
                  'geometry': {'type': 'Polygon', 'coordinates': [ring]}})
c3d['features'] = feats
json.dump(c3d, open(C3D, 'w'), separators=(',', ':'))
print(len(FILLS), 'ground gaps filled')
