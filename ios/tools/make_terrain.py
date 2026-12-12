#!/usr/bin/env python3
"""Makes the iPhone's fine ground-height file from the website's LiDAR terrain tiles.

Reads public/course3d/dem/17/*/*.png (terrarium-encoded heights relative to the course, true scale, built by
tools/course3d/build.py from the committed Martin County LiDAR, bunker hollows included) and samples them every
1 m over the same area as course.json's coarse 3 m grid. Writes ios/MilesGrantGolf/terrain.mggt:

    b"MGGT", uint32 version (1), float64 west, south, east, north, uint32 width, height,
    then raw DEFLATE of little-endian int16 centimeters, row 0 at the north edge, each value stored as the
    difference from the one to its left (first column: from the one above).

Standard library only (the PNGs are decoded here). Re-run after the website's terrain changes:
    python3 ios/tools/make_terrain.py
"""
import json, math, os, struct, zlib

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DEM = os.path.join(ROOT, 'public', 'course3d', 'dem', '17')
OUT = os.path.join(ROOT, 'ios', 'MilesGrantGolf', 'terrain.mggt')
Z = 17
STEP = 1.0   # meters between samples
M_PER_DEG = 111_320.0


def read_png(path):
    """8-bit RGB or RGBA, non-interlaced PNG -> rows of (r, g, b) bytes."""
    data = open(path, 'rb').read()
    assert data[:8] == b'\x89PNG\r\n\x1a\n', path
    pos, idat, w = 8, b'', 0
    while pos < len(data):
        n, typ = struct.unpack('>I4s', data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + n]
        if typ == b'IHDR':
            w, h, depth, ctype, _, _, inter = struct.unpack('>IIBBBBB', body)
            assert depth == 8 and ctype in (2, 6) and inter == 0, (path, depth, ctype, inter)
            bpp = 3 if ctype == 2 else 4
        elif typ == b'IDAT':
            idat += body
        pos += 12 + n
    raw = zlib.decompress(idat)
    stride = w * bpp
    rows, prev = [], bytearray(stride)
    for j in range(h):
        f = raw[j * (stride + 1)]
        line = bytearray(raw[j * (stride + 1) + 1:(j + 1) * (stride + 1)])
        for i in range(stride):
            a = line[i - bpp] if i >= bpp else 0
            b = prev[i]
            c = prev[i - bpp] if i >= bpp else 0
            if f == 1: line[i] = (line[i] + a) & 255
            elif f == 2: line[i] = (line[i] + b) & 255
            elif f == 3: line[i] = (line[i] + ((a + b) >> 1)) & 255
            elif f == 4:
                p = a + b - c; pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[i] = (line[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append([(line[i * bpp] * 256 + line[i * bpp + 1] + line[i * bpp + 2] / 256) - 32768 for i in range(w)])
        prev = line
    return rows


tiles = {}
for tx in os.listdir(DEM):
    for name in os.listdir(os.path.join(DEM, tx)):
        tiles[(int(tx), int(name[:-4]))] = read_png(os.path.join(DEM, tx, name))
print(len(tiles), 'z17 tiles')

N = 2 ** Z


def height(lng, lat):
    """Bilinear in the tile's pixel space; pixel centres at +0.5, same as build.py wrote them. 0 off the tiles."""
    px = (lng + 180) / 360 * N * 256 - 0.5
    py = (1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2 * N * 256 - 0.5
    x0, y0 = math.floor(px), math.floor(py)
    fx, fy = px - x0, py - y0

    def at(x, y):
        t = tiles.get((x // 256, y // 256))
        return t[y % 256][x % 256] if t else 0.0
    return (at(x0, y0) * (1 - fx) * (1 - fy) + at(x0 + 1, y0) * fx * (1 - fy)
            + at(x0, y0 + 1) * (1 - fx) * fy + at(x0 + 1, y0 + 1) * fx * fy)


course = json.load(open(os.path.join(ROOT, 'public', 'course3d', 'course.json')))
W, S, E, Nn = course['terrain']['grid']['bounds']
w = int((E - W) * M_PER_DEG * math.cos(math.radians((S + Nn) / 2)) / STEP) + 1
h = int((Nn - S) * M_PER_DEG / STEP) + 1
print('grid', w, 'x', h)
cm = []
for j in range(h):
    lat = Nn - (Nn - S) * j / (h - 1)
    cm.append([int(round(height(W + (E - W) * i / (w - 1), lat) * 100)) for i in range(w)])
deltas = bytearray()
for j in range(h):
    for i in range(w):
        ref = cm[j][i - 1] if i > 0 else (cm[j - 1][0] if j > 0 else 0)
        deltas += struct.pack('<h', max(-32768, min(32767, cm[j][i] - ref)))
c = zlib.compressobj(9, zlib.DEFLATED, -15)
body = c.compress(bytes(deltas)) + c.flush()
with open(OUT, 'wb') as f:
    f.write(b'MGGT' + struct.pack('<I4dII', 1, W, S, E, Nn, w, h) + body)
flat = [v for r in cm for v in r]
print('heights', min(flat) / 100, 'to', max(flat) / 100, 'm;', os.path.getsize(OUT), 'bytes ->', OUT)
