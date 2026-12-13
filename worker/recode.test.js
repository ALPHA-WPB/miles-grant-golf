// Unit checks for the 2026-12-12 additions (pins requests, admin digest, shots, passwords). Run: `node worker/recode.test.js`
/* global process */
import { agreeingRequest, metersApart } from './pins.js';
import { digestText, bucket, weekKey } from './admin.js';
import { cleanShots } from './api.js';
import { hashPassword, verifyPassword, passwordProblem } from './account.js';

let failed = 0, passed = 0;
function eq(actual, expected, name) {
  const a = JSON.stringify(actual), e = JSON.stringify(expected);
  if (a === e) passed++; else { failed++; console.log(`FAIL ${name}\n  expected ${e}\n  actual   ${a}`); }
}

const p = { lat: 27.1475, lng: -80.1762 };
eq(Math.round(metersApart(p, { lat: 27.1475 + 1 / 111320, lng: -80.1762 })), 1, '1 m north');
eq(agreeingRequest({ ...p, requester: 'u:a' }, [{ ...p, requester: 'u:a' }]), null, 'same person never agrees with themselves');
eq(!!agreeingRequest({ ...p, requester: 'u:a' }, [{ lat: p.lat + 0.000005, lng: p.lng, requester: 'd:b' }]), true, 'two people within a yard agree');
eq(agreeingRequest({ ...p, requester: 'u:a' }, [{ lat: p.lat + 0.00003, lng: p.lng, requester: 'd:b' }]), null, '3 m apart is not agreement');

eq(digestText({ totalUsers: 12, newUsers: ['Ann'], members: ['Bob', 'Cy'], guestRounds: 2 }),
  'Played today: Bob, Cy. 2 guest rounds. New: Ann. 12 members in all.', 'digest text');
eq(digestText({ totalUsers: 1, newUsers: [], members: [], guestRounds: 0 }), 'No members played today. No new signups. 1 member in all.', 'quiet day');
eq(bucket([3, 1, 3], x => String(x)), [{ key: '1', count: 1 }, { key: '3', count: 2 }], 'bucket');
eq(weekKey(Date.parse('2026-12-12T15:00:00Z')), '2026-12-07', 'week starts Monday');

eq(cleanShots([{ from: p, to: { lat: 27.148, lng: -80.177 }, yards: 181.6, club: ' Dr ' }, { from: null, to: p }]),
  [{ from: { lat: 27.1475, lng: -80.1762 }, to: { lat: 27.148, lng: -80.177 }, yards: 182, club: 'Dr' }], 'shots cleaned');
eq(cleanShots('nope'), null, 'no shots');

const h = await hashPassword('correct horse');
eq(await verifyPassword('correct horse', h), true, 'password verifies');
eq(await verifyPassword('wrong horse', h), false, 'wrong password fails');
eq(passwordProblem('short'), 'Use at least 8 characters for your password.', 'short password');

console.log(`${passed} passed, ${failed} failed`);
if (failed) process.exit(1);
