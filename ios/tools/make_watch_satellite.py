#!/usr/bin/env python3
"""Writes small satellite photos for the Watch map: ios/MilesGrantGolfWatch/Satellite/hole-N.jpg (longest side 480 px,
JPEG quality 70, about 40-70 KB each) and hole-N.json with the photo's west/south/east/north edges.

Same imagery as the website (Esri World Imagery). Each photo covers the hole's outline from course.json plus a margin.
Needs numpy + opencv (the course tools' venv): tools/course3d/.venv/bin/python ios/tools/make_watch_satellite.py
"""
import json, math, os, sys, urllib.request

import numpy as np
import cv2

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
GEO = os.path.join(ROOT, 'ios', 'MGGKit', 'Sources', 'MGGKit', 'Resources', 'holegeo.json')
OUT = os.path.join(ROOT, 'ios', 'MilesGrantGolfWatch', 'Satellite')
CACHE = os.path.join(ROOT, 'tools', 'course3d', '.cache', 'watch-sat')
URL = 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}'
Z = 18
MARGIN_M = 25
MAX_SIDE = 480


def tile_xy(lat, lng, z):
    n = 2 ** z
    x = (lng + 180) / 360 * n
    y = (1 - math.log(math.tan(math.radians(lat)) + 1 / math.cos(math.radians(lat))) / math.pi) / 2 * n
    return x, y


def tile_latlng(x, y, z):
    n = 2 ** z
    lng = x / n * 360 - 180
    lat = math.degrees(math.atan(math.sinh(math.pi * (1 - 2 * y / n))))
    return lat, lng


def tile(x, y):
    os.makedirs(CACHE, exist_ok=True)
    p = os.path.join(CACHE, f'{Z}-{x}-{y}.jpg')
    if not os.path.exists(p):
        req = urllib.request.Request(URL.format(z=Z, x=x, y=y), headers={'User-Agent': 'mgg-course-tools'})
        with urllib.request.urlopen(req, timeout=30) as r:
            open(p, 'wb').write(r.read())
    return cv2.imread(p, cv2.IMREAD_COLOR)


def main():
    geo = json.load(open(GEO))
    os.makedirs(OUT, exist_ok=True)
    for k, h in sorted(geo.items(), key=lambda kv: int(kv[0])):
        ring = h['outline']
        lat0 = sum(c[0] for c in ring) / len(ring)
        dlat = MARGIN_M / 111320
        dlng = MARGIN_M / (111320 * math.cos(math.radians(lat0)))
        north, south = max(c[0] for c in ring) + dlat, min(c[0] for c in ring) - dlat
        west, east = min(c[1] for c in ring) - dlng, max(c[1] for c in ring) + dlng
        x0, y0 = tile_xy(north, west, Z)
        x1, y1 = tile_xy(south, east, Z)
        tx0, ty0, tx1, ty1 = int(x0), int(y0), int(x1), int(y1)
        rows = []
        for ty in range(ty0, ty1 + 1):
            rows.append(np.hstack([tile(tx, ty) for tx in range(tx0, tx1 + 1)]))
        big = np.vstack(rows)
        # Crop to the exact box (pixels within the stitched tiles).
        px0, py0 = int((x0 - tx0) * 256), int((y0 - ty0) * 256)
        px1, py1 = int((x1 - tx0) * 256), int((y1 - ty0) * 256)
        crop = big[py0:py1, px0:px1]
        n_lat, w_lng = tile_latlng(tx0 + px0 / 256, ty0 + py0 / 256, Z)
        s_lat, e_lng = tile_latlng(tx0 + px1 / 256, ty0 + py1 / 256, Z)
        scale = MAX_SIDE / max(crop.shape[:2])
        small = cv2.resize(crop, (max(1, int(crop.shape[1] * scale)), max(1, int(crop.shape[0] * scale))),
                           interpolation=cv2.INTER_AREA)
        jpg = os.path.join(OUT, f'hole-{k}.jpg')
        cv2.imwrite(jpg, small, [cv2.IMWRITE_JPEG_QUALITY, 70])
        json.dump({'west': w_lng, 'south': s_lat, 'east': e_lng, 'north': n_lat},
                  open(os.path.join(OUT, f'hole-{k}.json'), 'w'))
        print(k, small.shape[1], 'x', small.shape[0], os.path.getsize(jpg), 'bytes')


if __name__ == '__main__':
    sys.exit(main())
