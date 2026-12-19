// Approximate green slope, the same way the iPhone app works it out (GreenSlope.swift): heights from the LiDAR
// terrain on a 1 m grid round the traced green, smoothed over about 3 m so single noisy cells don't show as bumps,
// then the slope over 4 m at each metre, as a colour, with arrows pointing downhill. Labelled "Approximate" because
// it is. The heights come from the hole's 1 m patch (terrain.fine, cut by tools/course3d/split.mjs from the same
// terrain tiles the 3D map uses), so nothing extra is downloaded.
import { loadHole3d } from "./course3d";

const M = 111320;

function patches(fine) {
  if (!fine?.p?.length || !fine.cm) return [];
  const bin = atob(fine.cm), bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  const all = new Int16Array(bytes.buffer, 0, bytes.length >> 1);
  let off = 0;
  return fine.p.map(([w, s, e, n, W, H]) => {
    const p = { w, s, e, n, W, H, cm: all.subarray(off, off + W * H) };
    off += W * H;
    return p;
  });
}

// Height in metres at (lng, lat) from one patch (bilinear), or NaN outside it.
function heightAt(p, lng, lat) {
  const fx = (lng - p.w) / (p.e - p.w) * (p.W - 1), fy = (p.n - lat) / (p.n - p.s) * (p.H - 1);
  if (!(fx >= 0 && fy >= 0 && fx <= p.W - 1 && fy <= p.H - 1)) return NaN;
  const i = Math.min(p.W - 2, Math.floor(fx)), j = Math.min(p.H - 2, Math.floor(fy)), tx = fx - i, ty = fy - j;
  const v = (a, b) => p.cm[b * p.W + a] / 100;
  return (v(i, j) * (1 - tx) + v(i + 1, j) * tx) * (1 - ty) + (v(i, j + 1) * (1 - tx) + v(i + 1, j + 1) * tx) * ty;
}

function inside(x, y, ring) {
  let c = false;
  for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    const [xi, yi] = ring[i], [xj, yj] = ring[j];
    if ((yi > y) !== (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi) c = !c;
  }
  return c;
}

function edgeDistance(x, y, ring) {
  let best = Infinity;
  for (let i = 0; i < ring.length; i++) {
    const [ax, ay] = ring[i], [bx, by] = ring[(i + 1) % ring.length];
    const abx = bx - ax, aby = by - ay, len2 = Math.max(1e-9, abx * abx + aby * aby);
    const t = Math.min(1, Math.max(0, ((x - ax) * abx + (y - ay) * aby) / len2));
    best = Math.min(best, Math.hypot(x - (ax + abx * t), y - (ay + aby * t)));
  }
  return best;
}

/** The slope map for one hole's green, or null when the hole has no traced green or heights there. */
export function computeSlope(course, n) {
  const green = course.features.find(f => f.properties.kind === "green" && f.properties.hole === n);
  if (!green) return null;
  const ll = green.geometry.type === "Polygon" ? green.geometry.coordinates[0] : green.geometry.coordinates[0][0];
  const lngs = ll.map(q => q[0]), lats = ll.map(q => q[1]);
  const c = [(Math.min(...lngs) + Math.max(...lngs)) / 2, (Math.min(...lats) + Math.max(...lats)) / 2];
  const kx = M * Math.cos(c[1] * Math.PI / 180);
  const ring = ll.map(([x, y]) => [(x - c[0]) * kx, (y - c[1]) * M]);
  // The patch that holds the green: the smallest one containing its middle.
  const patch = patches(course.terrain?.fine).filter(p => c[0] > p.w && c[0] < p.e && c[1] > p.s && c[1] < p.n)
    .sort((a, b) => (a.e - a.w) * (a.n - a.s) - (b.e - b.w) * (b.n - b.s))[0];
  if (!patch) return null;
  // Out past the traced edge, so the fringe and collar get their colours too.
  const minX = Math.min(...ring.map(q => q[0])) - 6, maxX = Math.max(...ring.map(q => q[0])) + 6;
  const minY = Math.min(...ring.map(q => q[1])) - 6, maxY = Math.max(...ring.map(q => q[1])) + 6;
  const nx = Math.floor(maxX - minX) + 1, ny = Math.floor(maxY - minY) + 1;
  if (nx <= 3 || ny <= 3 || nx * ny >= 40000) return null;
  let h = new Float64Array(nx * ny);
  let any = false;
  for (let j = 0; j < ny; j++) for (let i = 0; i < nx; i++) {
    const v = heightAt(patch, c[0] + (minX + i) / kx, c[1] + (minY + j) / M);
    h[j * nx + i] = v;
    if (!Number.isNaN(v)) any = true;
  }
  if (!any) return null;
  // Gaussian smoothing, sigma 1.5 m, in two passes.
  const k = []; for (let d = -4; d <= 4; d++) k.push(Math.exp(-(d * d) / (2 * 1.5 * 1.5)));
  const blur = (src, dx, dy) => {
    const out = new Float64Array(src.length);
    for (let j = 0; j < ny; j++) for (let i = 0; i < nx; i++) {
      let s = 0, w = 0;
      for (let q = 0; q < 9; q++) {
        const ii = i + (q - 4) * dx, jj = j + (q - 4) * dy;
        if (ii < 0 || ii >= nx || jj < 0 || jj >= ny) continue;
        const v = src[jj * nx + ii];
        if (!Number.isNaN(v)) { s += v * k[q]; w += k[q]; }
      }
      out[j * nx + i] = w > 0 ? s / w : NaN;
    }
    return out;
  };
  h = blur(blur(h, 1, 0), 0, 1);
  const cells = [], arrows = [];
  for (let j = 2; j < ny - 2; j++) for (let i = 2; i < nx - 2; i++) {
    const x = minX + i, y = minY + j;
    if (!inside(x, y, ring) && edgeDistance(x, y, ring) > 3) continue;
    const gx = (h[j * nx + i + 2] - h[j * nx + i - 2]) / 4, gy = (h[(j + 2) * nx + i] - h[(j - 2) * nx + i]) / 4;
    if (Number.isNaN(gx) || Number.isNaN(gy)) continue;
    const cell = { x, y, percent: Math.hypot(gx, gy) * 100, down: Math.atan2(-gy, -gx) };
    cells.push(cell);
    if (Math.round(x) % 4 === 0 && Math.round(y) % 4 === 0) arrows.push(cell);
  }
  if (!cells.length) return null;
  const radius = Math.max(...ring.map(([x, y]) => Math.hypot(x, y))) || 15;
  return { cells, arrows, outline: ring, radius, maxPercent: Math.max(...cells.map(q => q.percent)), center: { lng: c[0], lat: c[1] } };
}

const cache = new Map();
/** Loads the hole's data (shared with the 3D map) and works out its green slope once per visit. */
export function loadSlope(n) {
  if (!cache.has(n)) cache.set(n, loadHole3d(n).then(course => computeSlope(course, n)).catch(err => { cache.delete(n); throw err; }));
  return cache.get(n);
}

// The key's colours at the middle of each band (<1, 1-2, 2-3, 3-4, 4+ %), blended with no hard steps.
const STOPS = [[0.5, 0.25, 0.55, 0.95], [1.5, 0.25, 0.8, 0.45], [2.5, 0.98, 0.85, 0.2], [3.5, 0.98, 0.55, 0.15], [4.5, 0.95, 0.25, 0.25]];
export function slopeColor(pct) {
  let r, g, b;
  if (pct <= STOPS[0][0]) [, r, g, b] = STOPS[0];
  else {
    const k = STOPS.findIndex(s => pct <= s[0]);
    if (k < 0) [, r, g, b] = STOPS[STOPS.length - 1];
    else {
      const a = STOPS[k - 1], z = STOPS[k];
      let t = (pct - a[0]) / (z[0] - a[0]);
      t = t * t * (3 - 2 * t);
      r = a[1] + (z[1] - a[1]) * t; g = a[2] + (z[2] - a[2]) * t; b = a[3] + (z[3] - a[3]) * t;
    }
  }
  return `rgb(${Math.round(r * 255)},${Math.round(g * 255)},${Math.round(b * 255)})`;
}
