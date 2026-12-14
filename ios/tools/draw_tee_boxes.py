#!/usr/bin/env python3
"""Writes the iPhone 3D tee boxes into ios/MilesGrantGolf/course3d.json from the tracing in ios/tools/tee_boxes.json.

Every box was traced by hand from the satellite photos (Esri z20, checked against Apple's): a clean rounded rectangle,
a strip shared by several tees, or an oval, the size and direction of the real pad, never bigger. This replaces the
"tee" features (one per hole, a MultiPolygon when the hole has several boxes) and nothing else.

It also checks every tee's marker pair (1.52 m each side of the GPS point, across the line to the green): each pair
must sit at least MARGIN inside its box. When one does not, the drawn pair moves to the nearest spot that does, and a
"teemark" point (hole, tee) is written for the app to draw it there; the yardage stays measured from the GPS point
unless the move is over 3 m (then the script stops: fix the tracing or the GPS point). Run after editing the tracing:

    python3 ios/tools/draw_tee_boxes.py
"""
import json, math, os, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
COURSE = os.path.join(ROOT, "MilesGrantGolf", "course3d.json")
HOLES = os.path.join(ROOT, "MGGKit", "Sources", "MGGKit", "Resources", "holes.json")
BOXES = os.path.join(ROOT, "tools", "tee_boxes.json")
M = 111_320.0
MARGIN = 0.85      # meters, marker ball to box edge; pairs closer than this get moved
WANT = 1.0         # ... and a moved pair sits this far inside
STEP = 6           # degrees per point round each rounded corner / oval


def outline(b):
    """The box's outline in local meters, counter-clockwise."""
    cx, cy = b["c"]
    L, W = b["len"], b["wid"]
    a = math.radians(b["ang"])
    pts = []
    if b.get("shape") == "oval":
        for i in range(0, 360, STEP // 2):
            t = math.radians(i)
            pts.append((L / 2 * math.cos(t), W / 2 * math.sin(t)))
    else:
        r = min(b.get("r", 2.0), L / 2, W / 2)
        for ux, uy, s in ((L / 2 - r, W / 2 - r, 0), (-L / 2 + r, W / 2 - r, 90),
                          (-L / 2 + r, -W / 2 + r, 180), (L / 2 - r, -W / 2 + r, 270)):
            for k in range(0, 91, STEP):
                t = math.radians(s + k)
                pts.append((ux + r * math.cos(t), uy + r * math.sin(t)))
    return [(cx + x * math.cos(a) - y * math.sin(a), cy + x * math.sin(a) + y * math.cos(a)) for x, y in pts]


def inside(p, ring):
    c = False
    for (ax, ay), (bx, by) in zip(ring, ring[1:] + ring[:1]):
        if (ay > p[1]) != (by > p[1]) and p[0] < (bx - ax) * (p[1] - ay) / (by - ay) + ax:
            c = not c
    return c


def depth(p, ring):
    """Distance to the edge, negative outside."""
    best = 1e9
    for (ax, ay), (bx, by) in zip(ring, ring[1:] + ring[:1]):
        dx, dy = bx - ax, by - ay
        L = dx * dx + dy * dy
        t = 0 if L == 0 else max(0, min(1, ((p[0] - ax) * dx + (p[1] - ay) * dy) / L))
        best = min(best, math.hypot(p[0] - ax - t * dx, p[1] - ay - t * dy))
    return best if inside(p, ring) else -best


def main():
    course = json.load(open(COURSE))
    holes = {h["number"]: h for h in json.load(open(HOLES))}
    tracing = json.load(open(BOXES))["holes"]
    features, report, n_boxes = [], [], 0
    for n in sorted(holes):
        h, tr = holes[n], tracing[str(n)]
        lat0, lng0 = tr["origin"]
        k = math.cos(math.radians(lat0))
        xy = lambda lat, lng: ((lng - lng0) * M * k, (lat - lat0) * M)
        ll = lambda x, y: [round(lng0 + x / (M * k), 8), round(lat0 + y / M, 8)]
        rings = [outline(b) for b in tr["boxes"]]
        n_boxes += len(rings)
        polys = [[[ll(*p) for p in r] + [ll(*r[0])]] for r in rings]
        geom = {"type": "Polygon", "coordinates": polys[0]} if len(polys) == 1 else {"type": "MultiPolygon", "coordinates": polys}
        features.append({"type": "Feature", "properties": {"kind": "tee", "hole": n}, "geometry": geom})
        g = xy(h["green"]["lat"], h["green"]["lng"])
        for kind, t in sorted(h["tees"].items()):
            p = xy(t["lat"], t["lng"])
            ring = max(rings, key=lambda r: depth(p, r))
            ln = math.hypot(g[0] - p[0], g[1] - p[1])
            side = (-(g[1] - p[1]) / ln * 1.52, (g[0] - p[0]) / ln * 1.52)
            worst = lambda q: min(depth((q[0] + side[0] * s, q[1] + side[1] * s), ring) for s in (-1, 1))
            w = worst(p)
            if w >= MARGIN:
                report.append(f"hole {n:2} {kind:6} pair {w:.2f} m inside")
                continue
            best = None
            for i in range(-80, 81):
                for j in range(-80, 81):
                    s = (i * 0.05, j * 0.05)
                    if (best is None or math.hypot(*s) < math.hypot(*best)) and worst((p[0] + s[0], p[1] + s[1])) >= WANT:
                        best = s
            if best is None or math.hypot(*best) > 3:
                sys.exit(f"hole {n} {kind}: no spot within 3 m puts the markers inside the box; fix the tracing")
            q = (p[0] + best[0], p[1] + best[1])
            features.append({"type": "Feature", "properties": {"kind": "teemark", "hole": n, "tee": kind},
                             "geometry": {"type": "Point", "coordinates": ll(*q)}})
            report.append(f"hole {n:2} {kind:6} pair {w:.2f} m inside -> drawn {math.hypot(*best):.2f} m away, {WANT:.2f} m inside")
    course["features"] = [f for f in course["features"] if f["properties"].get("kind") not in ("tee", "teemark")] + features
    json.dump(course, open(COURSE, "w"), separators=(",", ":"))
    print("\n".join(report))
    moved = sum("->" in r for r in report)
    print(f"{n_boxes} tee boxes on 18 holes; {len(report)} tees with markers; {moved} marker pairs moved")


if __name__ == "__main__":
    main()
