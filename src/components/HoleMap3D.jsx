import { useCallback, useEffect, useRef, useState } from "react";
import { getOption, setOption } from "../lib/prefs";
import { playTap } from "../lib/sounds";
import { createPortal } from "react-dom";
import HoleLoader from "./HoleLoader";
import maplibregl from "maplibre-gl";
import "maplibre-gl/dist/maplibre-gl.css";
import { createRealisticLayer, GROUND_TEXTURES, GROUND_PIXEL_RATIO, turfDrift } from "./realScene";
import { fairwayDetail, greenDetail, teeDetail } from "./groundDetail";
import { COURSE_PLACES, placeBadgeHtml } from "../lib/places";
import { loadHole3d } from "../lib/course3d";

// Illustrated, tilted 3D view of a hole: drawn fairways, greens, bunkers and water
// (public/course3d/course.json), low-poly trees and houses, plus the same overlays as
// the satellite map (yardage arcs, press-and-hold rangefinder, shots, GPS, radar).

const M = 111320;            // meters per degree of latitude
const PITCH = 48;            // standard overview tilt
// Camera angle presets, cycled by the Angle button
const ANGLES = [
  { key: "std", label: "STD", pitch: PITCH },
  { key: "low", label: "LOW", pitch: 66 },
  { key: "ground", label: "GROUND", pitch: 82 },
  { key: "top", label: "TOP", pitch: 0 },
];
const FLY_EYE = 9;           // fly-through camera height: about 30 ft
const LOOK_IDLE_MS = 5000;   // "View from here" goes back to the whole hole after 5 s with no touch
const STAND_EYE = 2;         // "look from a spot" camera height: standing eye level
const BADGE_ZOOM = 17.0;     // hole-number badges never show when zoomed in closer than this
const FLAG_ROOM = 56;        // the flag stands above the green, so leave space at the top

// Ground height (meters, already exaggerated like the map's terrain) from the course's
// compact height grid; 0 where there's no grid.
// fine: also use the hole's 1 m patches (terrain.fine, cut by tools/course3d/split.mjs from the very terrain tiles the
// map drapes) round its bunkers, tee boxes and green, so what the 3D scene stands on the ground there (bunker lips,
// tee markers) meets the drawn ground instead of the 3 m grid's smoothed copy of it. Inside a patch the fine height
// takes over across a 1.5 m band from the patch's edge, so the ground has no step there. GFX LOW passes false and
// keeps the 3 m grid alone (nothing is added to LOW).
const terrainCache = new WeakMap();
const int16s = b64 => {
  const bin = atob(b64), cm = new Int16Array(bin.length / 2);
  for (let i = 0; i < cm.length; i++) cm[i] = ((bin.charCodeAt(2 * i) | (bin.charCodeAt(2 * i + 1) << 8)) << 16) >> 16;
  return cm;
};
function terrainOf(course, fine = false) {
  const key = fine ? "fine" : "grid", hit = terrainCache.get(course);
  if (hit?.[key]) return hit[key];
  const t = course.terrain, E = t?.exaggeration || 1;
  let height = () => 0;
  if (t?.grid) {
    const g = t.grid, cm = int16s(g.cm);
    const [w, s, e, n] = g.bounds;
    height = (lng, lat) => {
      const x = (lng - w) / (e - w) * (g.w - 1), y = (n - lat) / (n - s) * (g.h - 1);
      const x0 = Math.floor(x), y0 = Math.floor(y);
      if (x0 < 0 || y0 < 0 || x0 >= g.w - 1 || y0 >= g.h - 1) return 0;
      const fx = x - x0, fy = y - y0, at = (i, j) => cm[j * g.w + i] / 100;
      return at(x0, y0) * (1 - fx) * (1 - fy) + at(x0 + 1, y0) * fx * (1 - fy) + at(x0, y0 + 1) * (1 - fx) * fy + at(x0 + 1, y0 + 1) * fx * fy;
    };
  }
  if (fine && t?.fine?.p?.length) {
    const cm = int16s(t.fine.cm), coarse = height;
    let o = 0;
    const patches = t.fine.p.map(([w, s, e, n, W, H]) => {
      const p = { w, s, e, n, W, H, o, mx: (e - w) * M * Math.cos((s + n) / 2 * Math.PI / 180) / 1.5, my: (n - s) * M / 1.5 };
      o += W * H;
      return p;
    });
    if (o === cm.length) height = (lng, lat) => {
      const c = coarse(lng, lat);
      let best = 0, val = c;
      for (const p of patches) {
        if (lng <= p.w || lng >= p.e || lat <= p.s || lat >= p.n) continue;
        const u = (lng - p.w) / (p.e - p.w), v = (p.n - lat) / (p.n - p.s);
        const wgt = Math.min(1, Math.min(u, 1 - u) * p.mx, Math.min(v, 1 - v) * p.my);   // 0 at the patch's edge, 1 from 1.5 m inside
        if (wgt <= best) continue;
        const x = u * (p.W - 1), y = v * (p.H - 1), x0 = Math.min(p.W - 2, Math.floor(x)), y0 = Math.min(p.H - 2, Math.floor(y));
        const fx = x - x0, fy = y - y0, at = (i, j) => cm[p.o + j * p.W + i] / 100;
        const f = at(x0, y0) * (1 - fx) * (1 - fy) + at(x0 + 1, y0) * fx * (1 - fy) + at(x0, y0 + 1) * (1 - fx) * fy + at(x0 + 1, y0 + 1) * fx * fy;
        best = wgt; val = c + wgt * (f - c);
      }
      return val;
    };
  }
  const out = { E, ground: (lng, lat) => height(lng, lat) * E };
  terrainCache.set(course, { ...hit, [key]: out });
  return out;
}
const smoothstep = (a, b, x) => { const t = Math.max(0, Math.min(1, (x - a) / (b - a || 1))); return t * t * (3 - 2 * t); };

// Convex hull (for a house's shadow: its footprint swept away from the sun)
function hull(pts) {
  const p = [...pts].sort((a, b) => a[0] - b[0] || a[1] - b[1]), cross = (o, a, b) => (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0]);
  const lo = [], up = [];
  for (const q of p) { while (lo.length >= 2 && cross(lo[lo.length - 2], lo[lo.length - 1], q) <= 0) lo.pop(); lo.push(q); }
  for (const q of p.reverse()) { while (up.length >= 2 && cross(up[up.length - 2], up[up.length - 1], q) <= 0) up.pop(); up.push(q); }
  const h = lo.slice(0, -1).concat(up.slice(0, -1));
  return [...h, h[0]];
}

// Walking path for the fly-through: tee → fairway centerline (follows doglegs) → green,
// smoothed with a Catmull-Rom curve. at(s) gives the point s meters along it.
function walkPath(tee, green, spine) {
  const k = Math.cos(tee.lat * Math.PI / 180);
  const toM = p => [(p.lng - tee.lng) * M * k, (p.lat - tee.lat) * M];
  const toLL = ([x, y]) => ({ lng: tee.lng + x / (M * k), lat: tee.lat + y / M });
  const toGreen = p => haversineYards(p.lat, p.lng, green.lat, green.lng);
  const teeDist = toGreen(tee);
  const mids = spine.filter(p => toGreen(p) < teeDist - 15 && toGreen(p) > 20);
  const ctrl = [tee, ...mids, green].map(toM);
  const pts = [];
  for (let i = 0; i < ctrl.length - 1; i++) {
    const p0 = ctrl[Math.max(0, i - 1)], p1 = ctrl[i], p2 = ctrl[i + 1], p3 = ctrl[Math.min(ctrl.length - 1, i + 2)];
    for (let j = 0; j < 16; j++) {
      const t = j / 16, t2 = t * t, t3 = t2 * t;
      pts.push([0, 1].map(d => 0.5 * (2 * p1[d] + (p2[d] - p0[d]) * t + (2 * p0[d] - 5 * p1[d] + 4 * p2[d] - p3[d]) * t2 + (3 * p1[d] - p0[d] - 3 * p2[d] + p3[d]) * t3)));
    }
  }
  pts.push(ctrl[ctrl.length - 1]);
  const cum = [0];
  for (let i = 1; i < pts.length; i++) cum.push(cum[i - 1] + Math.hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1]));
  const total = cum[cum.length - 1];
  const at = s => {
    if (s <= 0) {   // behind the tee: extend the first stretch backwards
      const [a, b] = pts, L = Math.hypot(b[0] - a[0], b[1] - a[1]) || 1;
      return toLL([a[0] + (b[0] - a[0]) * s / L, a[1] + (b[1] - a[1]) * s / L]);
    }
    if (s >= total) return toLL(pts[pts.length - 1]);
    let lo = 0, hi = cum.length - 1;
    while (hi - lo > 1) { const mid = (lo + hi) >> 1; if (cum[mid] < s) lo = mid; else hi = mid; }
    const f = (s - cum[lo]) / (cum[hi] - cum[lo] || 1);
    return toLL([pts[lo][0] + (pts[hi][0] - pts[lo][0]) * f, pts[lo][1] + (pts[hi][1] - pts[lo][1]) * f]);
  };
  return { at, total };
}
const EMPTY = { type: "FeatureCollection", features: [] };
// The automatic fly-through plays at most once a week on each hole for each person, like the iPhone app
// (Hole3DView.swift FlyPolicy). Me > Settings, or "Don't show again" during a flight, turns it off.
const FLY_WEEK = 7 * 24 * 3600 * 1000;
const flyKey = (user, n) => `mgg_autofly_last_${user}_${n}`;
function flyDue(user, n) {
  if (!getOption("autoFly")) return false;
  try { const last = Number(localStorage.getItem(flyKey(user, n))) || 0; return !last || Date.now() - last >= FLY_WEEK; } catch { return true; }
}
function flyPlayed(user, n) { try { localStorage.setItem(flyKey(user, n), String(Date.now())); } catch { /* private mode */ } }

const yds2m = y => y / 1.09361;
function haversineYards(lat1, lng1, lat2, lng2) {
  const R = 6371000, p1 = lat1 * Math.PI / 180, p2 = lat2 * Math.PI / 180;
  const a = Math.sin((p2 - p1) / 2) ** 2 + Math.cos(p1) * Math.cos(p2) * Math.sin((lng2 - lng1) * Math.PI / 360) ** 2;
  return 2 * R * Math.asin(Math.sqrt(a)) * 1.09361;
}
function bearingOf(a, b) {
  const dL = (b.lng - a.lng) * Math.PI / 180, p1 = a.lat * Math.PI / 180, p2 = b.lat * Math.PI / 180;
  const y = Math.sin(dL) * Math.cos(p2), x = Math.cos(p1) * Math.sin(p2) - Math.sin(p1) * Math.cos(p2) * Math.cos(dL);
  return (Math.atan2(y, x) * 180 / Math.PI + 360) % 360;
}
function destPoint(lat, lng, brg, yards) {
  const d = yds2m(yards) / 6371000, br = brg * Math.PI / 180, p1 = lat * Math.PI / 180, l1 = lng * Math.PI / 180;
  const p2 = Math.asin(Math.sin(p1) * Math.cos(d) + Math.cos(p1) * Math.sin(d) * Math.cos(br));
  const l2 = l1 + Math.atan2(Math.sin(br) * Math.sin(d) * Math.cos(p1), Math.cos(d) - Math.sin(p1) * Math.sin(p2));
  return { lat: p2 * 180 / Math.PI, lng: l2 * 180 / Math.PI };
}
function teeOf(hole, tee) {
  const t = hole.tees[tee];
  return t && isFinite(t.lat) && isFinite(t.lng) ? t : hole.tees.mens;
}

// ── Low-poly trees ────────────────────────────────────────────────────────
function ngon(lng, lat, r, n, rot) {
  const k = Math.cos(lat * Math.PI / 180), pts = [];
  for (let i = 0; i < n; i++) {
    const a = rot + 2 * Math.PI * i / n;
    pts.push([lng + r * Math.cos(a) / (M * k), lat + r * Math.sin(a) / M]);
  }
  pts.push(pts[0]);
  return [pts];
}
function starPoly(lng, lat, rOut, rIn, n, rot) {
  const k = Math.cos(lat * Math.PI / 180), pts = [];
  for (let i = 0; i < n * 2; i++) {
    const a = rot + Math.PI * i / n, r = i % 2 ? rIn : rOut;
    pts.push([lng + r * Math.cos(a) / (M * k), lat + r * Math.sin(a) / M]);
  }
  pts.push(pts[0]);
  return [pts];
}
function buildTrees(features) {
  const solids = [], shadows = [];
  const P = (coordinates, props) => ({ type: "Feature", properties: props, geometry: { type: "Polygon", coordinates } });
  features.forEach((f, i) => {
    const [lng, lat] = f.geometry.coordinates;
    const { r, h, type } = f.properties;
    const k = Math.cos(lat * Math.PI / 180), rot = (i * 0.618) % (Math.PI / 4);
    const shade = Math.max(r, 1.6);
    // The sun is to the south in this imagery, so shadows fall to the north
    shadows.push(P(ngon(lng - 0.1 * shade / (M * k), lat + 0.55 * shade / M, shade * 1.05, 12, rot), {}));
    if (type === "palm") {
      solids.push(P(ngon(lng, lat, 0.16, 6, rot), { b: 0, t: h - 0.4, c: 9 }));
      const fr = Math.max(Math.min(r, 2.0), 1.3);
      solids.push(P(starPoly(lng, lat, fr, fr * 0.32, 7, rot), { b: h - 0.8, t: h - 0.4, c: 3 }));
      solids.push(P(ngon(lng, lat, 0.4, 6, rot), { b: h - 0.5, t: h, c: 4 }));
      return;
    }
    // Broadleaf tree: a stack of shrinking round tiers gives a domed crown; wide trees
    // (live oaks and banyans) get extra lobes so they read as one broad, lumpy canopy.
    const c = i % 3, n = r > 6 ? 14 : 10;
    solids.push(P(ngon(lng, lat, 0.3 + r * 0.06, 6, rot), { b: 0, t: h * 0.5, c: 9 }));
    [[0.82, 0.30, 0.52], [1.0, 0.50, 0.74], [0.78, 0.72, 0.90], [0.45, 0.88, 1.0]].forEach(([rf, b, t], j) =>
      solids.push(P(ngon(lng, lat, r * rf, n, rot + j * 0.3), { b: h * b, t: h * t, c })));
    if (r > 6) {
      const lobes = 5;
      for (let j = 0; j < lobes; j++) {
        const a = rot + j * 2 * Math.PI / lobes, off = r * 0.52;
        const lx = lng + off * Math.cos(a) / (M * k), ly = lat + off * Math.sin(a) / M;
        solids.push(P(ngon(lx, ly, r * 0.5, 10, a), { b: h * 0.42, t: h * (0.78 + 0.06 * (j % 2)), c: (c + j) % 3 }));
      }
    }
  });
  return { solids: { type: "FeatureCollection", features: solids }, shadows: { type: "FeatureCollection", features: shadows } };
}

// ── Map style ─────────────────────────────────────────────────────────────
function buildStyle(course) {
  const ground = { type: "FeatureCollection", features: course.features.filter(f => f.properties.kind !== "tree") };
  const trees = buildTrees(course.features.filter(f => f.properties.kind === "tree"));
  const kind = k => ["==", ["get", "kind"], k];
  const fill = (id, k, color, extra = {}) => ({ id, type: "fill", source: "ground", filter: kind(k), paint: { "fill-color": color, "fill-antialias": true, ...extra } });
  const M_PX13 = 1 / (78271.517 * Math.cos(27.148 * Math.PI / 180) / 2 ** 13);   // screen px per metre at zoom 13
  const houseShadows = { type: "FeatureCollection", features: course.features.filter(f => f.properties.kind === "building").map(f => {
    const ring = f.geometry.coordinates[0], lat = ring[0][1], k = Math.cos(lat * Math.PI / 180);
    const off = (f.properties.h > 7 ? 7.5 : 4.2);   // wall + roof height × sun angle
    const moved = ring.map(([x, y]) => [x - 0.12 * off / (M * k), y + 0.75 * off / M]);
    return { type: "Feature", properties: {}, geometry: { type: "Polygon", coordinates: [hull([...ring, ...moved])] } };
  }) };
  // Tee boxes are raised, flat-cut platforms. Their bank is shaded like the bunkers' baked shading, as true-size
  // shapes drawn UNDER the tee, so only what sticks out past the tee's own outline shows: the sun is in the
  // south, so the north bank is in shade (two steps, soft) and the south bank catches the light.
  const teeBank = { type: "FeatureCollection", features: course.features.filter(f => f.properties.kind === "tee" && f.geometry.type === "Polygon").flatMap(f => {
    const ring = f.geometry.coordinates[0], n = ring.length - 1, lat = ring[0][1], kx = M * Math.cos(lat * Math.PI / 180);
    if (n < 3) return [];
    const pts = ring.slice(0, n).map(([x, y]) => [x * kx, y * M]);                    // metres
    let area = 0;
    pts.forEach((p, i) => { const q = pts[(i + 1) % n]; area += p[0] * q[1] - q[0] * p[1]; });
    const out = area > 0 ? 1 : -1;                                                       // which side is outside
    const shape = (s, grow, dx, dy) => {                                                 // outline pushed out by `grow` m, moved by (dx, dy) m
      const r = pts.map((p, i) => {
        const a = pts[(i + n - 1) % n], b = pts[(i + 1) % n], tx = b[0] - a[0], ty = b[1] - a[1], l = Math.hypot(tx, ty) || 1;
        return [(p[0] + out * grow * ty / l + dx) / kx, (p[1] - out * grow * tx / l + dy) / M];
      });
      return { type: "Feature", properties: { s }, geometry: { type: "Polygon", coordinates: [[...r, r[0]]] } };
    };
    return [shape("shade", 0.25, -0.1, 0.75), shape("shade", 0.1, -0.06, 0.45), shape("lit", 0.2, 0.06, -0.5)];
  }) };
  const terr = course.terrain;
  const demSource =terr && { type: "raster-dem", tiles: [location.origin + terr.tiles], encoding: "terrarium", tileSize: 256,
    minzoom: terr.minzoom, maxzoom: terr.maxzoom, bounds: terr.bounds };
  return {
    version: 8,
    ...(terr ? { terrain: { source: "dem", exaggeration: terr.exaggeration } } : {}),
    sources: {
      ...(terr ? { dem: demSource, demShade: { ...demSource } } : {}),
      houseShadows: { type: "geojson", data: houseShadows },
      teeBank: { type: "geojson", data: teeBank },
      photo: { type: "raster", tiles: ["https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}"],
               tileSize: 256, maxzoom: 19, attribution: "Imagery © Esri, Maxar, Earthstar Geographics" },
      ground: { type: "geojson", data: ground },
      treeShadows: { type: "geojson", data: trees.shadows },
      trees: { type: "geojson", data: trees.solids },
      guide: { type: "geojson", data: EMPTY },
      arcs: { type: "geojson", data: EMPTY },
      shots: { type: "geojson", data: EMPTY },
      measure: { type: "geojson", data: EMPTY },
    },
    sky: { "sky-color": "#8ccbf0", "horizon-color": "#e3f2f8", "fog-color": "#e8f1ea", "sky-horizon-blend": 0.6, "horizon-fog-blend": 0.7, "fog-ground-blend": 0.9, "atmosphere-blend": 0 },
    light: { anchor: "map", position: [1.4, 135, 40], intensity: 0.38, color: "#ffffff" },
    layers: [
      { id: "bg", type: "background", paint: { "background-color": "#6f8563" } },   // shows only until the photo tiles arrive (a pattern here would hide the photo on terrain)
      // Around the course the real aerial photo is the ground (parking lots, streets, yards, courts),
      // graded a little brighter and greener so it sits next to the drawn turf
      { id: "photo", type: "raster", source: "photo", paint: { "raster-saturation": 0.12, "raster-contrast": 0.05, "raster-brightness-min": 0.04, "raster-fade-duration": 0 } },
      fill("course", "course", "#4d9a45"),
      fill("lawn", "lawn", "#56a04a"),       // mowed lawns between the condos
      // Lakes: dark, still water with a wet bank line and a thin bright edge
      { id: "water-bank", type: "line", source: "ground", filter: kind("water"), layout: { "line-join": "round" },
        paint: { "line-color": "#3c4a2c", "line-opacity": 0.55, "line-width": ["interpolate", ["exponential", 2], ["zoom"], 15, 1.5, 19, 12, 21, 44], "line-blur": ["interpolate", ["exponential", 2], ["zoom"], 15, 1, 19, 7, 21, 26] } },
      fill("water", "water", "#2c5a66"),
      { id: "water-edge", type: "line", source: "ground", filter: kind("water"), paint: { "line-color": "#9fc4c4", "line-opacity": 0.45, "line-width": 1 } },
      fill("bridge", "bridge", "#9a7b55"),
      // Perimeter road (Miles Grant Road): black asphalt at its true width, a worn grey shoulder line
      // and a yellow dashed centre line (3 m dashes, 9 m gaps)
      // (true-width polygons from build.py: line widths are in screen pixels and pulse on 3D terrain)
      fill("road-case", "roadcase", "#a9a79f"),
      fill("road", "road", "#8a8b8d"),
      { ...fill("road-line", "roadline", "#f2c81e"), minzoom: 15.5 },
      fill("fairway", "fairway", "#79c552"),
      fill("stripe", "stripe", "#86d05e"),
      { id: "fairway-edge", type: "line", source: "ground", filter: kind("fairway"), paint: { "line-color": "#4f9a45", "line-width": 6, "line-blur": 5, "line-opacity": 0.75 } },
      fill("collar", "collar", "#6fbd4f"),
      { id: "collar-edge", type: "line", source: "ground", filter: kind("collar"), paint: { "line-color": "#4f9a45", "line-width": 4, "line-blur": 4, "line-opacity": 0.6 } },
      fill("fringe", "fringe", "#62b348"),
      fill("green", "green", "#a3e672"),
      { id: "green-edge", type: "line", source: "ground", filter: kind("green"), paint: { "line-color": "#6cba4d", "line-width": 3, "line-blur": 3, "line-opacity": 0.8 } },
      { id: "tee-shade", type: "fill", source: "teeBank", filter: ["==", ["get", "s"], "shade"], paint: { "fill-color": "#10301a", "fill-opacity": 0.21, "fill-antialias": false } },
      { id: "tee-lit", type: "fill", source: "teeBank", filter: ["==", ["get", "s"], "lit"], paint: { "fill-color": "#d9f08a", "fill-opacity": 0.1, "fill-antialias": false } },
      fill("tee", "tee", "#8bd862"),
      // the cut edge of the tee top: a thin, crisp line a shade darker than the turf (not an outline)
      { id: "tee-edge", type: "line", source: "ground", filter: kind("tee"), minzoom: 17.5, layout: { "line-join": "round" },
        paint: { "line-color": "#4f9a45", "line-width": 1.1, "line-opacity": ["interpolate", ["linear"], ["zoom"], 17.5, 0, 19, 0.7] } },
      // Service driveways / yards, rock gardens, condo lanes and parking lots (asphalt with a concrete
      // curb) and walks, traced on the photo; painted parking-stall lines on top
      fill("paved", "paved", ["match", ["get", "s"], "rock", "#8f8d86", "asphalt", "#a9a8a4", "walk", "#d3cec2", "grass", "#58a048", "deck", "#dde4e7", "court", "#5b9b69", "courtblue", "#3b6ea5", "sand", "#d8c6a0", "lane", "#6a9468", "putt", "#4f9a45", "chip", "#5cab4d", "mat", "#2f7a5c", "mulch", "#b98d55", "#bdb9ae"]),
      { id: "paved-edge", type: "line", source: "ground", filter: kind("paved"), layout: { "line-join": "round" },
        paint: { "line-color": ["match", ["get", "s"], "rock", "#6f6d67", "asphalt", "#b9b4a8", "#a39f94"],
                 "line-width": ["interpolate", ["exponential", 2], ["zoom"], 15, ["match", ["get", "s"], "asphalt", 0.6, 1.2], 22, ["match", ["get", "s"], "asphalt", 14, 1.2]],
                 "line-opacity": ["match", ["get", "s"], "asphalt", 0.9, 0.7] } },
      { id: "marks", type: "line", source: "ground", filter: kind("mark"), minzoom: 17, layout: { "line-cap": "butt" },
        paint: { "line-color": ["coalesce", ["get", "color"], "#ffffff"], "line-opacity": 0.9,
                 "line-width": ["interpolate", ["exponential", 2], ["zoom"], 13, ["*", ["coalesce", ["get", "w"], 0.1], M_PX13], 22, ["*", ["coalesce", ["get", "w"], 0.1], M_PX13 * 512]] } },
      fill("pool", "pool", "#6fcbee"),   // above the paving so a pool deck never hides it
      fill("cartpath-edge", "cartedge", "#a49d8c"),
      fill("cartpath", "cartpath", "#dcd6c8"),
      { id: "house-shadow", type: "fill", source: "houseShadows", paint: { "fill-color": "#0f2a12", "fill-opacity": 0.22 } },
      { id: "tree-shadow", type: "fill", source: "treeShadows", paint: { "fill-color": "#0f2a12", "fill-opacity": 0.24 } },
      // Bunkers: a soft, darker grass lip (only its outer half shows, the sand covers the rest), warm
      // tan sand, then the baked shading: the south lip's shadow inside the trap and the lit north face
      { id: "bunker-lip", type: "line", source: "ground", filter: kind("bunker"), layout: { "line-join": "round" },
        paint: { "line-color": "#285d25", "line-opacity": 0.62,
                 "line-width": ["interpolate", ["exponential", 2], ["zoom"], 16, 1, 19, 6, 21, 22],
                 "line-blur": ["interpolate", ["exponential", 2], ["zoom"], 16, 0.5, 19, 3, 21, 11] } },
      fill("bunker", "bunker", "#e6c598"),
      fill("bunker-shade", "bshade", "#5a3d1e", { "fill-opacity": 0.24, "fill-antialias": false }),
      fill("bunker-lit", "blit", "#fff7e4", { "fill-opacity": 0.3, "fill-antialias": false }),
      { id: "bunker-edge", type: "line", source: "ground", filter: kind("bunker"), paint: { "line-color": "#a7835a", "line-width": 1.2, "line-opacity": 0.75 } },
      ...(terr ? [{ id: "hillshade", type: "hillshade", source: "demShade", paint: { "hillshade-exaggeration": 0.3,
        "hillshade-shadow-color": "rgba(16,38,16,0.6)", "hillshade-highlight-color": "rgba(255,255,236,0.35)",
        "hillshade-accent-color": "rgba(24,48,24,0.3)", "hillshade-illumination-direction": 160, "hillshade-illumination-anchor": "map" } }] : []),
      { id: "arcs", type: "line", source: "arcs", paint: { "line-color": "#fff6d8", "line-width": 1.2, "line-opacity": 0.55, "line-dasharray": [1, 4] } },
      { id: "guide", type: "line", source: "guide", paint: { "line-color": "#fff3c4", "line-width": 2, "line-opacity": 0.8, "line-dasharray": [3, 3] } },
      { id: "shots", type: "line", source: "shots", layout: { "line-cap": "round" }, paint: { "line-color": "#16a34a", "line-width": 3.5, "line-opacity": 0.95 } },
      { id: "measure-solid", type: "line", source: "measure", filter: ["!", ["get", "dash"]], paint: { "line-color": "#fbbf24", "line-width": 2.5 } },
      { id: "measure-dash", type: "line", source: "measure", filter: ["get", "dash"], paint: { "line-color": "#fbbf24", "line-width": 2.5, "line-dasharray": [2, 2] } },
      // Thin gold line roughly round each whole hole: fades in with the hole-number badges when zoomed out
      { id: "hole-outline", type: "line", source: "ground", filter: kind("outline"), layout: { "line-join": "round" },
        paint: { "line-color": "#e8c15a", "line-width": 1.2, "line-opacity": 0 } },
      { id: "buildings", type: "fill-extrusion", source: "ground", filter: kind("building"),
        paint: { "fill-extrusion-color": ["match", ["get", "c"], 0, "#f1ebde", 1, "#e9dcc3", 2, "#f6f3ec", "#ecd6c2"],
                 "fill-extrusion-height": ["get", "h"], "fill-extrusion-base": 0, "fill-extrusion-opacity": 0.96 } },
      { id: "trees", type: "fill-extrusion", source: "trees",
        paint: { "fill-extrusion-color": ["match", ["get", "c"], 0, "#2f7d33", 1, "#3c8e3a", 2, "#286a2d", 3, "#5aa93e", 4, "#4c8f34", 9, "#7a5636", "#2f7d33"],
                 "fill-extrusion-base": ["get", "b"], "fill-extrusion-height": ["get", "t"], "fill-extrusion-opacity": 1 } },
    ],
  };
}

// ── Markers ───────────────────────────────────────────────────────────────
function el(html, cls = "") {
  const d = document.createElement("div");
  d.className = cls;
  d.innerHTML = html;
  return d;
}
const dotHtml = (c, ring = "#fff") => `<div style="width:14px;height:14px;border-radius:50%;background:${c};border:2px solid ${ring};box-shadow:0 1px 4px rgba(0,0,0,0.6)"></div>`;
const flagHtml = (n) => `<div style="position:relative;width:30px;height:44px"><div style="position:absolute;left:0;bottom:0;width:3px;height:42px;background:#fff;border-radius:2px;box-shadow:0 0 3px rgba(0,0,0,0.6)"></div><div class="mgg-flag" style="position:absolute;left:3px;top:0;width:24px;height:16px;background:#fff;border:1px solid rgba(0,0,0,0.35);border-left:0;display:flex;align-items:center;justify-content:center;font:900 11px Inter,sans-serif;color:#0b1a10;transform-origin:left center;box-shadow:0 1px 3px rgba(0,0,0,0.5)">${n}</div></div>`;
// Hole-number badge over a green, shown only in zoomed-out views (current hole in gold)
const holeBadgeHtml = (n, current) => `<div style="opacity:0;transition:opacity .25s;pointer-events:none;width:24px;height:24px;border-radius:50%;background:${current ? "#e8c15a" : "#ffffff"};border:2px solid #0f3b22;display:flex;align-items:center;justify-content:center;font:900 12px Inter,sans-serif;color:#0b1a10;box-shadow:0 2px 6px rgba(0,0,0,0.55)">${n}</div>`;
const tagHtml = (txt, border, color) => `<div style="background:rgba(8,26,16,0.9);border:1px solid ${border};color:${color};font:700 11px Inter,sans-serif;padding:2px 7px;border-radius:5px;white-space:nowrap;box-shadow:0 1px 4px rgba(0,0,0,0.5)">${txt}</div>`;

// Yardage label: centered above the dot, or to one side when the dot is near a screen edge
function labelPlacement(x, width) {
  if (x < 120) return { anchor: "left", offset: [12, -16] };
  if (x > width - 120) return { anchor: "right", offset: [-12, -16] };
  return { anchor: "bottom", offset: [0, -12] };
}

// Fit points into the padded viewport of a tilted map. Perspective makes the near end
// bigger than the far end, so measure on screen and correct a few times.
function fitTilted(map, pts, bearing, pitch, padIn, maxZoom = 19.6) {
  const pad = { ...padIn, top: padIn.top + FLAG_ROOM };
  const c = map.getContainer(), W = c.clientWidth, H = c.clientHeight;
  const availW = W - pad.left - pad.right, availH = H - pad.top - pad.bottom;
  if (availW < 40 || availH < 40) return null;
  const mid = pts.reduce((a, p) => [a[0] + p[0] / pts.length, a[1] + p[1] / pts.length], [0, 0]);
  map.jumpTo({ center: mid, bearing, pitch, zoom: 17 });
  for (let i = 0; i < 6; i++) {
    const ps = pts.map(p => map.project(p));
    const xs = ps.map(p => p.x), ys = ps.map(p => p.y);
    const minX = Math.min(...xs), maxX = Math.max(...xs), minY = Math.min(...ys), maxY = Math.max(...ys);
    const s = Math.min(availW / Math.max(maxX - minX, 1), availH / Math.max(maxY - minY, 1));
    const zoom = Math.min(map.getZoom() + Math.log2(s), maxZoom);
    const dx = (minX + maxX) / 2 - (pad.left + availW / 2), dy = (minY + maxY) / 2 - (pad.top + availH / 2);
    const center = map.unproject([W / 2 + dx, H / 2 + dy]);
    map.jumpTo({ center, zoom });
  }
  return { center: map.getCenter(), zoom: map.getZoom(), bearing, pitch };
}

// Icons for the camera height/tilt buttons

// Loads only this hole's part of the property (see tools/course3d/split.mjs), then draws it. Building the
// whole property for every hole ran iPhones out of memory a couple of holes in.
export default function HoleMap3D(props) {
  const { hole, tee, onLoadError } = props;
  const [data, setData] = useState(null);
  useEffect(() => {
    let live = true;
    loadHole3d(hole.number).then(d => { if (live) setData(d); }).catch(() => { if (live) onLoadError?.(); });
    return () => { live = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [hole.number]);
  if (!data || data.hole !== hole.number)
    return <div style={{ position: "absolute", inset: 0, background: "#0b2215" }}><HoleLoader hole={hole} tee={tee} progress={0.1} label="Loading the 3D course…" /></div>;
  return <HoleMap3DView {...props} course={data} />;
}

function HoleMap3DView({ course, hole, tee, gps, holeShots, pad, recenterTick, approachMode, radarOn,
  onMapTap, onMapMove, onMapMoveEnd, formatShort, playerColor, wind, lowGfx, flyUser = "guest", onFlyChange, onLookChange }) {
  const boxRef = useRef(null);
  const mapRef = useRef(null);
  const readyRef = useRef(false);
  const queueRef = useRef([]);
  const gpsRef = useRef(gps);
  const windRef = useRef(wind);
  const padRef = useRef(pad);
  const gpsMarkerRef = useRef(null);
  const shotMarkersRef = useRef([]);
  const measureMarkersRef = useRef([]);
  const markersRef = useRef(new Set());   // every marker on the map, for hiding ones behind the camera
  const track = m => { markersRef.current.add(m); return m; };
  const ctlRef = useRef({});            // camera actions created along with the map
  const thumbRef = useRef(null);
  const needleRef = useRef(null);
  const [angleIdx, setAngleIdx] = useState(() => {
    try { return Math.max(0, ANGLES.findIndex(a => a.key === localStorage.getItem("mgg_3d_angle"))); } catch { return 0; }
  });
  const pitchRef = useRef(ANGLES[angleIdx].pitch);
  const [looking, setLooking] = useState(false);   // camera is at a "look from here" spot
  // A fly-through is playing: every other button hides, leaving the map, "Tap to dismiss flyby" and "Don't show again"
  const [flyingUI, setFlyingUI] = useState(false);
  const [dontShowFly, setDontShowFly] = useState(false);
  const dontShowRef = useRef(false);
  const onFlyRef = useRef(onFlyChange);
  useEffect(() => { onFlyRef.current = onFlyChange; });
  // "View from here": the Play screen hides every other button while the camera stands at the spot, leaving only
  // Close view; 5 seconds with no touch (counted once the camera has arrived) goes back to the whole hole.
  const onLookRef = useRef(onLookChange);
  useEffect(() => { onLookRef.current = onLookChange; });
  const lookingRef = useRef(false);
  useEffect(() => {
    lookingRef.current = looking;
    onLookRef.current?.(looking);
    if (!looking) return;
    let timer = 0;
    const arm = ms => { clearTimeout(timer); timer = setTimeout(() => ctlRef.current.reset?.(), ms); };
    const touched = () => arm(LOOK_IDLE_MS);
    arm(LOOK_IDLE_MS + 1800);                       // the camera takes 1.8 s to get there
    const evs = ["pointerdown", "pointermove", "wheel", "keydown", "touchstart"];
    evs.forEach(ev => window.addEventListener(ev, touched, { passive: true, capture: true }));
    return () => { clearTimeout(timer); evs.forEach(ev => window.removeEventListener(ev, touched, { capture: true })); };
  }, [looking]);
  useEffect(() => () => onLookRef.current?.(false), []);
  useEffect(() => { dontShowRef.current = dontShowFly; }, [dontShowFly]);
  // loading page: progress 0..1 and what's happening, until the map is ready to show
  const [load, setLoad] = useState({ p: 0.12, label: "Loading the 3D course…", done: false });
  const moveRef = useRef({ f: 0, t: 0, h: 0, p: 0 });   // held controls: forward/back, turn, height, tilt
  // Controls render into the play screen's overlay layer so the app's own overlays can't cover them
  const [overlayHost, setOverlayHost] = useState(null);
  const rootRef = useCallback(node => setOverlayHost(node?.closest(".play-stage") ?? null), []);
  useEffect(() => { gpsRef.current = gps; }, [gps]);
  useEffect(() => { windRef.current = wind; }, [wind]);
  useEffect(() => { padRef.current = pad; });

  const t = teeOf(hole, tee);
  const bearing = bearingOf(t, hole.green);
  const holePts = [hole.tees.champ, hole.tees.mens, hole.tees.womens, hole.green].map(p => [p.lng, p.lat]);
  const whenReady = fn => { if (readyRef.current && mapRef.current) fn(mapRef.current); else queueRef.current.push(fn); };
  // Hole view at the chosen angle. GROUND is the fly-through's starting spot: about 30 ft up
  // behind the tee, looking down the fairway.
  const frameHole = map => {
    const pitch = pitchRef.current;
    const teeCam = pitch > 75 ? ctlRef.current.teeCam?.() : null;
    // Our own camera paths set exact heights; the map's ground-snapping would make them bob
    map.setCenterClampedToGround?.(!teeCam);
    if (teeCam) { map.jumpTo(teeCam); return teeCam; }
    return fitTilted(map, holePts, bearing, Math.min(pitch, 75), padRef.current);
  };
  const fit = () => whenReady(map => { setLooking(false); ctlRef.current.forgetWalk?.(); frameHole(map); });

  useEffect(() => {
    const map = new maplibregl.Map({
      container: boxRef.current,
      style: buildStyle(course),
      center: [hole.green.lng, hole.green.lat], zoom: 17, bearing, pitch: pitchRef.current, maxPitch: 89,
      attributionControl: false,
      dragRotate: false, pitchWithRotate: false, touchPitch: true, keyboard: false,
      // GFX LOW is the memory-safe mode (phones start on it; Safari kills the page when it runs out of memory):
      // no multisampling, a smaller drawing buffer and a small tile cache
      canvasContextAttributes: { antialias: !lowGfx },
      fadeDuration: 0,
      maxTileCacheSize: lowGfx ? 16 : 48,
      pixelRatio: Math.min(window.devicePixelRatio || 1, lowGfx ? 1.5 : 2),   // 3x phone screens: same look, far less GPU work
    });
    map.addControl(new maplibregl.AttributionControl({ compact: true, customAttribution: "© OpenStreetMap contributors · traced from Esri imagery" }), "bottom-left");
    map.once("idle", () => map.getContainer().querySelector(".maplibregl-ctrl-attrib")?.classList.remove("maplibregl-compact-show"));
    mapRef.current = map;
    const markerSet = markersRef.current;
    let flyTimer = null, raf = 0, flying = false, skippedAt = 0, flagMarker = null;
    // Keep the map hidden while it loads, so a new hole never flashes an in-between overhead view: it
    // appears already at the fly-through's first frame (or at the hole view when there's no fly-through)
    const shown = map.getCanvasContainer();
    shown.style.opacity = "0";
    let revealed = false;
    const reveal = () => {
      if (revealed) return;
      revealed = true;
      clearTimeout(revealTimer);
      setLoad(l => ({ ...l, p: 1, done: true }));
      shown.style.transition = "opacity 0.35s ease-out";
      shown.style.opacity = "1";
    };
    const revealTimer = setTimeout(reveal, 6000);    // never leave it hidden
    // Loading progress for the loading page: style → scene → map tiles
    let tilesWanted = 0, tilesGot = 0, base = 0.12, lastSet = 0;
    const bump = (p, label, force) => {
      if (revealed) return;
      const now = performance.now();
      if (!force && now - lastSet < 90) return;
      lastSet = now;
      setLoad(l => (l.done ? l : { ...l, p: Math.max(l.p, p), label: label ?? l.label }));
    };
    const tileProgress = () => base + (0.97 - base) * (tilesWanted ? tilesGot / tilesWanted : 0);
    map.on("dataloading", e => { if (e.tile) { tilesWanted++; bump(tileProgress()); } });
    map.on("data", e => { if (e.tile && e.dataType === "source") { tilesGot = Math.min(tilesWanted, tilesGot + 1); bump(tileProgress()); } });
    map.on("error", e => { if (e.tile) { tilesGot = Math.min(tilesWanted, tilesGot + 1); bump(tileProgress()); } });
    map.once("styledata", () => { base = 0.3; bump(0.3, "Laying out the hole…", true); });
    const placeMarkers = new Set();   // facility icons: only shown nearby in low views
    // Keep the map redrawing while the 3D flag is close enough to see it wave
    let waveRaf = 0;
    const wavePin = on => {
      if (on && !waveRaf) { const tick = () => { map.triggerRepaint(); waveRaf = requestAnimationFrame(tick); }; waveRaf = requestAnimationFrame(tick); }
      if (!on && waveRaf) { cancelAnimationFrame(waveRaf); waveRaf = 0; }
    };

    // Whole-hole camera for the current layout and angle, worked out without visibly moving the map
    const overviewCam = () => {
      const cur = { center: map.getCenter(), zoom: map.getZoom(), pitch: map.getPitch(), bearing: map.getBearing() };
      const cam = frameHole(map);
      map.jumpTo(cur);
      return cam;
    };

    // The fly-through: a camera about 30 ft up walking the fairway centerline from behind the
    // tee. It follows the fairway until no tree blocks the flag (e.g. round a dogleg), then turns
    // smoothly onto the pin, keeps it centered and glides in, dropping to near ground level.
    // u runs 0 (tee) → 1 (at the green).
    const len = haversineYards(t.lat, t.lng, hole.green.lat, hole.green.lng);
    const { ground } = terrainOf(course, !lowGfx);
    const spine = course.features.filter(f => f.properties.kind === "spine" && f.properties.hole === hole.number)
      .flatMap(f => f.geometry.coordinates.map(([lng, lat]) => ({ lng, lat })));
    // start from the farthest-back tee so the flight passes over every tee box
    const backTee = [hole.tees.champ, hole.tees.mens, hole.tees.womens].filter(p => p && isFinite(p.lat))
      .reduce((a, b) => haversineYards(b.lat, b.lng, hole.green.lat, hole.green.lng) > haversineYards(a.lat, a.lng, hole.green.lat, hole.green.lng) ? b : a);
    const path = walkPath(backTee, hole.green, spine);
    const pin = hole.green, pinAlt = ground(pin.lng, pin.lat) + 1.3;
    // Start well behind the back tee at a low "ground angle" height, end just short of the green
    const s0 = -130, s1 = Math.max(path.total - 14, path.total * 0.6);
    const eyeAt = s => 15 - 5 * smoothstep(s0, 0, s) - 7 * smoothstep(s1 - 120, s1, s);
    const kx = Math.cos(t.lat * Math.PI / 180);
    const xy = (lng, lat) => [(lng - t.lng) * M * kx, (lat - t.lat) * M];
    const toLL = ([x, y]) => ({ lng: t.lng + x / (M * kx), lat: t.lat + y / M });
    const allTrees = course.features.filter(f => f.properties.kind === "tree").map(f => {
      const [lng, lat] = f.geometry.coordinates, q = f.properties;
      return { p: xy(lng, lat), palm: q.type === "palm", r: q.r, h: q.h, g: ground(lng, lat) };
    });

    // Dogleg: where the fairway bends farthest from the straight tee-to-pin line
    let sCorner = null, maxDev = 0;
    {
      const G = xy(pin.lng, pin.lat), B = xy(backTee.lng, backTee.lat), L = Math.hypot(G[0] - B[0], G[1] - B[1]) || 1;
      for (let s = 0; s <= path.total; s += 3) {
        const P = xy(path.at(s).lng, path.at(s).lat);
        const dev = Math.abs(((G[0] - B[0]) * (P[1] - B[1]) - (G[1] - B[1]) * (P[0] - B[0])) / L);
        if (dev > maxDev) { maxDev = dev; sCorner = s; }
      }
      if (maxDev < 12) sCorner = null;           // effectively straight
    }

    // The camera's route: down the fairway to the turn (or the tee, on a straight hole), then ONE straight,
    // steady line to just short of the green. That line is angled so any tree standing near it (hole 1's
    // fairway palms) stays well off to the side the whole way, instead of the camera heading at it and
    // swerving late.
    const sTurn = sCorner ?? 0, Cll = path.at(sTurn), C = xy(Cll.lng, Cll.lat);
    const E0ll = path.at(s1), E0 = xy(E0ll.lng, E0ll.lat);
    let E = E0;
    {
      const L = Math.hypot(E0[0] - C[0], E0[1] - C[1]) || 1, dir = [(E0[0] - C[0]) / L, (E0[1] - C[1]) / L], right = [dir[1], -dir[0]];
      let lo = 0, hi = 0;                        // sideways shift of the end point: >= lo (trees left), <= hi (right)
      for (const tr of allTrees) {
        const rx = tr.p[0] - C[0], ry = tr.p[1] - C[1], f = (rx * dir[0] + ry * dir[1]) / L;
        if (f < 0.08 || f > 1.02) continue;
        if (tr.h < eyeAt(sTurn + f * (s1 - sTurn)) - 1.5) continue;     // low enough to fly over
        const side = rx * right[0] + ry * right[1], need = (tr.palm ? 4 : tr.r * 1.1) + 5.5;
        if (Math.abs(side) >= need) continue;
        if (side < 0) lo = Math.max(lo, (need + side) / f); else hi = Math.min(hi, (side - need) / f);
      }
      const shift = Math.max(-15, Math.min(15, lo > 0 && hi < 0 ? (lo + hi) / 2 : lo > 0 ? lo : hi));
      E = [E0[0] + right[0] * shift, E0[1] + right[1] * shift];
    }
    const lineAt = s => { const k = (s - sTurn) / ((s1 - sTurn) || 1); return [C[0] + (E[0] - C[0]) * k, C[1] + (E[1] - C[1]) * k]; };
    const route = s => {
      const b = smoothstep(sTurn - 40, sTurn + 40, s);                  // ease from the fairway onto the line
      if (b <= 0) return path.at(s);
      const P = path.at(s), A = xy(P.lng, P.lat), Lp = lineAt(s);
      return toLL([A[0] + (Lp[0] - A[0]) * b, A[1] + (Lp[1] - A[1]) * b]);
    };

    // Where does the flag come into clear view past the big trees (used on straight holes)
    const blockers = allTrees.filter(tr => !tr.palm).map(tr => ({ p: tr.p, r: tr.r * 0.85, top: tr.g + tr.h }));
    const pinXY = xy(pin.lng, pin.lat);
    let lastBlocked = -Infinity;
    for (let s = 0; s <= s1; s += 4) {
      const P = route(s), a = xy(P.lng, P.lat), camAlt = ground(P.lng, P.lat) + eyeAt(s);
      const dx = pinXY[0] - a[0], dy = pinXY[1] - a[1], L2 = dx * dx + dy * dy || 1;
      const hit = blockers.some(b => {
        const tt = ((b.p[0] - a[0]) * dx + (b.p[1] - a[1]) * dy) / L2;
        if (tt < 0.04 || tt > 0.96) return false;
        const d = Math.hypot(a[0] + dx * tt - b.p[0], a[1] + dy * tt - b.p[1]);
        return d < b.r && b.top > camAlt + (pinAlt - camAlt) * tt;
      });
      if (hit) lastBlocked = s;
    }
    const sClear = lastBlocked === -Infinity ? -1e9 : lastBlocked + 6;
    // Doglegs: look up the fairway to the bend, then turn onto the flag through the turn and hold it
    const panStart = sCorner == null ? sClear - 40 : sCorner - 80;
    const panEnd = Math.min(panStart + (sCorner == null ? 110 : 150), s1 - 10);
    const pinWeight = s => Math.max(1 - smoothstep(s0 + 30, s0 + 160, s), smoothstep(panStart, panEnd, s));
    const lookAhead = s => {
      if (sCorner != null && s < sCorner - 100) return route(sCorner);       // up the fairway to the bend
      let ax = 0, ay = 0;
      for (const d of [50, 75, 100, 125]) { const q = route(Math.min(s + d, path.total)); ax += q.lng / 4; ay += q.lat / 4; }
      if (sCorner != null && s < sCorner) {                                  // ease from the bend to the look-ahead
        const c = route(sCorner), f = smoothstep(sCorner - 100, sCorner, s);
        return { lng: c.lng + (ax - c.lng) * f, lat: c.lat + (ay - c.lat) * f };
      }
      return { lng: ax, lat: ay };
    };

    // Pre-compute the whole flight, then smooth heading, tilt, position and height so the camera
    // pans slowly and never jerks or bobs; flyCam(u) just interpolates this smoothed track.
    const NS = 480, flight = [];
    for (let i = 0; i < NS; i++) {
      const s = s0 + (s1 - s0) * i / (NS - 1), P = route(s), w = pinWeight(s);
      const A = lookAhead(s), ax = A.lng, ay = A.lat;
      const T = { lng: ax + (pin.lng - ax) * w, lat: ay + (pin.lat - ay) * w };
      const tAlt = ground(ax, ay) + (pinAlt - ground(ax, ay)) * w;
      const g = ground(P.lng, P.lat), alt = g + eyeAt(s);
      const dH = Math.max(5, haversineYards(P.lat, P.lng, T.lat, T.lng) / 1.09361);
      flight.push({ s, lng: P.lng, lat: P.lat, g, eye: eyeAt(s), T, tAlt, yaw: bearingOf(P, T), dip: Math.atan2(alt - tAlt, dH) });
    }
    for (let i = 1; i < NS; i++) {                    // unwrap heading so smoothing never spins the long way
      let d = flight[i].yaw - flight[i - 1].yaw;
      while (d > 180) d -= 360;
      while (d < -180) d += 360;
      flight[i].yaw = flight[i - 1].yaw + d;
    }
    const smooth = (key, sigma) => {
      const k = [], r = Math.ceil(sigma * 3);
      for (let j = -r; j <= r; j++) k.push(Math.exp(-(j * j) / (2 * sigma * sigma)));
      const vals = flight.map(p => p[key]);
      flight.forEach((p, i) => {
        let a = 0, wsum = 0;
        for (let j = -r; j <= r; j++) { const v = vals[Math.max(0, Math.min(NS - 1, i + j))]; a += v * k[j + r]; wsum += k[j + r]; }
        p[key] = a / wsum;
      });
    };
    smooth("lng", 10); smooth("lat", 10); smooth("g", 34); smooth("yaw", 42); smooth("dip", 34);
    // Once the camera has turned onto the flag (and over the last stretch), aim exactly at it from where
    // the camera really is, so the flag stays centered instead of drifting behind the smoothed heading
    flight.forEach(p => {
      const e = Math.max(smoothstep(panEnd, panEnd + 40, p.s), smoothstep(s1 - 50, s1 - 5, p.s));
      if (e <= 0) return;
      let yawE = bearingOf(p, p.T);
      while (yawE - p.yaw > 180) yawE -= 360;
      while (yawE - p.yaw < -180) yawE += 360;
      const dH = Math.max(5, haversineYards(p.lat, p.lng, p.T.lat, p.T.lng) / 1.09361);
      const dipE = Math.atan2(p.g + p.eye - p.tAlt, dH);
      p.yaw += (yawE - p.yaw) * e; p.dip += (dipE - p.dip) * e;
    });
    const flyCam = u => {
      const f = Math.max(0, Math.min(1, u)) * (NS - 1), i = Math.min(NS - 2, Math.floor(f)), k = f - i;
      const L = (key) => flight[i][key] + (flight[i + 1][key] - flight[i][key]) * k;
      const P = { lng: L("lng"), lat: L("lat") }, alt = L("g") + L("eye"), yaw = L("yaw"), dip = L("dip");
      const T = destPoint(P.lat, P.lng, yaw, 90 * 1.09361);
      return map.calculateCameraOptionsFromTo(new maplibregl.LngLat(P.lng, P.lat), alt, new maplibregl.LngLat(T.lng, T.lat), alt - 90 * Math.tan(dip));
    };
    const camAt = (s, eye, w) => {
      const P = path.at(s);
      let ax = 0, ay = 0;
      for (const d of [40, 60, 80, 100]) { const q = path.at(Math.min(s + d, path.total)); ax += q.lng / 4; ay += q.lat / 4; }
      const tLng = ax + (pin.lng - ax) * w, tLat = ay + (pin.lat - ay) * w;
      const tAlt = ground(ax, ay) + (pinAlt - ground(ax, ay)) * w;
      return map.calculateCameraOptionsFromTo(new maplibregl.LngLat(P.lng, P.lat), ground(P.lng, P.lat) + eye, new maplibregl.LngLat(tLng, tLat), tAlt);
    };
    const setThumb = u => { if (thumbRef.current) thumbRef.current.style.bottom = `calc(${(u * 100).toFixed(1)}% - 11px)`; };

    const flyUI = on => {
      setFlyingUI(on);
      onFlyRef.current?.(on);
      if (!on && dontShowRef.current) { setOption("autoFly", false); setDontShowFly(false); dontShowRef.current = false; }
    };
    const stopFly = (toOverview) => {
      if (!flying) return;
      flying = false;
      flyUI(false);
      skippedAt = Date.now();
      clearTimeout(flyTimer);
      cancelAnimationFrame(raf);
      map.stop();
      if (toOverview) frameHole(map);
      reveal();
    };
    const runFly = () => {
      walk = null;
      clearTimeout(flyTimer); cancelAnimationFrame(raf); map.stop();
      setLooking(false);
      flying = true;
      flyUI(true);
      map.setCenterClampedToGround?.(false);
      map.jumpTo(flyCam(0)); setThumb(0);
      // start once the opening view has loaded (or after 1.5 s), so tile loading doesn't stutter the flight
      let begun = false;
      const begin = () => { if (begun) return; begun = true; clearTimeout(flyTimer); reveal(); go(); };
      map.once("idle", () => { flyTimer = setTimeout(begin, 250); });
      flyTimer = setTimeout(begin, 1500);
      const go = () => {
        if (!flying) return;
        const dur = Math.max(7000, Math.min(18000, (s1 - s0) / 36 * 1000)), t0 = performance.now();
        const step = now => {
          if (!flying) return;
          const x = Math.min(1, (now - t0) / dur), u = 0.5 - 0.5 * Math.cos(Math.PI * x);
          map.jumpTo(flyCam(u)); setThumb(u);
          if (x < 1) { raf = requestAnimationFrame(step); return; }
          flyTimer = setTimeout(() => {      // a beat on the flag, then the whole hole
            if (!flying) return;
            const cam = overviewCam();
            map.setCenterClampedToGround?.(true);
            if (cam) map.easeTo({ ...cam, duration: 2400 });
            map.once("moveend", () => { if (flying) { flying = false; flyUI(false); } });
          }, 700);
        };
        raf = requestAnimationFrame(step);
      };
    };

    // Look from a spot: standing at that spot at eye level, looking at the green
    const lookFrom = pt => {
      stopFly(false);
      walk = null;
      clearMeasure();                         // the distance label goes too: only the view and Close view stay
      map.setCenterClampedToGround?.(false);
      const cam = map.calculateCameraOptionsFromTo(new maplibregl.LngLat(pt.lng, pt.lat), ground(pt.lng, pt.lat) + STAND_EYE,
        new maplibregl.LngLat(hole.green.lng, hole.green.lat), pinAlt);
      map.easeTo({ ...cam, duration: 1800 });
      setLooking(true);
    };
    const reset = () => {
      stopFly(false);
      walk = null;
      setLooking(false);
      const cam = overviewCam();
      if (cam) map.easeTo({ ...cam, duration: 700 });
    };
    // Arrow controls. In low views the camera walks: it keeps its own position, height above
    // the ground, heading and tilt (never re-read from the map, so steps can't run away).
    // In higher views the map slides, rotates, zooms and tilts instead.
    let moveRaf = 0, moving = false, walk = null;
    const [bw, bs, be, bn] = course.terrain?.bounds || [-180, -85, 180, 85];
    const walkFromMap = () => {
      const tr = map.transform, C = tr.getCameraLngLat?.(), A = tr.getCameraAltitude?.();
      if (!C || A == null) return null;
      return { lng: C.lng, lat: C.lat, above: Math.max(1.5, Math.min(80, A - ground(C.lng, C.lat))),
        brg: map.getBearing(), pitch: Math.max(40, Math.min(86, map.getPitch())) };
    };
    const camHeight = () => {
      const tr = map.transform, C = tr.getCameraLngLat?.(), A = tr.getCameraAltitude?.();
      return C && A != null ? A - ground(C.lng, C.lat) : Infinity;
    };
    const walkCam = w => {
      // The look-at point stays within 300 m: looking at the horizon from high up would otherwise put
      // the map's center a kilometer or more away, and a pinch/wheel zoom about that far point then
      // threw the camera kilometers off the course (the blank "city view")
      const d = Math.max(4, Math.min(300, w.above * Math.tan(w.pitch * Math.PI / 180)));
      const T = destPoint(w.lat, w.lng, w.brg, d * 1.09361);
      return map.calculateCameraOptionsFromTo(new maplibregl.LngLat(w.lng, w.lat), ground(w.lng, w.lat) + w.above,
        new maplibregl.LngLat(T.lng, T.lat), ground(T.lng, T.lat));
    };
    // A finger (or wheel) moved the map: hand the camera back to the map's normal ground-following,
    // or pinch-zoom can stall after the fly-through, walking or "View" left it at a custom height
    map.on("movestart", e => { if (e.originalEvent) { walk = null; map.setCenterClampedToGround?.(true); } });
    let userZooming = false;
    const handBack = e => { if (!e.touches || e.touches.length >= 2) { walk = null; userZooming = true; map.setCenterClampedToGround?.(true); } };
    map.on("moveend", () => { userZooming = false; });
    map.getCanvasContainer().addEventListener("touchstart", handBack, { passive: true });
    map.getCanvasContainer().addEventListener("wheel", handBack, { passive: true });
    // Zooming out from a near-ground view also tilts the view down a little (like Google Earth) so the
    // course opens up. It is applied once the fingers lift: changing the camera mid-pinch would cancel
    // the pinch (that was why pinch-to-zoom-out got stuck on phones).
    let zoomStartZ = null;
    map.on("zoomstart", e => { if (e.originalEvent || userZooming) zoomStartZ = map.getZoom(); });
    map.on("zoomend", () => {
      if (zoomStartZ == null) return;
      const out = zoomStartZ - map.getZoom();
      zoomStartZ = null;
      if (out > 0.3 && map.getPitch() > 65) map.easeTo({ pitch: Math.max(58, map.getPitch() - out * 10), duration: 500 });
    });
    // Safety net: if the view ever ends up far off the course or zoomed out to town level, bring it
    // back to the hole instead of leaving a blank plain
    const mid = holePts.reduce((a, p) => [a[0] + p[0] / holePts.length, a[1] + p[1] / holePts.length], [0, 0]);
    let rescuing = false;
    map.on("moveend", () => {
      if (flying || rescuing || moving) return;
      const c = map.getCenter(), far = haversineYards(c.lat, c.lng, mid[1], mid[0]) / 1.09361 > 2000;
      if (far || map.getZoom() < 14.5) {
        rescuing = true;
        walk = null;
        reset();
        map.once("moveend", () => { rescuing = false; });
      }
    });
    const stepView = (dt, { f, t: turn, h, p }) => {
      // Walk only when the camera really is low; tilting the high overview past 55° used to drop the
      // camera straight from ~300 m to 80 m
      if (walk || (map.getPitch() >= 55 && camHeight() <= 80)) {
        if (!walk) walk = walkFromMap();
        if (!walk) return;
        walk.brg += turn * 45 * dt;
        walk.above = Math.max(1.5, Math.min(80, walk.above * Math.exp(h * 0.9 * dt)));
        walk.pitch = Math.max(40, Math.min(86, walk.pitch + p * 22 * dt));
        if (f) {
          const speed = Math.min(30, 5 + walk.above * 0.7);          // ~6 m/s standing, faster when higher
          const q = destPoint(walk.lat, walk.lng, walk.brg, f * speed * dt * 1.09361);
          walk.lng = Math.max(bw, Math.min(be, q.lng));
          walk.lat = Math.max(bs, Math.min(bn, q.lat));
        }
        map.setCenterClampedToGround?.(false);
        map.jumpTo(walkCam(walk));
      } else {
        // high views tilt up only to 72° (steeper from up high just aims at the horizon, kilometers off)
        const ctr = map.getCenter(), brg = map.getBearing() + turn * 45 * dt, p0 = map.getPitch();
        const pitch = p > 0 ? Math.max(p0, Math.min(72, p0 + p * 22 * dt)) : Math.max(0, p0 + p * 22 * dt);
        const mpp = 40075016.7 * Math.cos(ctr.lat * Math.PI / 180) / (512 * 2 ** map.getZoom());
        const c2 = f ? destPoint(ctr.lat, ctr.lng, brg, f * 320 * mpp * dt * 1.09361) : ctr;
        map.jumpTo({ center: [c2.lng, c2.lat], bearing: brg, zoom: map.getZoom() - h * 0.9 * dt,
          pitch });
      }
    };
    const startMove = () => {
      if (moving || !readyRef.current) return;
      moving = true;
      stopFly(false);
      let last = performance.now();
      const tick = now => {
        const m = moveRef.current;
        if (!m.f && !m.t && !m.h && !m.p) { moving = false; return; }
        const dt = Math.min(0.05, (now - last) / 1000);
        last = now;
        stepView(dt, m);
        moveRaf = requestAnimationFrame(tick);
      };
      moveRaf = requestAnimationFrame(tick);
    };
    const forgetWalk = () => { walk = null; };

    ctlRef.current = {
      move: startMove,
      forgetWalk,
      replay: () => { if (readyRef.current) runFly(); },
      slide: u => { if (!readyRef.current) return; stopFly(false); walk = null; setLooking(false); map.setCenterClampedToGround?.(false); map.jumpTo(flyCam(u)); setThumb(u); },
      reset,
      stopFly,
      teeCam: () => camAt(-12, FLY_EYE, 0),
    };

    // Compass needle shows how far the view is turned from tee-to-green
    const onTurn = () => {
      const off = ((bearing - map.getBearing() + 540) % 360) - 180;
      if (needleRef.current) needleRef.current.style.transform = `rotate(${off.toFixed(1)}deg)`;
    };
    map.on("rotate", onTurn);

    // In low views, hide markers that are behind the camera (or right under it); the map
    // would otherwise draw them mirrored up into the sky
    const hideBehind = () => {
      const cam = map.getPitch() > 30 ? map.transform.getCameraLngLat?.() : null;
      const brg = map.getBearing();
      markersRef.current.forEach(m => {
        if (!m.getElement().isConnected) { markersRef.current.delete(m); return; }
        let hide = false;
        if (cam) {
          const ll = m.getLngLat(), dist = haversineYards(cam.lat, cam.lng, ll.lat, ll.lng);
          const off = Math.abs(((bearingOf(cam, ll) - brg + 540) % 360) - 180);
          hide = off > 80 || dist < 4 || (placeMarkers.has(m) && map.getPitch() >= 58 && dist > 150);
        }
        m.getElement().style.visibility = hide ? "hidden" : "";
      });
    };
    map.on("move", hideBehind);

    // Hole numbers over every green: visible when zoomed out to look across the course, faded away
    // once zoomed in on a hole or down in a low view, so they never clutter the hole being played
    // (they start to appear a little wider than this hole's own overview, whatever the screen size)
    const holeBadges = [];
    let badgeZoom = BADGE_ZOOM, outlineOpacity = 0;
    const fadeBadges = () => {
      const o = map.getPitch() >= 78 ? 0 : Math.max(0, Math.min(1, (badgeZoom - map.getZoom()) / 0.4));
      holeBadges.forEach(b => { b.style.opacity = o; });
      const lo = Math.round(o * 18) / 20;      // outline opacity, at most 0.9, in steps so it isn't reset on every frame
      if (lo !== outlineOpacity && map.getLayer("hole-outline")) { outlineOpacity = lo; map.setPaintProperty("hole-outline", "line-opacity", lo); }
    };
    map.on("move", fadeBadges);

    map.on("load", () => {
      base = Math.max(base, 0.5);
      bump(0.5, "Planting the trees…", true);
      // Static hole furniture
      map.getSource("guide").setData({ type: "Feature", geometry: { type: "LineString", coordinates: [[t.lng, t.lat], [hole.green.lng, hole.green.lat]] } });
      const back = bearingOf(hole.green, t);
      const arcs = [100, 150, 200].filter(y => y <= len + 15);
      map.getSource("arcs").setData({ type: "FeatureCollection", features: arcs.map(y => ({ type: "Feature", properties: {},
        geometry: { type: "LineString", coordinates: Array.from({ length: 73 }, (_, i) => { const p = destPoint(hole.green.lat, hole.green.lng, i * 5, y); return [p.lng, p.lat]; }) } })) });
      arcs.forEach(y => {
        const p = destPoint(hole.green.lat, hole.green.lng, back, y);
        track(new maplibregl.Marker({ element: el(`<div style="color:#fff6d8;font:800 11px Inter,sans-serif;text-shadow:0 1px 3px rgba(0,0,0,0.9)">${y}</div>`), opacityWhenCovered: "1" }).setLngLat([p.lng, p.lat]).addTo(map));
      });
      COURSE_PLACES.forEach(p => placeMarkers.add(track(new maplibregl.Marker({ element: el(placeBadgeHtml(p)), anchor: "top-left" }).setLngLat([p.lng, p.lat]).addTo(map))));
      // every hole's green (this hole's data holds only its own area, so the centres come in a separate list)
      (course.badges || []).forEach(({ n, c }) => {
        const node = el(holeBadgeHtml(n, n === hole.number));
        holeBadges.push(node.firstChild);
        // the current hole's badge sits below its flag, the others are centred on their greens
        track(new maplibregl.Marker({ element: node, opacityWhenCovered: "1", ...(n === hole.number ? { anchor: "top", offset: [0, 4] } : {}) }).setLngLat(c).addTo(map));
      });
      badgeZoom = Math.min(BADGE_ZOOM, (overviewCam()?.zoom ?? BADGE_ZOOM) - 0.3);
      fadeBadges();
      [["champ", "#3b82f6"], ["mens", "#f8f8f6", "#334155"], ["womens", "#ef4444"]].forEach(([k, c, ring]) =>
        track(new maplibregl.Marker({ element: el(dotHtml(c, ring)), opacityWhenCovered: "1" }).setLngLat([hole.tees[k].lng, hole.tees[k].lat]).addTo(map)));
      flagMarker = track(new maplibregl.Marker({ element: el(flagHtml(hole.number)), anchor: "bottom-left", offset: [-1, 0], opacityWhenCovered: "1" }).setLngLat([hole.green.lng, hole.green.lat]).addTo(map));

      // Realistic look: textured turf and sand, and the three.js trees and houses in place of
      // the simple block ones (which stay as a fallback if the 3D layer can't start)
      try {
        // GFX LOW: quarter-size patterns over the same ground area (see GROUND_TEXTURES), and no close-up overlay tiles
        // Measured 2026-11-26, hole 1, GFX LOW, desktop: JS heap 737 MB at k = 1, 168 MB at k = 0.25.
        let touch = false; try { touch = window.matchMedia("(pointer: coarse)").matches; } catch { /* old browser */ }
        // 2026-11-28: with one hole loaded at a time and holes no longer piling up in memory, GFX LOW went from 0.25 to 0.375
        // (2.25x the texels). Measured on hole 1, GFX LOW, all of headless Chrome: 1.66 GB at 0.25, 1.84 GB at 0.5.
        // k must keep the pattern sizes whole numbers (512 k and 256 k): 0.25, 0.375, 0.5, 0.75, 1. Anything else (0.35 was
        // tried) smears every pattern into stripes.
        let texK = lowGfx ? 0.375 : touch ? 0.5 : 1;
        try { const o = parseFloat(localStorage.getItem("mgg_texk")); if (o > 0 && o <= 1 && Number.isInteger(256 * o)) texK = o; } catch { /* private mode */ }
        Object.entries(GROUND_TEXTURES).forEach(([id, make]) => {
          if (map.hasImage(id)) return;
          if (lowGfx && (id === "tex-rough-tufts" || id === "tex-fine-blades")) return;
          const k = GROUND_PIXEL_RATIO[id] === 4 ? texK : 1;   // the ratio-4 patterns are the ones whose makers take k
          map.addImage(id, make(k), { pixelRatio: (GROUND_PIXEL_RATIO[id] || 2) * k });
        });
        [["course", "tex-rough"], ["lawn", "tex-rough"], ["fairway", "tex-fairway"], ["stripe", "tex-stripe"], ["collar", "tex-collar"], ["fringe", "tex-fringe"],
         ["green", "tex-green"], ["tee", "tex-tee"], ["bunker", "tex-sand"]].forEach(([layer, img]) => map.setPaintProperty(layer, "fill-pattern", img));
      } catch { /* plain colors remain */ }
      // The close-up overlays below (tufts, fine blades, colour drift, green cut) each add a layer the map has to
      // drape again over every terrain tile; GFX LOW leaves them out to save memory
      if (!lowGfx) try {
        // Coarse grass clumps over the rough, only when the camera is close (they fade in between zoom 19.3
        // and 20.5; further out the pattern would be metres across). Not on the lawns: those are mown.
        if (!map.getLayer("rough-tufts")) map.addLayer({ id: "rough-tufts", type: "fill", source: "ground", filter: ["==", ["get", "kind"], "course"], minzoom: 19.3,
          paint: { "fill-pattern": "tex-rough-tufts", "fill-opacity": ["interpolate", ["linear"], ["zoom"], 19.3, 0, 20.5, 1] } }, "lawn");
      } catch { /* fine rough remains */ }
      if (!lowGfx) try {
        // A short, fine nap of blades over the mown grass, only when the camera is very close (fades in
        // between zoom 20 and 21). One layer over the fairway (under the collar) and one over the collar,
        // which holds the fringe and green, and the tees, lighter there: those are cut tighter.
        const fine = (id, kinds, before, op) => { if (!map.getLayer(id)) map.addLayer({ id, type: "fill", source: "ground", filter: ["in", ["get", "kind"], ["literal", kinds]], minzoom: 20,
          paint: { "fill-pattern": "tex-fine-blades", "fill-opacity": ["interpolate", ["linear"], ["zoom"], 20, 0, 21, op] } }, before); };
        fine("fine-fairway", ["fairway"], "fairway-edge", 1);
        fine("fine-green", ["collar", "tee"], "paved", 0.6);
      } catch { /* smooth turf remains */ }
      // From here on: single pictures pinned to the ground. Each costs one texture, not one per map tile like the
      // patterns above, so GFX LOW gets them too (at half the resolution).
      try {
        // Broad, soft light and dark patches over the rough and lawns, so the small repeating turf tile no longer
        // reads as one flat green (sits under water, roads and fairways)
        const dr = !map.getSource("turf-drift") && turfDrift(course.features);
        if (dr) {
          map.addSource("turf-drift", { type: "image", url: dr.url, coordinates: dr.coordinates });
          map.addLayer({ id: "turf-drift", type: "raster", source: "turf-drift", paint: { "raster-fade-duration": 0, "raster-resampling": "linear" } }, "water-bank");
        }
      } catch { /* flat turf remains */ }
      try {
        // First cut: a band of half-height grass about 2 m wide outside every fairway, fading into the rough.
        // A line twice that wide centred on the fairway's edge; the fairway fill above covers its inner half.
        // Widths double per zoom level so the band keeps its size on the ground (0.13 m per pixel at zoom 19).
        // Under the water, roads and paths so it never paints over them. No pattern, so no tile-atlas memory.
        if (!map.getLayer("first-cut")) map.addLayer({ id: "first-cut", type: "line", source: "ground", filter: ["==", ["get", "kind"], "fairway"], layout: { "line-join": "round" },
          paint: { "line-color": "#68b54c", "line-opacity": 0.5, "line-width": ["interpolate", ["exponential", 2], ["zoom"], 15, 2.1, 19, 34, 21, 136], "line-blur": ["interpolate", ["exponential", 2], ["zoom"], 15, 0.5, 19, 8, 21, 32] } }, "water-bank");
      } catch { /* hard fairway edge remains */ }
      // This hole's own fairway, green and tee boxes (groundDetail.js): patches, mower passes, a cut at this hole's own
      // angle, divots where shots are played from, the green's mowing pattern, old cup plugs, worn tee strips
      const pinned = (id, pic, before, opacity) => {
        if (!pic || map.getSource(id)) return;
        map.addSource(id, { type: "image", url: pic.url, coordinates: pic.coordinates });
        map.addLayer({ id, type: "raster", source: id, paint: { "raster-fade-duration": 0, "raster-resampling": "linear", "raster-opacity": opacity } }, before);
      };
      const holeBrg = bearingOf(t, hole.green);
      try { pinned("fairway-detail", fairwayDetail(course.features, hole.number, holeBrg, t.yards || len, !!lowGfx), "collar", ["interpolate", ["linear"], ["zoom"], 14.5, 0.5, 16.5, 1]); } catch { /* plain fairway remains */ }
      try { pinned("green-cut", greenDetail(course.features, hole.number, holeBrg, !!lowGfx), "green-edge", ["interpolate", ["linear"], ["zoom"], 16.5, 0, 17.8, 1]); } catch { /* plain green remains */ }
      try { teeDetail(course.features, hole.number, holeBrg, !!lowGfx).forEach((pic, i) => pinned("tee-detail-" + i, pic, "tee-edge", ["interpolate", ["linear"], ["zoom"], 16.5, 0, 17.8, 1])); } catch { /* plain tees remain */ }
      try {
        // Flag icon follows the 3D flagstick's screen position; once the real flagstick is big
        // enough to see, the icon hides so there's only ever one flag
        const flagEl = el(flagHtml(hole.number));
        Object.assign(flagEl.style, { position: "absolute", left: "0", top: "0", pointerEvents: "none", zIndex: 2, display: "none" });
        map.getCanvasContainer().appendChild(flagEl);
        map.addLayer(createRealisticLayer(course, terrainOf(course, !lowGfx).E,
          { lng: hole.green.lng, lat: hole.green.lat, z: terrainOf(course, !lowGfx).ground(hole.green.lng, hole.green.lat), number: hole.number, ground: terrainOf(course, !lowGfx).ground },
          p => {
            wavePin(p && p.height >= 16);
            const show = p && p.height > 0 && p.height < 16;
            flagEl.style.display = show ? "block" : "none";
            if (show) flagEl.style.transform = `translate(${(p.x - 1).toFixed(1)}px, ${(p.y - 44).toFixed(1)}px)`;
          }, "real3d", !!lowGfx, [[t.lng, t.lat], [hole.green.lng, hole.green.lat]],
          // tee markers: each tee colour's pair faces the first stretch of the fairway line (the green on a straight hole)
          [["champ", 0x2563eb], ["mens", 0xf4f4f0], ["womens", 0xdc2626]].filter(([k]) => hole.tees[k] && isFinite(hole.tees[k].lat)).map(([k, color]) => {
            const p = hole.tees[k], toGreen = q => haversineYards(q.lat, q.lng, hole.green.lat, hole.green.lng);
            const ahead = spine.find(q => toGreen(q) < toGreen(p) - 60) || hole.green;
            return { lng: p.lng, lat: p.lat, z: terrainOf(course, !lowGfx).ground(p.lng, p.lat), color, aim: [ahead.lng, ahead.lat] };
          })));
        flagMarker?.remove();
        flagMarker = null;
        ["trees", "buildings"].forEach(id => map.setLayoutProperty(id, "visibility", "none"));
      } catch (err) {
        console.warn("3D trees unavailable, using simple shapes", err);
        if (map.getLayer("real3d")) map.removeLayer("real3d");
      }

      readyRef.current = true;
      base = Math.max(base, 0.65);
      bump(tileProgress(), "Getting the fly-through ready…", true);
      const final = frameHole(map);
      queueRef.current.splice(0).forEach(fn => fn(map));

      // One tee-to-green fly-over the first time each hole opens
      const still = window.matchMedia?.("(prefers-reduced-motion: reduce)").matches;
      if (final && !still && getOption("appMode") !== "simple" && flyDue(flyUser, hole.number)) {
        flyPlayed(flyUser, hole.number);
        runFly();
      } else reveal();
    });

    // A touch during the fly-over skips straight to the whole-hole view
    const canvasBox = map.getCanvasContainer();
    const skip = () => stopFly(true);
    canvasBox.addEventListener("pointerdown", skip, { passive: true });
    canvasBox.addEventListener("wheel", skip, { passive: true });

    // Ground-level look-around (like Google Maps / Street View): in low views a one-finger or mouse
    // drag turns the camera where it stands (sideways = turn, up/down = tilt) instead of sliding the
    // whole view. High overhead views keep the normal drag-to-pan. Two fingers still pinch-zoom.
    let look = null, lookedAt = 0;
    const lookMove = e => {
      if (!look || e.pointerId !== look.id) return;
      const dx = e.clientX - look.x0, dy = e.clientY - look.y0;
      if (!look.turning) {
        if (Math.hypot(dx, dy) < 5) return;
        look.turning = true;
        lpCancel();
        onMapMove?.();
      }
      const w = look.w;
      w.brg = look.brg0 - dx * look.kx;                                   // the scene follows the finger
      w.pitch = Math.max(40, Math.min(86, look.pitch0 + dy * look.ky));
      walk = w;
      map.setCenterClampedToGround?.(false);
      map.jumpTo(walkCam(w));
    };
    const lookEnd = () => {
      if (!look) return;
      window.removeEventListener("pointermove", lookMove);
      window.removeEventListener("pointerup", lookEnd);
      window.removeEventListener("pointercancel", lookEnd);
      if (look.panWas) map.dragPan.enable();
      const turned = look.turning;
      look = null;
      if (turned) { lookedAt = Date.now(); onMapMoveEnd?.(); }
    };
    const lookStart = e => {
      if (!e.isPrimary) { lookEnd(); return; }                  // a second finger: let the map pinch
      if (e.pointerType === "mouse" && e.button !== 0) return;
      if (!readyRef.current || flying || Date.now() - skippedAt < 400) return;
      if (!(walk || (map.getPitch() >= 55 && camHeight() <= 80))) return;
      const w = walk ? { ...walk } : walkFromMap();
      if (!w) return;
      const box = canvasBox.getBoundingClientRect();
      look = { id: e.pointerId, x0: e.clientX, y0: e.clientY, brg0: w.brg, pitch0: w.pitch, w, turning: false,
        kx: 100 / Math.max(300, box.width), ky: 60 / Math.max(300, box.height), panWas: map.dragPan.isEnabled() };
      map.dragPan.disable();
      window.addEventListener("pointermove", lookMove);
      window.addEventListener("pointerup", lookEnd);
      window.addEventListener("pointercancel", lookEnd);
    };
    canvasBox.addEventListener("pointerdown", lookStart);

    // Press-and-hold rangefinder (custom timer: iOS Safari never fires contextmenu)
    let lpTimer = null, lpStart = null, lastMeasure = 0;
    const clearMeasure = () => {
      measureMarkersRef.current.forEach(m => m.remove());
      measureMarkersRef.current = [];
      if (map.getSource("measure")) map.getSource("measure").setData(EMPTY);
    };
    const measureAt = (ll) => {
      lastMeasure = Date.now();
      clearMeasure();
      const pt = { lat: ll.lat, lng: ll.lng }, g = gpsRef.current;
      const onHole = g && haversineYards(g.lat, g.lng, hole.green.lat, hole.green.lng) <= len + 150;
      const origin = onHole ? g : t;
      const fromYds = Math.round(haversineYards(origin.lat, origin.lng, pt.lat, pt.lng));
      const pinYds = Math.round(haversineYards(pt.lat, pt.lng, hole.green.lat, hole.green.lng));
      const fmtD = y => (formatShort && y >= 1000 ? formatShort(y) : y);   // 1,000+ yds in miles
      // Wind-adjusted "plays like" for the shot from the pressed point to the pin (same rule as the 2D To Pin box)
      let plays = "";
      const w = windRef.current;
      if (pinYds > 30 && w?.speed) {
        const rel = ((w.dir - bearingOf(pt, hole.green)) + 540) % 360 - 180; // 0 = dead into the wind
        const headMph = Math.cos(rel * Math.PI / 180) * w.speed;
        const v = Math.round(pinYds + pinYds * (headMph >= 0 ? 0.010 : 0.005) * headMph);
        if (Math.abs(v - pinYds) >= 2) plays = ` <span style="color:#c8d8cc;font-weight:600">· plays <span style="color:#fbbf24">${fmtD(v)}</span></span>`;
      }
      map.getSource("measure").setData({ type: "FeatureCollection", features: [
        { type: "Feature", properties: { dash: false }, geometry: { type: "LineString", coordinates: [[origin.lng, origin.lat], [pt.lng, pt.lat]] } },
        { type: "Feature", properties: { dash: true }, geometry: { type: "LineString", coordinates: [[pt.lng, pt.lat], [hole.green.lng, hole.green.lat]] } },
      ] });
      const dot = el(dotHtml("#fbbf24"));
      const label = el(`<div style="display:flex;align-items:center;gap:7px;background:rgba(8,26,16,0.92);border:1px solid #fbbf24;color:#f0ead6;font:700 11px Inter,sans-serif;padding:3px 4px 3px 7px;border-radius:6px;white-space:nowrap;box-shadow:0 1px 4px rgba(0,0,0,0.6)"><span><span style="color:#fbbf24">${fmtD(fromYds)}</span> ${onHole ? "here" : "from tee"} · <span style="color:#4ade80">${fmtD(pinYds)}</span> to pin${plays}</span><button data-view type="button" style="font:800 11px Inter,sans-serif;color:#0b1a10;background:#c9a84c;border:0;border-radius:5px;padding:4px 8px;cursor:pointer">👁 View</button></div>`);
      dot.addEventListener("click", e => { e.stopPropagation(); lastMeasure = Date.now(); clearMeasure(); });
      label.addEventListener("click", e => {
        e.stopPropagation();
        lastMeasure = Date.now();
        if (e.target.closest("[data-view]")) lookFrom(pt); else clearMeasure();
      });
      measureMarkersRef.current = [
        // solid even when the terrain "covers" the point (MapLibre dims covered markers to 0.2)
        track(new maplibregl.Marker({ element: dot, opacityWhenCovered: "1" }).setLngLat([pt.lng, pt.lat]).addTo(map)),
        track(new maplibregl.Marker({ element: label, opacityWhenCovered: "1", ...labelPlacement(map.project([pt.lng, pt.lat]).x, map.getContainer().clientWidth) })
          .setLngLat([pt.lng, pt.lat]).addTo(map)),
      ];
      try { navigator.vibrate?.(12); } catch { /* ignore */ }
    };
    const lpCancel = () => { clearTimeout(lpTimer); lpTimer = null; };
    const onTouchStart = e => {
      if (e.touches.length !== 1) return lpCancel();
      const r = canvasBox.getBoundingClientRect(), tt = e.touches[0];
      lpStart = [tt.clientX - r.left, tt.clientY - r.top];
      lpCancel();
      lpTimer = setTimeout(() => { if (readyRef.current) measureAt(map.unproject(lpStart)); }, 550);
    };
    const onTouchMove = e => {
      if (!lpTimer || !lpStart) return;
      const r = canvasBox.getBoundingClientRect(), tt = e.touches[0];
      if (e.touches.length !== 1 || Math.hypot(tt.clientX - r.left - lpStart[0], tt.clientY - r.top - lpStart[1]) > 10) lpCancel();
    };
    canvasBox.addEventListener("touchstart", onTouchStart, { passive: true });
    canvasBox.addEventListener("touchmove", onTouchMove, { passive: true });
    canvasBox.addEventListener("touchend", lpCancel, { passive: true });
    canvasBox.addEventListener("touchcancel", lpCancel, { passive: true });
    map.on("contextmenu", e => { if (Date.now() - lastMeasure > 900) measureAt(e.lngLat); });

    if (onMapTap) map.on("click", () => { if (!lookingRef.current && Date.now() - lastMeasure > 700 && Date.now() - skippedAt > 700 && Date.now() - lookedAt > 400) onMapTap(); });
    if (onMapMove) map.on("movestart", e => { if (e.originalEvent) onMapMove(); });
    if (onMapMoveEnd) map.on("moveend", e => { if (e.originalEvent) onMapMoveEnd(); });

    const onResize = () => fit();
    window.addEventListener("resize", onResize);

    return () => {
      if (flying) onFlyRef.current?.(false);
      flying = false;
      setFlyingUI(false);
      clearTimeout(flyTimer);
      clearTimeout(revealTimer);
      cancelAnimationFrame(raf);
      cancelAnimationFrame(moveRaf);
      cancelAnimationFrame(waveRaf);
      lpCancel();
      lookEnd();
      window.removeEventListener("resize", onResize);
      readyRef.current = false;
      queueRef.current = [];
      ctlRef.current = {};
      gpsMarkerRef.current = null;
      shotMarkersRef.current = [];
      measureMarkersRef.current = [];
      markerSet.clear();
      // the 3D layer first: map.remove() does not tell a custom layer it is going, and a hole that is never
      // cleaned up stays in memory for the rest of the round (see onRemove in realScene.js)
      try { if (map.getLayer("real3d")) map.removeLayer("real3d"); } catch { /* ignore */ }
      try { map.remove(); } catch { /* ignore */ }
      mapRef.current = null;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [hole.number, tee, course]);

  // Re-fit when overlay sizes change or the recenter button is tapped
  useEffect(() => { fit(); /* eslint-disable-next-line react-hooks/exhaustive-deps */ },
    [pad.top, pad.bottom, pad.left, pad.right, recenterTick]);

  // Angle button: re-frame the whole hole at the chosen tilt (remembered per device)
  const firstAngle = useRef(true);
  useEffect(() => {
    pitchRef.current = ANGLES[angleIdx].pitch;
    try { localStorage.setItem("mgg_3d_angle", ANGLES[angleIdx].key); } catch { /* private mode */ }
    if (firstAngle.current) { firstAngle.current = false; return; }
    ctlRef.current.reset?.();
  }, [angleIdx]);

  // Approach mode: zoom to player → green inside 100 yards
  useEffect(() => {
    if (!gps) return;
    whenReady(map => {
      if (approachMode) fitTilted(map, [[gps.lng, gps.lat], [hole.green.lng, hole.green.lat]], bearing, pitchRef.current, padRef.current, 20);
      else frameHole(map);
    });
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [approachMode]);

  // GPS dot
  useEffect(() => {
    whenReady(map => {
      if (gpsMarkerRef.current) { gpsMarkerRef.current.remove(); gpsMarkerRef.current = null; }
      if (!gps) return;
      const node = el(`<div style="display:flex;align-items:center;gap:6px"><div style="width:16px;height:16px;border-radius:50%;background:#4ade80;border:2px solid #fff;box-shadow:0 0 0 4px rgba(74,222,128,0.3)"></div>${tagHtml("You", "#4ade80", "#4ade80")}</div>`);
      gpsMarkerRef.current = track(new maplibregl.Marker({ element: node, anchor: "left", offset: [-8, 0], opacityWhenCovered: "1" }).setLngLat([gps.lng, gps.lat]).addTo(map));
    });
   
  }, [gps, tee]);

  // Shot lines with distance labels
  useEffect(() => {
    whenReady(map => {
      shotMarkersRef.current.forEach(m => m.remove());
      shotMarkersRef.current = [];
      map.setPaintProperty("shots", "line-color", playerColor || "#4ade80");
      map.getSource("shots").setData({ type: "FeatureCollection", features: holeShots.map(s => ({ type: "Feature", properties: {},
        geometry: { type: "LineString", coordinates: [[s.from.lng, s.from.lat], [s.to.lng, s.to.lat]] } })) });
      holeShots.forEach(s => {
        const mid = [(s.from.lng + s.to.lng) / 2, (s.from.lat + s.to.lat) / 2];
        const label = formatShort ? formatShort(s.yards) : `${s.yards} yds`;
        shotMarkersRef.current.push(track(new maplibregl.Marker({ element: el(tagHtml(label, playerColor || "#4ade80", playerColor || "#4ade80")), opacityWhenCovered: "1" }).setLngLat(mid).addTo(map)));
      });
    });
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [holeShots, tee]);

  // Live rain radar (RainViewer), refreshed every 5 minutes while on
  useEffect(() => {
    let interval = null, dead = false;
    const remove = map => {
      if (map.getLayer("radar")) map.removeLayer("radar");
      if (map.getSource("radar")) map.removeSource("radar");
    };
    const refresh = () => whenReady(async map => {
      try {
        const r = await fetch("https://api.rainviewer.com/public/weather-maps.json").then(x => x.json());
        const frames = r?.radar?.past || [];
        const path = frames.length ? frames[frames.length - 1].path : null;
        if (dead || !path || mapRef.current !== map) return;
        remove(map);
        map.addSource("radar", { type: "raster", tileSize: 256, maxzoom: 7, tiles: [`https://tilecache.rainviewer.com${path}/256/{z}/{x}/{y}/2/1_1.png`] });
        map.addLayer({ id: "radar", type: "raster", source: "radar", paint: { "raster-opacity": 0.6 } }, "buildings");
      } catch { /* offline or API down */ }
    });
    if (radarOn) { refresh(); interval = setInterval(refresh, 5 * 60 * 1000); }
    else whenReady(remove);
    return () => { dead = true; if (interval) clearInterval(interval); };
   
  }, [radarOn, hole.number, tee]);

  // Arrow keys on a computer do the same as the on-screen arrows
  useEffect(() => {
    const keys = { ArrowUp: ["f", 1], ArrowDown: ["f", -1], ArrowLeft: ["t", -1], ArrowRight: ["t", 1] };
    const down = e => {
      const k = keys[e.key];
      if (!k || /input|textarea|select/i.test(e.target.tagName)) return;
      e.preventDefault();
      moveRef.current = { ...moveRef.current, [k[0]]: k[1] };
      ctlRef.current.move?.();
    };
    const up = e => { const k = keys[e.key]; if (k) moveRef.current = { ...moveRef.current, [k[0]]: 0 }; };
    keys.PageUp = ["h", 1]; keys.PageDown = ["h", -1];
    window.addEventListener("keydown", down);
    window.addEventListener("keyup", up);
    return () => { window.removeEventListener("keydown", down); window.removeEventListener("keyup", up); };
  }, []);
  // The iPhone's 3D controls up the left edge (Hole3DView.swift Hole3DControls): ANGLE, FLY and RESET in glass squares.
  // No arrow, height or tilt buttons: the map is moved with fingers (or the keyboard on a computer).
  const square = { width: 50, height: 46, borderRadius: 12, border: "0.75px solid rgba(255,255,255,0.22)", background: "rgba(0,0,0,0.4)",
    backdropFilter: "blur(18px) saturate(1.5)", WebkitBackdropFilter: "blur(18px) saturate(1.5)", boxShadow: "0 3px 8px rgba(0,0,0,0.25)",
    color: "#f0ead6", display: "flex", flexDirection: "column", alignItems: "center", justifyContent: "center", gap: 2, padding: 0,
    cursor: "pointer", userSelect: "none", WebkitUserSelect: "none", WebkitTapHighlightColor: "transparent" };
  const lbl = { font: "800 8px Inter, sans-serif", letterSpacing: "0.06em", textTransform: "uppercase" };
  const controls = flyingUI ? (
    <div style={{ position: "absolute", top: "calc(env(safe-area-inset-top) + 10px)", left: 0, right: 0, zIndex: 3000, display: "flex", flexDirection: "column", alignItems: "center", gap: 8, pointerEvents: "none" }}>
      <button type="button" onClick={() => { playTap("click"); ctlRef.current.stopFly?.(true); }} aria-label="Dismiss the flyby"
        style={{ pointerEvents: "auto", display: "flex", alignItems: "center", gap: 10, minHeight: 58, padding: "0 28px", borderRadius: 999, border: "1.5px solid #fff",
          background: "#d4af37", color: "#000", font: "800 20px Inter, sans-serif", boxShadow: "0 3px 8px rgba(0,0,0,0.4)", cursor: "pointer" }}>
        <svg width="18" height="18" viewBox="0 0 24 24" aria-hidden="true"><rect x="4" y="4" width="16" height="16" rx="3" fill="currentColor" /></svg>
        Tap to dismiss flyby
      </button>
      <button type="button" role="checkbox" aria-checked={dontShowFly} onClick={() => { playTap("click"); setDontShowFly(v => !v); }}
        aria-label="Don't show the fly-through again"
        style={{ pointerEvents: "auto", display: "flex", alignItems: "center", gap: 10, minHeight: 48, padding: "0 18px", borderRadius: 999, border: "none",
          background: "rgba(0,0,0,0.55)", color: "#fff", font: "700 17px Inter, sans-serif", cursor: "pointer" }}>
        <svg width="24" height="24" viewBox="0 0 24 24" aria-hidden="true">
          <rect x="3" y="3" width="18" height="18" rx="4" fill={dontShowFly ? "#d4af37" : "none"} stroke={dontShowFly ? "#d4af37" : "#fff"} strokeWidth="2" />
          {dontShowFly && <path d="M7.5 12.5l3 3 6-7" fill="none" stroke="#000" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" />}
        </svg>
        Don't show again
      </button>
    </div>
  ) : (
    <>
      {looking ? (
        <button type="button" onClick={() => { playTap("click"); ctlRef.current.reset?.(); }} aria-label="Close view"
          style={{ position: "absolute", top: "calc(env(safe-area-inset-top) + 14px)", left: "50%", transform: "translateX(-50%)", zIndex: 3000,
            display: "flex", alignItems: "center", gap: 8, minHeight: 50, padding: "0 24px", borderRadius: 999, border: "1.5px solid #fff",
            background: "#d4af37", color: "#000", font: "800 18px Inter, sans-serif", boxShadow: "0 3px 8px rgba(0,0,0,0.4)", cursor: "pointer", whiteSpace: "nowrap" }}>
          <svg width="16" height="16" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round"><path d="M6 6l12 12M18 6L6 18" /></svg>
          Close view
        </button>
      ) : (
      <div role="group" aria-label="3D view" style={{ position: "absolute", left: 10, bottom: pad.bottom - 12, zIndex: 1001, display: "flex", flexDirection: "column", gap: 8 }}>
        <button type="button" onClick={() => { playTap("click"); setAngleIdx(i => (i + 1) % ANGLES.length); }} style={square} aria-label={`Camera angle ${ANGLES[angleIdx].label}. Tap to change`}>
          <span style={{ ...lbl, color: "#c8d8cc" }}>Angle</span>
          <span style={{ font: `800 ${ANGLES[angleIdx].label.length > 4 ? 9 : 13}px Inter, sans-serif`, color: "#c9a84c" }}>{ANGLES[angleIdx].label}</span>
        </button>
        <button type="button" onClick={() => { playTap("click"); ctlRef.current.replay?.(); }} style={square} aria-label="Replay the fly-over">
          <svg width="14" height="14" viewBox="0 0 24 24" aria-hidden="true"><path d="M7 4.5v15c0 .8.9 1.3 1.6.8l11-7.5c.6-.4.6-1.2 0-1.6l-11-7.5C7.9 3.2 7 3.7 7 4.5z" fill="currentColor" /></svg>
          <span style={lbl}>Fly</span>
        </button>
        <button type="button" onClick={() => { playTap("click"); ctlRef.current.reset?.(); }} style={square} aria-label="Reset view">
          <svg width="15" height="15" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round"><path d="M4 12a8 8 0 1 0 2.4-5.7M4 4v4.5h4.5" /></svg>
          <span style={lbl}>Reset</span>
        </button>
      </div>
      )}
    </>
  );

  return (
    <div ref={rootRef} className="mgg3d" style={{ position: "absolute", inset: 0, "--dock": `${pad.bottom - 12}px` }}>
      <style>{`.mgg3d .maplibregl-ctrl-bottom-left{bottom:calc(var(--dock) + 92px);left:68px} .mgg3d .maplibregl-ctrl-attrib{font-size:10px;background:rgba(255,255,255,0.7)} .mgg3d .maplibregl-canvas{outline:none} .mgg-flag{animation:mggflag 1.6s ease-in-out infinite} @keyframes mggflag{0%,100%{transform:skewY(-4deg) scaleX(1)}50%{transform:skewY(5deg) scaleX(0.9)}} @media (prefers-reduced-motion: reduce){.mgg-flag{animation:none}}`}</style>
      <div ref={boxRef} style={{ position: "absolute", inset: 0, background: "#cdd6c1" }} />

      {overlayHost ? createPortal(controls, overlayHost) : controls}
      <HoleLoader hole={hole} tee={tee} progress={load.p} label={load.label} done={load.done} />
    </div>
  );
}
