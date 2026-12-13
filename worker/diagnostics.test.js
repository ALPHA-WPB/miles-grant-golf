// Unit checks for per-user diagnostics (change list 5, 2026-12-13). Run: `node worker/diagnostics.test.js`
/* global process */
import { cleanReport, summarize } from './diagnostics.js';
let failed = 0, passed = 0;
const eq = (a, e, n) => { if (JSON.stringify(a) === JSON.stringify(e)) passed++; else { failed++; console.log(`FAIL ${n}\n  expected ${JSON.stringify(e)}\n  actual   ${JSON.stringify(a)}`); } };
eq(cleanReport({ kind: 'nope' }), null, 'unknown kind dropped');
eq(cleanReport(null), null, 'junk dropped');
const r = cleanReport({ kind: 'perf', hole: 3, fpsAvg: 58.2, fpsMin: 400, thermal: 9, memMb: '312' }, { deviceModel: 'iPhone14,3', osVersion: '26.2', mode: 'pro', appVersion: 'x'.repeat(50) });
eq([r.hole, r.fps_avg, r.fps_min, r.thermal, r.mem_mb, r.device_model, r.mode, r.app_version.length], [3, 58.2, 240, 3, 312, 'iPhone14,3', 'pro', 20], 'clamps and device fields');
eq(cleanReport({ kind: 'perf', hole: 40 }).hole, null, 'bad hole');
eq(cleanReport({ kind: 'crash', detail: 'y'.repeat(3000) }).detail.length, 2000, 'detail capped');
const rows = [
  { kind: 'perf', user_id: 'a', hole: 1, fps_avg: 60, fps_min: 50, mem_mb: 300, mem_peak_mb: 380, thermal: 0, device_model: 'iPhone14,3', app_version: '1', created_at: '2026-12-13T10:00:00Z' },
  { kind: 'perf', user_id: 'a', hole: 1, fps_avg: 40, fps_min: 30, mem_mb: 320, mem_peak_mb: 400, thermal: 2, device_model: 'iPhone14,3', app_version: '1', created_at: '2026-12-13T11:00:00Z' },
  { kind: 'round', user_id: 'a', battery_used: 18, low_power: 0, created_at: '2026-12-13T12:00:00Z' },
  { kind: 'crash', user_id: null, device_model: 'iPhone15,2', detail: 'EXC_BAD_ACCESS', created_at: '2026-12-13T09:00:00Z' },
];
const s = summarize(rows, new Map([['a', 'Pat']]));
eq([s.totals.samples, s.totals.fps_avg, s.totals.mem_peak_mb, s.totals.hot_share, s.totals.worst_heat, s.totals.crashes, s.totals.battery_per_round], [2, 50, 400, 0.5, 'serious', 1, 18], 'totals');
eq(s.users.map(u => [u.name, u.rounds, u.crashes]), [['Pat', 1, 0], ['Guests (combined)', 0, 1]], 'per user');
eq(s.by_hole[0].samples, 2, 'per hole');
eq(s.recent_problems[0].name, 'Guest', 'problems list');
console.log(`${passed} passed, ${failed} failed`);
if (failed) process.exit(1);
