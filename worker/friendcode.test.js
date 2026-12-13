// Friend codes: `node worker/friendcode.test.js`
/* global process */
import { makeCode, readCode } from './friendcode.js';
let failed = 0, passed = 0;
const eq = (a, e, n) => { if (JSON.stringify(a) === JSON.stringify(e)) passed++; else { failed++; console.log(`FAIL ${n}: ${JSON.stringify(a)} != ${JSON.stringify(e)}`); } };
const id = '3f2a9c1e-7b4d-4e8a-9c2f-1a2b3c4d5e6f';
const code = await makeCode('s3cret', id);
eq(/^[A-Za-z0-9_-]{22}\.[A-Za-z0-9_-]{12}$/.test(code), true, 'shape');
eq(await readCode('s3cret', code), id, 'round trip');
eq(await readCode('other', code), null, 'wrong secret rejected');
eq(await readCode('s3cret', code.slice(0, -1) + (code.endsWith('A') ? 'B' : 'A')), null, 'tampered signature rejected');
eq(await readCode('s3cret', 'nope'), null, 'junk rejected');
console.log(`${passed} passed, ${failed} failed`);
if (failed) process.exit(1);
