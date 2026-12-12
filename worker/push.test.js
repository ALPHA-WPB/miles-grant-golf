// Unit checks for the pure parts of worker/push.js (not bundled: wrangler only follows imports from index.js).
// Run: `node worker/push.test.js` (needs `npm ci` for jsfive), or on a Mac without Node with JavaScriptCore
// against a copy whose jsfive import is stubbed (see docs/apns.md).
import {
  parseRegistration, lightningAlert, nextState, initialState, mergeStrikes, eventText, eventKey,
  apnsPayload, apnsOutcome, cardinal, jwtSigningInput, p8ToBytes,
} from './push.js';

const log = globalThis.console?.log ?? globalThis.print;
let failed = 0, passed = 0;
function eq(actual, expected, name) {
  const a = JSON.stringify(actual), e = JSON.stringify(expected);
  if (a === e) passed++;
  else { failed++; log(`FAIL ${name}\n  expected ${e}\n  actual   ${a}`); }
}

const T = 1_800_000_000_000, MIN = 60_000;

// parseRegistration
const tok = 'ab'.repeat(32);
eq(parseRegistration({ token: tok.toUpperCase(), env: 'sandbox' }), { token: tok, env: 'sandbox', platform: 'ios', alertsEnabled: true, appVersion: null, osVersion: null }, 'register ok, lowercased');
eq(parseRegistration({ token: tok, env: 'sandbox', playing: true, appVersion: '2.0' }).playing, true, 'playing flag');
eq(parseRegistration({ token: tok, env: 'sandbox', appVersion: '2.0' }).appVersion, '2.0', 'app version kept');
eq(parseRegistration({ token: tok, env: 'production', alertsEnabled: false }).alertsEnabled, false, 'alerts off');
eq(!!parseRegistration({ token: 'xyz', env: 'sandbox' }).error, true, 'bad token');
eq(!!parseRegistration({ token: tok, env: 'prod' }).error, true, 'bad env');
eq(!!parseRegistration({ token: tok, env: 'sandbox', platform: 'android' }).error, true, 'bad platform');
eq(!!parseRegistration(null).error, true, 'no body');

// lightningAlert (LightningRule.alert)
eq(lightningAlert([], T), null, 'no strikes');
eq(lightningAlert([{ t: T - MIN, mi: 25, brg: 0 }], T), null, 'only far strikes');
eq(lightningAlert([{ t: T - 31 * MIN, mi: 5, brg: 0 }], T), null, 'older than 30 min');
eq(lightningAlert([
  { t: T - MIN, mi: 15, brg: 90 },
  { t: T - 3 * MIN, mi: 8, brg: 45 },       // within 5 min of newest: closest
  { t: T - 10 * MIN, mi: 2, brg: 0 },       // too old to count as "recent"
], T), { lastStrike: T - MIN, miles: 8, bearing: 45, count: 3 }, 'closest recent strike');

// nextState (LightningWatcher)
const a = (miles, t = T) => ({ lastStrike: t, miles, bearing: 0, count: 1 });
let r = nextState(initialState(), null, T);
eq([r.event, r.state.seq], [null, 0], 'quiet stays quiet');
r = nextState(initialState(), a(15), T);
eq([r.event.kind, r.state.band, r.state.seq], ['started', 0, 1], 'started at 15 mi');
let s = r.state;
r = nextState(s, a(14), T + MIN);
eq([r.event, r.state.seq], [null, 1], 'no repeat while active');
r = nextState(s, a(9), T + MIN);
eq([r.event.kind, r.event.band, r.state.seq], ['closer', 1, 2], 'closer under 10');
s = r.state;
r = nextState(s, a(12), T + 2 * MIN);
eq([r.event, r.state.band], [null, 1], 'moving away does not alert');
r = nextState(s, a(4), T + 2 * MIN);
eq([r.event.kind, r.event.band], ['closer', 2], 'closer under 5');
s = r.state;
r = nextState(s, a(3), T + 3 * MIN);
eq(r.event, null, 'still under 5: nothing');
r = nextState(s, null, T + 40 * MIN);
eq([r.event.kind, r.state.active, r.state.band, r.state.seq], ['allClear', false, 0, 4], 'all clear');
eq(nextState(r.state, null, T + 41 * MIN).event, null, 'all clear only once');
eq(nextState(initialState(), a(3), T).event.band, 2, 'starting close lands in the 5 mi band');
eq(nextState({ ...initialState(), strikes: [1] }, null, T).state.strikes, [1], 'keeps strikes');

// mergeStrikes
const m = mergeStrikes(
  [{ t: T - 5 * MIN, mi: 10, brg: 1 }, { t: T - 31 * MIN, mi: 10, brg: 1 }],
  [{ t: T - MIN, mi: 3, brg: 2 }, { t: T - 5 * MIN, mi: 10, brg: 1 }, { t: T - MIN, mi: 30, brg: 2 }],
  T,
);
eq(m, [{ t: T - MIN, mi: 3, brg: 2 }, { t: T - 5 * MIN, mi: 10, brg: 1 }], 'merge: dedupe, drop old and far');
eq(mergeStrikes(undefined, undefined, T), [], 'merge: empty');

// text, keys, payload
eq(cardinal(0), 'N', 'N'); eq(cardinal(359), 'N', 'N wrap'); eq(cardinal(225), 'SW', 'SW'); eq(cardinal(-90), 'W', 'negative');
eq(eventText({ kind: 'started', miles: 12.4, bearing: 45 }).title, 'Lightning 12 mi NE', 'started title');
eq(eventText({ kind: 'closer', miles: 4.6, bearing: 180 }).title, 'Lightning closer: 5 mi S', 'closer title');
eq(eventText({ kind: 'allClear' }).title, 'Lightning all clear', 'all clear title');
eq([eventKey({ kind: 'started' }), eventKey({ kind: 'closer', band: 2 }), eventKey({ kind: 'allClear' })], ['started', 'closer-2', 'allClear'], 'keys');
const p = apnsPayload({ kind: 'closer', band: 1, miles: 8, bearing: 90, at: T }, 7);
eq([p.aps.alert.title, p.aps['interruption-level'], p.mgg], ['Lightning closer: 8 mi E', 'time-sensitive', { type: 'lightning', event: 'closer-1', seq: 7, at: T }], 'payload');
eq(apnsPayload({ kind: 'allClear', at: T }, 8).aps['interruption-level'], undefined, 'all clear is not time-sensitive');

// apnsOutcome
eq([apnsOutcome(200), apnsOutcome(410, 'Unregistered'), apnsOutcome(400, 'BadDeviceToken'), apnsOutcome(400, 'DeviceTokenNotForTopic'),
  apnsOutcome(403, 'ExpiredProviderToken'), apnsOutcome(429, 'TooManyRequests'), apnsOutcome(503, ''), apnsOutcome(400, 'BadPriority')],
['sent', 'remove', 'remove', 'remove', 'auth', 'retry', 'retry', 'drop'], 'outcomes');

// JWT pieces
const input = jwtSigningInput('KEY123', 'TEAM456', 1700000000);
const dec = part => JSON.parse(atob(part.replace(/-/g, '+').replace(/_/g, '/') + '==='.slice((part.length + 3) % 4)));
eq([dec(input.split('.')[0]), dec(input.split('.')[1])], [{ alg: 'ES256', kid: 'KEY123' }, { iss: 'TEAM456', iat: 1700000000 }], 'jwt header and claims');
eq(Array.from(p8ToBytes('-----BEGIN PRIVATE KEY-----\nAAEC\nAw==\n-----END PRIVATE KEY-----')), [0, 1, 2, 3], 'p8 decode');
eq(Array.from(p8ToBytes('-----BEGIN PRIVATE KEY-----\\nAAECAw==\\n-----END PRIVATE KEY-----')), [0, 1, 2, 3], 'p8 with literal \\n');

log(`${passed} passed, ${failed} failed`);
if (failed && globalThis.process) globalThis.process.exitCode = 1;
