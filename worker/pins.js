// Pin (cup) positions: anyone can read them; only admins can set or reset one.
import { ADMIN_EMAILS, now, json, error } from './util.js';

// Loose box around Miles Grant, to reject anything obviously wrong (e.g. a save made from home)
const BOX = { s: 27.140, n: 27.156, w: -80.190, e: -80.166 };

const isAdmin = user => ADMIN_EMAILS.includes(String(user?.email || '').toLowerCase());

// Until the pins table exists (migrations/0002_pins.sql), everyone simply gets "no pins set"
const noTable = e => /no such table/i.test(String(e?.message || e));

export async function getPins(env) {
  try {
    const { results } = await env.DB.prepare(`SELECT hole, lat, lng, accuracy_m, set_at FROM pins ORDER BY hole`).all();
    return json({ pins: results });
  } catch (e) {
    if (noTable(e)) return json({ pins: [] });
    throw e;
  }
}

export async function setPin(request, env, user, hole) {
  if (!isAdmin(user)) return error(403, 'Admins only');
  let body = {};
  try { body = await request.json(); } catch { /* empty */ }
  const lat = Number(body.lat), lng = Number(body.lng);
  const acc = body.accuracy_m == null ? null : Number(body.accuracy_m);
  if (!(hole >= 1 && hole <= 18)) return error(400, 'Bad hole');
  if (!(lat > BOX.s && lat < BOX.n && lng > BOX.w && lng < BOX.e)) return error(400, "That spot isn't on the course");
  const setAt = typeof body.set_at === 'string' && !isNaN(Date.parse(body.set_at)) && Date.parse(body.set_at) <= Date.now() + 60000
    ? new Date(body.set_at).toISOString() : now();
  // A queued save from a phone that was offline must not overwrite a newer one
  try {
    await env.DB.prepare(
    `INSERT INTO pins (hole, lat, lng, accuracy_m, set_at, set_by) VALUES (?, ?, ?, ?, ?, ?)
     ON CONFLICT(hole) DO UPDATE SET lat = excluded.lat, lng = excluded.lng, accuracy_m = excluded.accuracy_m,
       set_at = excluded.set_at, set_by = excluded.set_by WHERE excluded.set_at >= pins.set_at`
  ).bind(hole, lat, lng, isFinite(acc) ? acc : null, setAt, user.email).run();
  } catch (e) {
    if (noTable(e)) return error(503, 'Pin saving is not switched on yet');
    throw e;
  }
  return getPins(env);
}

export async function resetPin(env, user, hole) {
  if (!isAdmin(user)) return error(403, 'Admins only');
  try { await env.DB.prepare(`DELETE FROM pins WHERE hole = ?`).bind(hole).run(); } catch (e) { if (!noTable(e)) throw e; }
  return getPins(env);
}

// ---- "Request new pin" from anyone on the green (owner, 2026-12-12) ----
// Two requests for the same hole from different people within AGREE_M of each other in the last WINDOW_MS set the
// pin to their average automatically. Anything else waits for an admin (Me > Admin) and the admin gets an alert.
export const AGREE_M = 1.0;          // about a yard
const WINDOW_MS = 8 * 3600 * 1000;   // today's pin: requests older than this don't count

export function metersApart(a, b) {
  const R = 6371000, toRad = d => d * Math.PI / 180;
  const dLat = toRad(b.lat - a.lat), dLng = toRad(b.lng - a.lng);
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(toRad(a.lat)) * Math.cos(toRad(b.lat)) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(h));
}

/** Pure: given the new request and recent pending ones for the hole, the request it agrees with (or null). */
export function agreeingRequest(req, pending) {
  return pending.find(p => p.requester !== req.requester && metersApart(p, req) <= AGREE_M) || null;
}

export async function requestPin(request, env, ctx, user, hole, notifyAdmins) {
  let body = {};
  try { body = await request.json(); } catch { /* empty */ }
  const lat = Number(body.lat), lng = Number(body.lng);
  const acc = body.accuracy_m == null ? null : Number(body.accuracy_m);
  if (!(hole >= 1 && hole <= 18)) return error(400, 'Bad hole');
  if (!(lat > BOX.s && lat < BOX.n && lng > BOX.w && lng < BOX.e)) return error(400, "That spot isn't on the course");
  const device = String(body.deviceId || '');
  const requester = user ? `u:${user.id}` : /^[A-Za-z0-9-]{8,64}$/.test(device) ? `d:${device}` : null;
  if (!requester) return error(401, 'Sign in, or send the device id');
  const req = { id: crypto.randomUUID(), hole, lat, lng, accuracy_m: isFinite(acc) ? acc : null, requester };
  let pending;
  try {
    ({ results: pending } = await env.DB.prepare(
      `SELECT * FROM pin_requests WHERE hole = ? AND status = 'pending' AND created_at > ? ORDER BY created_at DESC LIMIT 20`
    ).bind(hole, new Date(Date.now() - WINDOW_MS).toISOString()).all());
  } catch (e) {
    if (noTable(e)) return error(503, 'Pin requests are not switched on yet');
    throw e;
  }
  const match = agreeingRequest(req, pending);
  if (match) {
    const t = now();
    const mLat = (match.lat + lat) / 2, mLng = (match.lng + lng) / 2;
    await env.DB.batch([
      env.DB.prepare(`INSERT INTO pin_requests (id, hole, lat, lng, accuracy_m, requester, status) VALUES (?, ?, ?, ?, ?, ?, 'applied')`)
        .bind(req.id, hole, lat, lng, req.accuracy_m, requester),
      env.DB.prepare(`UPDATE pin_requests SET status = 'applied' WHERE id = ?`).bind(match.id),
      env.DB.prepare(
        `INSERT INTO pins (hole, lat, lng, accuracy_m, set_at, set_by) VALUES (?, ?, ?, ?, ?, 'players')
         ON CONFLICT(hole) DO UPDATE SET lat = excluded.lat, lng = excluded.lng, accuracy_m = excluded.accuracy_m,
           set_at = excluded.set_at, set_by = excluded.set_by`
      ).bind(hole, mLat, mLng, req.accuracy_m, t),
    ]);
    return json({ status: 'set' });
  }
  await env.DB.prepare(`INSERT INTO pin_requests (id, hole, lat, lng, accuracy_m, requester) VALUES (?, ?, ?, ?, ?, ?)`)
    .bind(req.id, hole, lat, lng, req.accuracy_m, requester).run();
  ctx.waitUntil(notifyAdmins(env, { title: `Pin request, hole ${hole}`, body: 'A player says the pin has moved. Review it in Me > Admin.', collapseId: `pin-${hole}` })
    .catch(e => console.warn('pin request alert failed', e)));
  return json({ status: 'pending' });
}

export async function reviewPinRequest(env, user, id, approve) {
  if (!isAdmin(user)) return error(403, 'Admins only');
  const r = await env.DB.prepare(`SELECT * FROM pin_requests WHERE id = ?`).bind(id).first();
  if (!r) return error(404, 'Not found');
  if (!approve) {
    await env.DB.prepare(`UPDATE pin_requests SET status = 'rejected' WHERE id = ?`).bind(id).run();
    return json({ ok: true });
  }
  await env.DB.batch([
    env.DB.prepare(`UPDATE pin_requests SET status = 'applied' WHERE id = ?`).bind(id),
    env.DB.prepare(
      `INSERT INTO pins (hole, lat, lng, accuracy_m, set_at, set_by) VALUES (?, ?, ?, ?, ?, ?)
       ON CONFLICT(hole) DO UPDATE SET lat = excluded.lat, lng = excluded.lng, accuracy_m = excluded.accuracy_m,
         set_at = excluded.set_at, set_by = excluded.set_by`
    ).bind(r.hole, r.lat, r.lng, r.accuracy_m, now(), user.email),
  ]);
  return json({ ok: true });
}
