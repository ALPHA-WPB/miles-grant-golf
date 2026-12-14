#!/usr/bin/env python3
"""Redraws the iPhone 3D tee pads (ios/MilesGrantGolf/course3d.json, kind "tee") so every tee marker pair sits well inside
a pad shaped like a real tee box (owner, 2026-12-14: markers sat on the edge of, or off, the traced ovals).

Each traced pad keeps its place and direction (checked against Apple's satellite photos: holes 13 and 16, for example,
have one long box for several tees, as the pads say). It becomes a rounded rectangle along its own long axis that
covers the traced oval and, for every tee whose GPS point is nearest to it, the marker pair (1.52 m each side of the
point, across the line to the green) with 2.5 m of grass round it. Run it again after editing the traced pads:

    python3 ios/tools/fix_tee_pads.py
"""
import json, math, os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
COURSE = os.path.join(ROOT, "MilesGrantGolf", "course3d.json")
HOLES = os.path.join(ROOT, "MGGKit", "Sources", "MGGKit", "Resources", "holes.json")
M = 111_320.0
ACROSS, ALONG = 1.52 + 2.5, 3.5      # half sizes round each tee point, meters (markers 1.52 m each side)
CORNER = 2.0                          # rounded corner radius, meters


def rings_of(geom):
    if geom["type"] == "Polygon":
        return [geom["coordinates"][0]]
    return [poly[0] for poly in geom["coordinates"]]


def main():
    course = json.load(open(COURSE))
    holes = json.load(open(HOLES))
    pads = [f for f in course["features"] if f["properties"].get("kind") == "tee"]
    tees = []   # (lng, lat, green lng, green lat)
    for h in holes:
        g = h["green"]
        for t in h["tees"].values():
            tees.append((t["lng"], t["lat"], g["lng"], g["lat"]))
    lat0 = sum(t[1] for t in tees) / len(tees)
    k = math.cos(math.radians(lat0))

    def xy(lng, lat):
        return (lng * M * k, lat * M)

    def ll(x, y):
        return (x / (M * k), y / M)

    def dist_to_ring(p, ring):
        best = 1e9
        for (ax, ay), (bx, by) in zip(ring, ring[1:] + ring[:1]):
            dx, dy = bx - ax, by - ay
            L = dx * dx + dy * dy
            t = 0 if L == 0 else max(0, min(1, ((p[0] - ax) * dx + (p[1] - ay) * dy) / L))
            best = min(best, math.hypot(p[0] - ax - t * dx, p[1] - ay - t * dy))
        return best

    def inside(p, ring):
        c = False
        for (ax, ay), (bx, by) in zip(ring, ring[1:] + ring[:1]):
            if (ay > p[1]) != (by > p[1]) and p[0] < (bx - ax) * (p[1] - ay) / (by - ay) + ax:
                c = not c
        return c

    # Every pad ring in meters, and which tees belong to it (each tee to its nearest pad).
    pad_rings = []
    for f in pads:
        for r in rings_of(f["geometry"]):
            pad_rings.append((f, [xy(*p) for p in r]))
    owned = {i: [] for i in range(len(pad_rings))}
    for t in tees:
        p = xy(t[0], t[1])
        i = min(range(len(pad_rings)), key=lambda i: 0 if inside(p, pad_rings[i][1]) else dist_to_ring(p, pad_rings[i][1]))
        owned[i].append(t)

    new_geoms = {}
    for i, (f, ring) in enumerate(pad_rings):
        pts = list(ring)
        cx = sum(p[0] for p in ring) / len(ring)
        cy = sum(p[1] for p in ring) / len(ring)
        # The pad's long axis (principal axis of the traced outline).
        sxx = sum((p[0] - cx) ** 2 for p in ring); syy = sum((p[1] - cy) ** 2 for p in ring)
        sxy = sum((p[0] - cx) * (p[1] - cy) for p in ring)
        ang = 0.5 * math.atan2(2 * sxy, sxx - syy)
        for t in owned[i]:
            p = xy(t[0], t[1]); g = xy(t[2], t[3])
            a = math.atan2(g[1] - p[1], g[0] - p[0])            # toward the green
            u = (math.cos(a), math.sin(a)); v = (-u[1], u[0])     # along, across
            for su in (-1, 1):
                for sv in (-1, 1):
                    pts.append((p[0] + u[0] * ALONG * su + v[0] * ACROSS * sv, p[1] + u[1] * ALONG * su + v[1] * ACROSS * sv))
        ax_ = (math.cos(ang), math.sin(ang)); ay_ = (-ax_[1], ax_[0])
        us = [(p[0] - cx) * ax_[0] + (p[1] - cy) * ax_[1] for p in pts]
        vs = [(p[0] - cx) * ay_[0] + (p[1] - cy) * ay_[1] for p in pts]
        u0, u1, v0, v1 = min(us), max(us), min(vs), max(vs)
        r = min(CORNER, (u1 - u0) / 2, (v1 - v0) / 2)
        out = []
        for (ccu, ccv, start) in ((u1 - r, v1 - r, 0), (u0 + r, v1 - r, 90), (u0 + r, v0 + r, 180), (u1 - r, v0 + r, 270)):
            for s in range(0, 91, 15):
                th = math.radians(start + s)
                pu, pv = ccu + r * math.cos(th), ccv + r * math.sin(th)
                x = cx + ax_[0] * pu + ay_[0] * pv; y = cy + ax_[1] * pu + ay_[1] * pv
                lng, lat = ll(x, y)
                out.append([round(lng, 8), round(lat, 8)])
        out.append(out[0])
        new_geoms.setdefault(id(f), []).append(out)

    for f in pads:
        rs = new_geoms[id(f)]
        f["geometry"] = {"type": "Polygon", "coordinates": [rs[0]]} if len(rs) == 1 else \
                        {"type": "MultiPolygon", "coordinates": [[r] for r in rs]}

    # Check: every tee's marker pair inside a pad.
    bad = 0
    for t in tees:
        p = xy(t[0], t[1])
        if not any(inside(p, [xy(*q) for q in r]) for f in pads for r in rings_of(f["geometry"])):
            bad += 1
    json.dump(course, open(COURSE, "w"), separators=(",", ":"))
    print(f"{len(pad_rings)} pads redrawn for {len(tees)} tees; tees outside a pad: {bad}")


if __name__ == "__main__":
    main()
