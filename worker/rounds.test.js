// Unit checks for auto-closed round types (2026-12-13). Run: `node worker/rounds.test.js`
/* global process */
import { roundTypeFor } from './api.js';
let failed = 0, passed = 0;
const eq = (a, e, n) => { if (a === e) passed++; else { failed++; console.log(`FAIL ${n}: expected ${e}, got ${a}`); } };
eq(roundTypeFor(Array.from({ length: 18 }, (_, i) => i + 1)), 'all18', '18 holes');
eq(roundTypeFor([1, 2, 3, 4, 5, 6, 7, 8, 9]), 'front9', 'front nine');
eq(roundTypeFor([10, 11, 12, 13, 14, 15, 16, 17, 18]), 'back9', 'back nine');
eq(roundTypeFor([1, 2, 3, 4, 5, 15, 16, 17, 18]), 'nine', 'any nine');
eq(roundTypeFor([1, 2, 2]), 'partial', 'partial, duplicates ignored');
console.log(`${passed} passed, ${failed} failed`);
if (failed) process.exit(1);
