// Lightning alerts by push (APNs), so iPhones hear about lightning even when the app is closed.
//
// - POST /api/push/register   { token, env: 'sandbox'|'production', platform?: 'ios', alertsEnabled?: true }
//   Works signed in or not; a Bearer token (or the website cookie) links the device to the account.
// - DELETE /api/push/register { token }
// - scheduled(): every minute, checks lightning the same way /api/lightning does and, when the alert state
//   changes (started, closer under 10 / 5 mi, all clear: the app's LightningWatcher rule), sends one push
//   to every registered device. Secrets: APNS_KEY_P8, APNS_KEY_ID, APPLE_TEAM_ID (see docs/apns.md).
import { now, json, error, b64urlEncode, missingSchema } from './util.js';
import { getSessionUser } from './auth.js';
import { nearbyStrikes } from './lightning.js';

export const TOPIC = 'golf.milesgrant.app';
const HOSTS = { production: 'https://api.push.apple.com', sandbox: 'https://api.sandbox.push.apple.com' };

// Same numbers as ios/MGGKit/Sources/MGGKit/Lightning.swift (and the website's src/lib/lightning.js).
export const RADIUS_MI = 20;
export const HOLD_MS = 30 * 60 * 1000;
export const BANDS = [10, 5];
const STALE_MS = 10 * 60 * 1000;    // don't call "all clear" from satellite data older than this
const EVENT_TTL_MS = 30 * 60 * 1000; // stop delivering an event this old
const JWT_REUSE_S = 50 * 60;         // Apple: refresh the provider token no more than every 20 min, at least every 60
const MAX_SENDS = 30;                // per run (Workers subrequest limit); the rest go next minute
const PLAYING_MS = 6 * 3600 * 1000;  // a round start counts as "on the course" for 6 hours unless it ends sooner

// ---------- pure helpers (no I/O) ----------

/** Validates a register body. Returns { token, env, platform, alertsEnabled } or { error }. */
export function parseRegistration(body) {
  const token = String(body?.token ?? '').trim().toLowerCase();
  if (!/^[0-9a-f]{64,200}$/.test(token)) return { error: 'token must be the APNs device token in hex' };
  const env = body?.env;
  if (env !== 'sandbox' && env !== 'production') return { error: "env must be 'sandbox' or 'production'" };
  const platform = body?.platform ?? 'ios';
  if (platform !== 'ios') return { error: "platform must be 'ios'" };
  const alertsEnabled = body?.alertsEnabled === undefined ? true : !!body.alertsEnabled;
  // playing: true at round start, false at the end; weather alerts only go to phones on the course in a round
  const playing = typeof body?.playing === 'boolean' ? body.playing : undefined;
  const ver = v => (typeof v === 'string' && v.trim() ? v.trim().slice(0, 20) : null);
  return { token, env, platform, alertsEnabled, playing, appVersion: ver(body?.appVersion), osVersion: ver(body?.osVersion) };
}

/** LightningRule.alert: closest recent strike within 20 mi, or null if none in the last 30 minutes. */
export function lightningAlert(strikes, nowMs) {
  const near = strikes.filter(s => s.mi <= RADIUS_MI).sort((a, b) => b.t - a.t);
  const newest = near[0];
  if (!newest || nowMs - newest.t >= HOLD_MS) return null;
  const recent = near.filter(s => s.t >= newest.t - 5 * 60 * 1000);
  const closest = recent.reduce((m, s) => (s.mi < m.mi ? s : m), recent[0]);
  return { lastStrike: newest.t, miles: closest.mi, bearing: closest.brg, count: near.length };
}

export function cardinal(deg) {
  const names = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
  const d = ((deg % 360) + 360) % 360;
  return names[Math.round(d / 45) % 8];
}

export const initialState = () => ({ active: false, band: 0, seq: 0, event: null, strikes: [] });

/**
 * The cron keeps its own memory of strikes within 20 miles (in D1), because the per-data-center cache
 * that /api/lightning leans on may be empty or elsewhere when the cron runs. Merges, de-duplicates and
 * drops anything older than the 30-minute hold. Newest first, capped.
 */
export function mergeStrikes(stored, fresh, nowMs, cap = 400) {
  const seen = new Set(), out = [];
  for (const s of [...(fresh || []), ...(stored || [])]) {
    if (s.mi > RADIUS_MI || nowMs - s.t >= HOLD_MS) continue;
    const k = `${s.t}|${s.mi}|${s.brg}`;
    if (seen.has(k)) continue;
    seen.add(k);
    out.push({ t: s.t, mi: s.mi, brg: s.brg });
  }
  return out.sort((a, b) => b.t - a.t).slice(0, cap);
}

/**
 * LightningWatcher.update: the next state and the event worth a push (or null). Events are
 * 'started', 'closer' (crossed under 10 mi, then under 5 mi) and 'allClear'. Moving away never alerts.
 */
export function nextState(prev, alert, nowMs) {
  const s = { ...initialState(), ...prev };
  if (!alert) {
    if (!s.active) return { state: s, event: null };
    const event = { kind: 'allClear', at: nowMs };
    return { state: { ...s, active: false, band: 0, seq: s.seq + 1, event }, event };
  }
  const band = BANDS.filter(b => alert.miles < b).length;
  let kind = null;
  if (!s.active) kind = 'started';
  else if (band > s.band) kind = 'closer';
  if (!kind) return { state: { ...s, active: true }, event: null };
  const event = { kind, at: nowMs, band, miles: alert.miles, bearing: alert.bearing, lastStrike: alert.lastStrike };
  return { state: { ...s, active: true, band, seq: s.seq + 1, event }, event };
}

/** Same words as LightningWatcher.Event.title / body in the app. */
export function eventText(event) {
  const mi = Math.round(event.miles ?? 0), dir = cardinal(event.bearing ?? 0);
  switch (event.kind) {
    case 'started': return { title: `Lightning ${mi} mi ${dir}`, body: 'Take shelter. All clear 30 minutes after the last strike within 20 miles.' };
    case 'closer': return { title: `Lightning closer: ${mi} mi ${dir}`, body: 'Take shelter. All clear 30 minutes after the last strike within 20 miles.' };
    default: return { title: 'Lightning all clear', body: 'No strikes within 20 miles for 30 minutes.' };
  }
}

/** The app dedupes local vs push notifications by this key: 'started', 'closer-1', 'closer-2', 'allClear'. */
export const eventKey = event => (event.kind === 'closer' ? `closer-${event.band}` : event.kind);

export function apnsPayload(event, seq) {
  const { title, body } = eventText(event);
  return {
    aps: {
      alert: { title, body },
      sound: 'default',
      'thread-id': 'lightning',
      ...(event.kind === 'allClear' ? {} : { 'interruption-level': 'time-sensitive' }),
    },
    mgg: { type: 'lightning', event: eventKey(event), seq, at: event.at },
  };
}

/** What to do with a device after an APNs reply: 'sent', 'remove' (dead token), 'retry' or 'auth' (bad JWT). */
export function apnsOutcome(status, reason) {
  if (status === 200) return 'sent';
  if (status === 410) return 'remove';
  if (status === 400 && ['BadDeviceToken', 'DeviceTokenNotForTopic'].includes(reason)) return 'remove';
  if (status === 403 && ['ExpiredProviderToken', 'InvalidProviderToken', 'MissingProviderToken'].includes(reason)) return 'auth';
  if (status === 429 || status >= 500) return 'retry';
  return 'drop'; // other 4xx: a bug on our side; don't loop on it
}

/** PEM (or bare base64) PKCS#8 .p8 file → bytes. */
export function p8ToBytes(p8) {
  const b64 = String(p8).replace(/-----[^-]+-----/g, '').replace(/\\n/g, '').replace(/\s+/g, '');
  return Uint8Array.from(atob(b64), c => c.charCodeAt(0));
}

export function jwtSigningInput(keyId, teamId, iat) {
  const enc = o => b64urlEncode(new TextEncoder().encode(JSON.stringify(o)));
  return `${enc({ alg: 'ES256', kid: keyId })}.${enc({ iss: teamId, iat })}`;
}

// ---------- APNs ----------

/** APNs provider token (ES256 JWT), reused for 50 minutes via push_state so Apple doesn't throttle us. */
export async function apnsJwt(env, nowS = Math.floor(Date.now() / 1000)) {
  const row = await env.DB.prepare(`SELECT value FROM push_state WHERE key = 'apns_jwt'`).first();
  if (row) {
    try {
      const c = JSON.parse(row.value);
      if (c.kid === env.APNS_KEY_ID && nowS - c.iat < JWT_REUSE_S) return c.jwt;
    } catch { /* rebuild */ }
  }
  const input = jwtSigningInput(env.APNS_KEY_ID, env.APPLE_TEAM_ID, nowS);
  const key = await crypto.subtle.importKey('pkcs8', p8ToBytes(env.APNS_KEY_P8), { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
  const sig = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, new TextEncoder().encode(input));
  const jwt = `${input}.${b64urlEncode(sig)}`; // WebCrypto gives raw r||s, which is what JWS ES256 wants
  await putState(env, 'apns_jwt', { jwt, iat: nowS, kid: env.APNS_KEY_ID });
  return jwt;
}

async function sendOne(device, payload, jwt, event) {
  const res = await fetch(`${HOSTS[device.env]}/3/device/${device.token}`, {
    method: 'POST',
    headers: {
      authorization: `bearer ${jwt}`,
      'apns-topic': TOPIC,
      'apns-push-type': 'alert',
      'apns-priority': '10',
      'apns-collapse-id': 'lightning',   // same id as the app's local notification, so one replaces the other
      'apns-expiration': String(Math.floor((event.at + EVENT_TTL_MS) / 1000)),
      'content-type': 'application/json',
    },
    body: JSON.stringify(payload),
  });
  let reason = '';
  if (res.status !== 200) { try { reason = (await res.json()).reason || ''; } catch { /* no body */ } }
  return { status: res.status, reason };
}

/** A plain alert (admin digest, pin requests) to a few devices. Returns how many were sent. */
export async function sendPlain(env, devices, { title, body, collapseId }) {
  if (!devices.length || !env.APNS_KEY_P8 || !env.APNS_KEY_ID || !env.APPLE_TEAM_ID) return 0;
  const jwt = await apnsJwt(env);
  let sent = 0;
  for (const d of devices) {
    try {
      const res = await fetch(`${HOSTS[d.env]}/3/device/${d.token}`, {
        method: 'POST',
        headers: { authorization: `bearer ${jwt}`, 'apns-topic': TOPIC, 'apns-push-type': 'alert', 'apns-priority': '5',
          ...(collapseId ? { 'apns-collapse-id': collapseId } : {}), 'content-type': 'application/json' },
        body: JSON.stringify({ aps: { alert: { title, body }, sound: 'default' } }),
      });
      let reason = '';
      if (res.status !== 200) { try { reason = (await res.json()).reason || ''; } catch { /* no body */ } }
      // Apple's answer, so a test push can be checked in the logs (never the device token).
      console.log('push: plain', d.env, res.status, reason, 'apns-id', res.headers.get('apns-id') || '-');
      if (res.status === 200) sent++;
      else if (res.status === 410) await env.DB.prepare(`DELETE FROM push_devices WHERE token = ?`).bind(d.token).run();
    } catch (e) { console.warn('push: plain send failed', e.message); }
  }
  return sent;
}

// ---------- D1 ----------

async function getState(env, key) {
  const row = await env.DB.prepare(`SELECT value FROM push_state WHERE key = ?`).bind(key).first();
  try { return row ? JSON.parse(row.value) : null; } catch { return null; }
}

function putState(env, key, value) {
  return env.DB.prepare(
    `INSERT INTO push_state (key, value, updated_at) VALUES (?, ?, ?)
     ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at`
  ).bind(key, JSON.stringify(value), now()).run();
}

// ---------- HTTP ----------

export async function registerDevice(request, env) {
  let body;
  try { body = await request.json(); } catch { return error(400, 'Expected JSON'); }
  const r = parseRegistration(body);
  if (r.error) return error(400, r.error);
  const user = await getSessionUser(request, env);
  // A new device starts at the current event, so it isn't sent a stale alert from before it registered.
  const seq = (await getState(env, 'lightning'))?.seq ?? 0;
  const t = now();
  await env.DB.prepare(
    `INSERT INTO push_devices (token, platform, env, user_id, alerts_enabled, last_event, created_at, last_seen)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?)
     ON CONFLICT(token) DO UPDATE SET platform = excluded.platform, env = excluded.env, user_id = excluded.user_id,
       alerts_enabled = excluded.alerts_enabled, last_seen = excluded.last_seen`
  ).bind(r.token, r.platform, r.env, user?.id ?? null, r.alertsEnabled ? 1 : 0, seq, t, t).run();
  try {
    await env.DB.prepare(
      `UPDATE push_devices SET app_version = COALESCE(?, app_version), os_version = COALESCE(?, os_version),
         playing_until = CASE WHEN ? IS NULL THEN playing_until WHEN ? = 1 THEN ? ELSE NULL END WHERE token = ?`
    ).bind(r.appVersion, r.osVersion, r.playing === undefined ? null : 1, r.playing ? 1 : 0,
      new Date(Date.now() + PLAYING_MS).toISOString(), r.token).run();
  } catch (e) {
    if (!missingSchema(e)) throw e;
  }
  return json({ ok: true });
}

export async function unregisterDevice(request, env) {
  let body;
  try { body = await request.json(); } catch { return error(400, 'Expected JSON'); }
  const token = String(body?.token ?? '').trim().toLowerCase();
  if (!/^[0-9a-f]{64,200}$/.test(token)) return error(400, 'token must be the APNs device token in hex');
  await env.DB.prepare(`DELETE FROM push_devices WHERE token = ?`).bind(token).run();
  return json({ ok: true });
}

// ---------- cron ----------

/** Updates the lightning state; returns it (with any new event). Leaves it alone if the data is unusable. */
async function checkLightning(env, ctx, nowMs) {
  const prev = (await getState(env, 'lightning')) ?? initialState();
  let data;
  try { data = await nearbyStrikes(ctx, { maxParse: 3 }); } catch (e) {
    console.warn('push: lightning data unavailable', e.message);
    return prev;
  }
  const latest = data.state.latest || 0;
  if (nowMs - latest > STALE_MS) {
    console.warn('push: lightning data is stale; holding state');
    return prev;
  }
  const strikes = mergeStrikes(prev.strikes, data.strikes, nowMs);
  const { state, event } = nextState({ ...prev, strikes }, lightningAlert(strikes, nowMs), nowMs);
  await putState(env, 'lightning', state);
  if (event) console.log('push: lightning', eventKey(event), 'seq', state.seq);
  return state;
}

/** Sends the current event to devices that haven't had it yet (at most MAX_SENDS a run). */
async function deliver(env, state, nowMs) {
  const event = state.event;
  if (!event || !state.seq || nowMs - event.at > EVENT_TTL_MS) return;
  if (!env.APNS_KEY_P8 || !env.APNS_KEY_ID || !env.APPLE_TEAM_ID) {
    console.warn('push: APNs secrets not set; skipping send');
    return;
  }
  // Only phones on the course in a round, whose owner hasn't switched weather alerts off (owner, 2026-12-12).
  let devices;
  try {
    ({ results: devices } = await env.DB.prepare(
      `SELECT d.token, d.env FROM push_devices d LEFT JOIN users u ON u.id = d.user_id
       WHERE d.alerts_enabled = 1 AND (d.last_event IS NULL OR d.last_event < ?) AND d.playing_until > ?
         AND COALESCE(json_extract(u.settings, '$.notify_weather'), 1) = 1
       ORDER BY d.last_seen DESC LIMIT ?`
    ).bind(state.seq, new Date(nowMs).toISOString(), MAX_SENDS).all());
  } catch (e) {
    if (!missingSchema(e)) throw e;
    ({ results: devices } = await env.DB.prepare(
      `SELECT token, env FROM push_devices WHERE alerts_enabled = 1 AND (last_event IS NULL OR last_event < ?)
       ORDER BY last_seen DESC LIMIT ?`
    ).bind(state.seq, MAX_SENDS).all());
  }
  if (!devices.length) return;

  const jwt = await apnsJwt(env);
  const payload = apnsPayload(event, state.seq);
  const done = [], dead = [];
  for (const d of devices) {
    let r;
    try { r = await sendOne(d, payload, jwt, event); } catch (e) { console.warn('push: send failed', e.message); continue; }
    const outcome = apnsOutcome(r.status, r.reason);
    if (outcome === 'auth') {
      console.error('push: APNs rejected the provider token', r.reason);
      await env.DB.prepare(`DELETE FROM push_state WHERE key = 'apns_jwt'`).run();
      break; // next run builds a fresh token
    }
    if (outcome === 'remove') dead.push(d.token);
    else if (outcome === 'sent' || outcome === 'drop') done.push(d.token);
    if (outcome === 'drop') console.warn('push: APNs', r.status, r.reason);
  }
  const stmts = [
    ...done.map(t => env.DB.prepare(`UPDATE push_devices SET last_event = ? WHERE token = ?`).bind(state.seq, t)),
    ...dead.map(t => env.DB.prepare(`DELETE FROM push_devices WHERE token = ?`).bind(t)),
  ];
  if (stmts.length) await env.DB.batch(stmts);
}

export async function scheduledPush(env, ctx) {
  const nowMs = Date.now();
  const state = await checkLightning(env, ctx, nowMs);
  await deliver(env, state, nowMs);
}
