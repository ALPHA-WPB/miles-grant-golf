// Display name checks (2026-12-13). Run: `node worker/name.test.js`
/* global process */
import { cleanDisplayName } from './account.js';
let failed = 0, passed = 0;
const eq = (a, e, n) => { if (a === e) passed++; else { failed++; console.log(`FAIL ${n}: expected ${e}, got ${a}`); } };
eq(cleanDisplayName('  Big   Rich '), 'Big Rich', 'trims and collapses spaces');
eq(cleanDisplayName(''), null, 'empty');
eq(cleanDisplayName('x'.repeat(41)), null, 'too long');
eq(cleanDisplayName('a\u0000b'), 'ab', 'control chars removed');
eq(cleanDisplayName(null), null, 'null');
console.log(`${passed} passed, ${failed} failed`);
if (failed) process.exit(1);
