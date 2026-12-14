// Reads the terrain tiles build.py writes (public/course3d/dem/<z>/<x>/<y>.png, terrarium-encoded heights) in Node,
// with no image library: the tiles are plain 8-bit RGB (or RGBA) PNGs, so zlib and the five PNG row filters are enough.
// Used by split.mjs at build time to cut fine height patches for each hole from the very tiles the map drapes.
import { readFileSync, existsSync } from "node:fs";
import { inflateSync } from "node:zlib";
import { join } from "node:path";

// One tile as heights in metres (Float32Array, row 0 = north), or null when the file is missing or not a plain PNG
export function readDemPng(file) {
  if (!existsSync(file)) return null;
  const b = readFileSync(file);
  if (b.readUInt32BE(0) !== 0x89504e47) return null;
  let w = 0, h = 0, ch = 0; const idat = [];
  for (let o = 8; o < b.length;) {
    const len = b.readUInt32BE(o), type = b.toString("latin1", o + 4, o + 8), data = b.subarray(o + 8, o + 8 + len);
    if (type === "IHDR") {
      w = data.readUInt32BE(0); h = data.readUInt32BE(4);
      const depth = data[8], colour = data[9], interlace = data[12];
      if (depth !== 8 || interlace !== 0 || (colour !== 2 && colour !== 6)) return null;
      ch = colour === 2 ? 3 : 4;
    } else if (type === "IDAT") idat.push(data);
    else if (type === "IEND") break;
    o += 12 + len;
  }
  if (!w || !idat.length) return null;
  const raw = inflateSync(Buffer.concat(idat)), row = w * ch, px = new Uint8Array(row * h);
  for (let y = 0; y < h; y++) {
    const f = raw[y * (row + 1)], src = y * (row + 1) + 1, dst = y * row;
    for (let i = 0; i < row; i++) {
      const a = i >= ch ? px[dst + i - ch] : 0, up = y ? px[dst + i - row] : 0, c = i >= ch && y ? px[dst + i - row - ch] : 0;
      let v = raw[src + i];
      if (f === 1) v += a;
      else if (f === 2) v += up;
      else if (f === 3) v += (a + up) >> 1;
      else if (f === 4) { const p = a + up - c, pa = Math.abs(p - a), pb = Math.abs(p - up), pc = Math.abs(p - c); v += pa <= pb && pa <= pc ? a : pb <= pc ? up : c; }
      px[dst + i] = v;
    }
  }
  const out = new Float32Array(w * h);
  for (let i = 0; i < w * h; i++) out[i] = px[i * ch] * 256 + px[i * ch + 1] + px[i * ch + 2] / 256 - 32768;
  out.size = w;
  return out;
}

// (z, x, y) => heights of that tile, read once
export function demReader(dir) {
  const cache = new Map();
  return (z, x, y) => {
    const k = `${z}/${x}/${y}`;
    if (!cache.has(k)) cache.set(k, readDemPng(join(dir, String(z), String(x), `${y}.png`)));
    return cache.get(k);
  };
}
