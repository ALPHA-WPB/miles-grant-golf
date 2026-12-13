// Unit checks for the anonymous usage map (2026-12-13). Run: `node worker/usage.test.js`
/* global process */
import { cleanPoints, cleanEvents, gridCells } from './usage.js';
let failed = 0, passed = 0;
const eq = (a, e, n) => { if (JSON.stringify(a) === JSON.stringify(e)) passed++; else { failed++; console.log(`FAIL ${n}\n  expected ${JSON.stringify(e)}\n  actual   ${JSON.stringify(a)}`); } };
eq(cleanPoints([{ lat: 27.1475123, lng: -80.1762987, hole: 7 }, { lat: 26.7, lng: -80.05 }, { lat: 'x' }]),
  [{ hole: 7, lat: 27.14751, lng: -80.1763 }], 'keeps on-course points only, rounded to ~1 m');
eq(cleanPoints('nope'), [], 'bad input');
eq(cleanPoints(Array(200).fill({ lat: 27.148, lng: -80.177 })).length, 120, 'capped at 120');
eq(cleanEvents(['tap_at_ball', { name: 'view_from_here', hole: 3 }, { name: 'DROP TABLE' }, { name: 'x', hole: 40 }]),
  [{ name: 'tap_at_ball', hole: null }, { name: 'view_from_here', hole: 3 }, { name: 'x', hole: null }], 'event names');
const cells = gridCells([{ lat: 27.148, lng: -80.177 }, { lat: 27.148001, lng: -80.177001 }, { lat: 27.149, lng: -80.177 }], 6);
eq(cells.map(c => c.count), [2, 1], 'nearby points share a cell, busiest first');
console.log(`${passed} passed, ${failed} failed`);
if (failed) process.exit(1);
