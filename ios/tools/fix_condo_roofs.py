#!/usr/bin/env python3
"""The condo blocks along holes 7, 8, 10, 11 and 14-16 have red clay tile roofs. Three of them came out of the roof
colour measurement far too pale (a washed peach, lightness 0.8+), because the sunlit half of their roofs is
nearly white in the aerial photo. Found in the 2026-12-14 course audit. This sets those three to the median
colour of the other condo tile roofs (same buildings, same tiles).   usage: fix_condo_roofs.py"""
import colorsys, json, os, statistics
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
C3D = os.path.join(ROOT, 'ios', 'MilesGrantGolf', 'course3d.json')
c3d = json.load(open(C3D))
def rgb(h): v = int(h[1:], 16); return ((v >> 16) & 255, (v >> 8) & 255, v & 255)
def light(h): return colorsys.rgb_to_hls(*(c / 255 for c in rgb(h)))[1]
condos = [f['properties'] for f in c3d['features'] if f['properties']['kind'] == 'building'
          and f['properties'].get('rt') == 't' and f['properties'].get('h', 0) >= 8 and f['properties'].get('roof')]
good = [p['roof'] for p in condos if light(p['roof']) < 0.78]
med = '#%02x%02x%02x' % tuple(int(statistics.median(rgb(h)[i] for h in good)) for i in range(3))
n = 0
for p in condos:
    if light(p['roof']) >= 0.78:
        p['roof'] = med; n += 1
json.dump(c3d, open(C3D, 'w'), separators=(',', ':'))
print(n, 'pale condo roofs set to', med, 'from', len(good), 'others')
