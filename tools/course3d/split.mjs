// Splits public/course3d/course.json into one small file per hole, so a phone only ever downloads and builds the
// part of the property around the hole being played (the whole property at once ran iPhones out of memory).
//
//   /course3d/index.json      { holes: [...] }                      which holes have 3D graphics
//   /course3d/hole/<n>.json   the course data cut to hole n's area   (same shape as course.json)
//
// Run by the Vite plugin in vite.config.js on every build (and served on the fly by `npm run dev`), so
// build.py keeps writing course.json exactly as before.

const M = 111320;                 // metres per degree of latitude
export const HOLE_MARGIN = 250;   // metres of the property kept either side of the hole (full-detail trees reach 160 m)

const bboxOf = (coords, b = [Infinity, Infinity, -Infinity, -Infinity]) => {
  if (typeof coords[0] === "number") {
    b[0] = Math.min(b[0], coords[0]); b[1] = Math.min(b[1], coords[1]);
    b[2] = Math.max(b[2], coords[0]); b[3] = Math.max(b[3], coords[1]);
  } else coords.forEach(c => bboxOf(c, b));
  return b;
};
const hits = (a, b) => a[0] <= b[2] && a[2] >= b[0] && a[1] <= b[3] && a[3] >= b[1];

// Metres from a point to the hole's line (back tees -> fairway centreline -> green)
function lineDist(line, lng, lat) {
  const k = Math.cos(lat * Math.PI / 180), P = [lng * M * k, lat * M];
  let best = Infinity;
  for (let i = 0; i < line.length - 1; i++) {
    const A = [line[i][0] * M * k, line[i][1] * M], B = [line[i + 1][0] * M * k, line[i + 1][1] * M];
    const dx = B[0] - A[0], dy = B[1] - A[1];
    const t = Math.max(0, Math.min(1, ((P[0] - A[0]) * dx + (P[1] - A[1]) * dy) / (dx * dx + dy * dy || 1)));
    best = Math.min(best, Math.hypot(P[0] - A[0] - t * dx, P[1] - A[1] - t * dy));
  }
  return best;
}

// Keep a shape (or part of one) when it is near the hole: small things (trees, houses, bunkers, pools) by their
// distance from the hole's line, big ones (the course-wide rough, roads, hedge rows) when they reach into the area.
// Multi-part shapes keep only the parts that do.
function near(coords, line, box) {
  const b = bboxOf(coords);
  if (!hits(b, box)) return false;
  const k = Math.cos(b[1] * Math.PI / 180), size = Math.hypot((b[2] - b[0]) * M * k, (b[3] - b[1]) * M);
  return size > 80 || lineDist(line, (b[0] + b[2]) / 2, (b[1] + b[3]) / 2) <= HOLE_MARGIN + size / 2;
}
function cut(f, line, box) {
  const g = f.geometry;
  if (g.type === "MultiPolygon" || g.type === "MultiLineString") {
    const parts = g.coordinates.filter(p => near(p, line, box));
    if (!parts.length) return null;
    return parts.length === g.coordinates.length ? f : { ...f, geometry: { ...g, coordinates: parts } };
  }
  return near(g.coordinates, line, box) ? f : null;
}
const centre = f => { const b = bboxOf(f.geometry.coordinates); return [(b[0] + b[2]) / 2, (b[1] + b[3]) / 2]; };

// The ground-height grid cut to the box (heights are int16 centimetres, base64, row 0 = north)
function cutGrid(grid, box) {
  const [w, s, e, n] = grid.bounds, W = grid.w, H = grid.h;
  const col = lng => (lng - w) / (e - w) * (W - 1), row = lat => (n - lat) / (n - s) * (H - 1);
  const x0 = Math.max(0, Math.floor(col(box[0])) - 1), x1 = Math.min(W - 1, Math.ceil(col(box[2])) + 1);
  const y0 = Math.max(0, Math.floor(row(box[3])) - 1), y1 = Math.min(H - 1, Math.ceil(row(box[1])) + 1);
  if (x1 - x0 < 1 || y1 - y0 < 1) return null;
  const src = Buffer.from(grid.cm, "base64"), nw = x1 - x0 + 1, nh = y1 - y0 + 1, out = Buffer.alloc(nw * nh * 2);
  for (let y = 0; y < nh; y++) src.copy(out, y * nw * 2, ((y0 + y) * W + x0) * 2, ((y0 + y) * W + x1 + 1) * 2);
  const lngAt = x => w + x / (W - 1) * (e - w), latAt = y => n - y / (H - 1) * (n - s);
  return { bounds: [lngAt(x0), latAt(y1), lngAt(x1), latAt(y0)], w: nw, h: nh, cm: out.toString("base64") };
}

// Fine ground heights for one hole: a 1 m patch round every bunker near the hole's line and round the hole's own tee
// boxes and green. The app's own height grid is 3 m, the map's terrain tiles about 1 m, so things the 3D scene stands
// on the ground at a bunker's edge (the grass lips, tee markers) sat up to 0.25 m above or below the ground the map
// draws. Each height here is read from the terrain tiles the way MapLibre reads them when it drapes the map (its
// vertex shader takes texel i of a tile as the height AT i/256 of the tile and blends to the next texel), so the
// patches agree with the drawn ground whatever the tiles hold. Heights are int16 centimetres, row 0 = north, all
// patches one after another in `cm`; `p` lists each patch as [west, south, east, north, columns, rows].
const FINE_REACH = 170;   // metres from the hole's line: the scene builds bunker lips out to 160 m
const FINE_MARGIN = 3.5;  // metres round each shape: the lips sample 1.6 m either side of the edge, plus a blend band
function finePatches(terrain, demTile, features, own, line) {
  const Z = terrain.maxzoom, N = 2 ** Z, D = 256;
  const texel = (i, j) => { const t = demTile(Z, Math.floor(i / D), Math.floor(j / D)); return t && t.size === D ? t[(j % D) * D + (i % D)] : null; };
  const at = (lng, lat) => {
    const r = lat * Math.PI / 180, X = (lng + 180) / 360 * N * D, Y = (1 - Math.log(Math.tan(r) + 1 / Math.cos(r)) / Math.PI) / 2 * N * D;
    const i = Math.floor(X), j = Math.floor(Y), fx = X - i, fy = Y - j;
    const a = texel(i, j), b = texel(i + 1, j), c = texel(i, j + 1), d = texel(i + 1, j + 1);
    if (a == null || b == null || c == null || d == null) return null;
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy;
  };
  const rings = [];
  for (const f of features) {
    const pr = f.properties, g = f.geometry;
    if (pr.kind !== "bunker" && !((pr.kind === "tee" || pr.kind === "green") && own.includes(f))) continue;
    const polys = g.type === "Polygon" ? [g.coordinates] : g.type === "MultiPolygon" ? g.coordinates : [];
    for (const poly of polys) if (pr.kind !== "bunker" || poly[0].some(([x, y]) => lineDist(line, x, y) <= FINE_REACH)) rings.push(poly[0]);
  }
  const p = [], parts = [];
  for (const ring of rings) {
    const b = bboxOf(ring), k = Math.cos(((b[1] + b[3]) / 2) * Math.PI / 180), r7 = v => Math.round(v * 1e7) / 1e7;
    const w = r7(b[0] - FINE_MARGIN / (M * k)), e = r7(b[2] + FINE_MARGIN / (M * k)), s = r7(b[1] - FINE_MARGIN / M), n = r7(b[3] + FINE_MARGIN / M);
    const W = Math.ceil((e - w) * M * k) + 1, H = Math.ceil((n - s) * M) + 1, buf = Buffer.alloc(W * H * 2);
    let ok = true;
    for (let j = 0; j < H && ok; j++) for (let i = 0; i < W; i++) {
      const v = at(w + (e - w) * i / (W - 1), n - (n - s) * j / (H - 1));
      if (v == null) { ok = false; break; }
      buf.writeInt16LE(Math.max(-32768, Math.min(32767, Math.round(v * 100))), (j * W + i) * 2);
    }
    if (ok) { p.push([w, s, e, n, W, H]); parts.push(buf); }
  }
  return p.length ? { p, cm: Buffer.concat(parts).toString("base64") } : null;
}

// demTile (optional): (z, x, y) => that terrain tile's heights (dem_png.mjs); with it every hole also gets `terrain.fine`
export function splitCourse(course, demTile) {
  const feats = course.features;
  // every green's centre, for the hole-number badges shown when zoomed out over the whole course
  const badges = feats.filter(f => f.properties.kind === "green" && f.properties.hole).map(f => {
    const ring = f.geometry.type === "Polygon" ? f.geometry.coordinates[0] : f.geometry.coordinates[0][0];
    return { n: f.properties.hole, c: ring.reduce((a, q) => [a[0] + q[0] / ring.length, a[1] + q[1] / ring.length], [0, 0]) };
  });
  const holes = {};
  for (const n of course.holes) {
    const own = feats.filter(f => f.properties.hole === n);
    const green = own.find(f => f.properties.kind === "green"), tees = own.filter(f => f.properties.kind === "tee");
    if (!green || !tees.length) continue;
    // the hole's line: from the tee farthest from the green, along the fairway centreline, to the green
    const g = centre(green), far = tees.map(centre).sort((p, q) => lineDist([q, q], ...g) - lineDist([p, p], ...g));
    const spine = own.find(f => f.properties.kind === "spine")?.geometry.coordinates || [];
    const line = [...far, ...spine, g];
    const b = bboxOf(line);
    const k = Math.cos(((b[1] + b[3]) / 2) * Math.PI / 180);
    const dLng = HOLE_MARGIN / (M * k), dLat = HOLE_MARGIN / M;
    const box = [b[0] - dLng, b[1] - dLat, b[2] + dLng, b[3] + dLat];
    const features = feats.map(f => (f.properties.kind === "outline" ? f : cut(f, line, box))).filter(Boolean);
    const terrain = course.terrain && { ...course.terrain };
    if (terrain?.grid) { const g = cutGrid(terrain.grid, box); if (g) terrain.grid = g; }
    if (terrain && demTile) { const fine = finePatches(terrain, demTile, features, own, line); if (fine) terrain.fine = fine; }
    holes[n] = { type: course.type, holes: course.holes, hole: n, area: box, terrain, badges, features };
  }
  return { index: { holes: course.holes.filter(n => holes[n]) }, holes };
}
