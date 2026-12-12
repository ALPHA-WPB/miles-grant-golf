#!/usr/bin/env python3
"""Writes ios/MGGKit/Sources/MGGKit/Resources/holegeo.json: per-hole shapes for the Watch (and MGGKit logic)
from the website's 3D course data (public/course3d/course.json).

Per hole: tee boxes, green, fringe, fairway, bunkers, water, the hole outline and its centerline (`spine`).
Bunkers and water carry no hole number in course.json, so each goes to every hole whose outline holds its middle
(or one of its corners). Coordinates are [lat, lng] rounded to 7 places (about 1 cm).
Standard library only:  python3 ios/tools/make_watch_course.py
"""
import base64, json, math, os, struct, zlib

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
SRC = os.path.join(ROOT, 'public', 'course3d', 'course.json')
OUT = os.path.join(ROOT, 'ios', 'MGGKit', 'Sources', 'MGGKit', 'Resources', 'holegeo.json')
MGGT = os.path.join(ROOT, 'ios', 'MilesGrantGolf', 'terrain.mggt')
TERRAIN_OUT = os.path.join(ROOT, 'ios', 'MGGKit', 'Sources', 'MGGKit', 'Resources', 'holeterrain.json')
M_PER_DEG = 111320.0


def read_mggt(path):
    """terrain.mggt (see TerrainGrid.decodeFine): header, then raw DEFLATE of row-delta Int16 centimeters."""
    d = open(path, 'rb').read()
    magic, ver, west, south, east, north, w, h = struct.unpack('<4sI4dII', d[:48])
    assert magic == b'MGGT' and ver == 1
    raw = zlib.decompress(d[48:], -15)
    deltas = struct.unpack('<%dh' % (w * h), raw[:w * h * 2])
    cm = [0] * (w * h)
    row_start = 0
    for j in range(h):
        v = 0
        for i in range(w):
            k = j * w + i
            dd = deltas[k]
            if i == 0:
                v = ((row_start + dd + 32768) % 65536) - 32768
                row_start = v
            else:
                v = ((v + dd + 32768) % 65536) - 32768
            cm[k] = v
    return dict(west=west, south=south, east=east, north=north, w=w, h=h, cm=cm)


def height(g, lat, lng):
    """Bilinear meters, like TerrainGrid.meters(at:)."""
    x = (lng - g['west']) / (g['east'] - g['west']) * (g['w'] - 1)
    y = (g['north'] - lat) / (g['north'] - g['south']) * (g['h'] - 1)
    x0, y0 = int(math.floor(x)), int(math.floor(y))
    if x0 < 0 or y0 < 0 or x0 >= g['w'] - 1 or y0 >= g['h'] - 1:
        return 0.0
    fx, fy = x - x0, y - y0
    a = lambda i, j: g['cm'][j * g['w'] + i] / 100
    return (a(x0, y0) * (1 - fx) * (1 - fy) + a(x0 + 1, y0) * fx * (1 - fy)
            + a(x0, y0 + 1) * (1 - fx) * fy + a(x0 + 1, y0 + 1) * fx * fy)


def patch(g, poly, margin_m, step_m):
    """A TerrainGrid-shaped dict (bounds, w, h, cm base64 of little-endian Int16) over a ring's box."""
    lat0 = sum(c[0] for c in poly) / len(poly)
    m_lng = M_PER_DEG * math.cos(math.radians(lat0))
    south = min(c[0] for c in poly) - margin_m / M_PER_DEG
    north = max(c[0] for c in poly) + margin_m / M_PER_DEG
    west = min(c[1] for c in poly) - margin_m / m_lng
    east = max(c[1] for c in poly) + margin_m / m_lng
    w = max(2, int(round((east - west) * m_lng / step_m)) + 1)
    h = max(2, int(round((north - south) * M_PER_DEG / step_m)) + 1)
    vals = []
    for j in range(h):
        lat = north - (north - south) * j / (h - 1)
        for i in range(w):
            lng = west + (east - west) * i / (w - 1)
            vals.append(max(-32768, min(32767, int(round(height(g, lat, lng) * 100)))))
    data = struct.pack('<%dh' % len(vals), *vals)
    r7 = lambda v: round(v, 7)
    return {'bounds': [r7(west), r7(south), r7(east), r7(north)], 'w': w, 'h': h,
            'cm': base64.b64encode(data).decode()}


def ring(coords):
    return [[round(c[1], 7), round(c[0], 7)] for c in coords]


def inside(pt, poly):
    """Ray casting; pt and poly in [lat, lng]."""
    y, x = pt
    hit = False
    j = len(poly) - 1
    for i in range(len(poly)):
        yi, xi = poly[i]
        yj, xj = poly[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi:
            hit = not hit
        j = i
    return hit


def main():
    d = json.load(open(SRC))
    holes = {h: {'tees': [], 'green': None, 'fringe': None, 'fairway': [], 'bunkers': [], 'water': [],
                 'outline': None, 'spine': None} for h in range(1, 19)}
    loose = []
    for f in d['features']:
        p, g = f['properties'], f['geometry']
        k, h = p.get('kind'), p.get('hole')
        polys = []
        if g['type'] == 'Polygon':
            polys = [ring(g['coordinates'][0])]
        elif g['type'] == 'MultiPolygon':
            polys = [ring(pp[0]) for pp in g['coordinates']]
        if k == 'spine' and h:
            holes[h]['spine'] = ring(g['coordinates'])
        elif k == 'tee' and h:
            holes[h]['tees'] += polys
        elif k in ('green', 'fringe', 'outline') and h:
            holes[h][k] = polys[0]
        elif k == 'fairway' and h:
            holes[h]['fairway'] += polys
        elif k in ('bunker', 'water'):
            loose += [(k, pp) for pp in polys]
    for k, poly in loose:
        mid = [sum(c[0] for c in poly) / len(poly), sum(c[1] for c in poly) / len(poly)]
        for h, hd in holes.items():
            o = hd['outline']
            if o and (inside(mid, o) or any(inside(c, o) for c in poly)):
                hd['bunkers' if k == 'bunker' else 'water'].append(poly)
    out = {str(h): {k: v for k, v in hd.items() if v} for h, hd in holes.items()}
    json.dump(out, open(OUT, 'w'), separators=(',', ':'))
    print(OUT, os.path.getsize(OUT), 'bytes')
    # Ground heights for the Watch: each green at 1 m (green view heat map, true scale) and each hole at 4 m
    # (low-detail 3D map). Both are cut from the iPhone's 1 m LiDAR file, so they match it exactly.
    g = read_mggt(MGGT)
    terrain = {}
    for h, hd in holes.items():
        green = hd['fringe'] or hd['green']
        terrain[str(h)] = {'green': patch(g, green, 6, 1.0), 'hole': patch(g, hd['outline'], 15, 4.0)}
    json.dump(terrain, open(TERRAIN_OUT, 'w'), separators=(',', ':'))
    print(TERRAIN_OUT, os.path.getsize(TERRAIN_OUT), 'bytes')
    for h, hd in holes.items():
        print(h, {k: (len(v) if isinstance(v, list) else v) for k, v in hd.items()})


if __name__ == '__main__':
    main()
