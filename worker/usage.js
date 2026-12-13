// Anonymous usage: on-course GPS points for the admin heat map, feature-use counts, and the admin members list.
// Nothing here stores a name, email or device id with a point or event (see Privacy & Terms, "Usage map").
import { now, json, error, readJson, isAdmin, missingSchema, notIn, isEarlyUser } from './util.js';

export const COURSE_BOX = { s: 27.140, n: 27.156, w: -80.190, e: -80.166 };
const EVENT_NAME = /^[a-z0-9_.:-]{1,40}$/;

const onCourse = (lat, lng) => lat > COURSE_BOX.s && lat < COURSE_BOX.n && lng > COURSE_BOX.w && lng < COURSE_BOX.e;
const hole = h => (Number.isInteger(Number(h)) && h >= 1 && h <= 18 ? Number(h) : null);

/** Pure: keeps on-course points (max 120 per post), rounded to 5 decimals (~1 m). */
export function cleanPoints(points) {
  if (!Array.isArray(points)) return [];
  const out = [];
  for (const p of points.slice(0, 120)) {
    const lat = Number(p?.lat), lng = Number(p?.lng);
    if (!isFinite(lat) || !isFinite(lng) || !onCourse(lat, lng)) continue;
    out.push({ hole: hole(p.hole), lat: Math.round(lat * 1e5) / 1e5, lng: Math.round(lng * 1e5) / 1e5 });
  }
  return out;
}

/** Pure: keeps well-formed event names (max 60 per post). */
export function cleanEvents(events) {
  if (!Array.isArray(events)) return [];
  return events.slice(0, 60)
    .map(e => (typeof e === 'string' ? { name: e } : e))
    .filter(e => EVENT_NAME.test(String(e?.name || '')))
    .map(e => ({ name: String(e.name), hole: hole(e.hole) }));
}

/** POST /api/usage {points:[{lat,lng,hole}], events:[{name,hole?}], appVersion?} — auth optional. */
export async function postUsage(request, env, user) {
  const body = await readJson(request);
  // Admins' own use is not counted (owner, 2026-12-13: "see true usage"); their last-seen still updates.
  const counted = !isAdmin(user);
  const points = counted ? cleanPoints(body.points) : [], events = counted ? cleanEvents(body.events) : [];
  const member = user ? 1 : 0, ver = String(body.appVersion || '').slice(0, 20) || null;
  const stmts = [
    ...points.map(p => env.DB.prepare(`INSERT INTO usage_points (hole, lat, lng, member) VALUES (?, ?, ?, ?)`).bind(p.hole, p.lat, p.lng, member)),
    ...events.map(e => env.DB.prepare(`INSERT INTO usage_events (name, hole, member, app_version) VALUES (?, ?, ?, ?)`).bind(e.name, e.hole, member, ver)),
  ];
  if (user) stmts.push(env.DB.prepare(`UPDATE users SET last_seen_at = ? WHERE id = ?`).bind(now(), user.id));
  try { if (stmts.length) await env.DB.batch(stmts); } catch (e) { if (!missingSchema(e)) throw e; }
  return json({ ok: true, points: points.length, events: events.length });
}

/** Pure: counts points into a grid of `cell` metres; returns [{lat, lng, count}] cell centres, busiest first. */
export function gridCells(points, cell = 6) {
  const mLat = 111320, mLng = 111320 * Math.cos((27.148 * Math.PI) / 180);
  const dLat = cell / mLat, dLng = cell / mLng, m = new Map();
  for (const p of points) {
    const i = Math.floor(p.lat / dLat), j = Math.floor(p.lng / dLng), k = `${i},${j}`;
    const c = m.get(k) || { lat: (i + 0.5) * dLat, lng: (j + 0.5) * dLng, count: 0 };
    c.count++; m.set(k, c);
  }
  return [...m.values()].map(c => ({ lat: +c.lat.toFixed(6), lng: +c.lng.toFixed(6), count: c.count }))
    .sort((a, b) => b.count - a.count);
}

/** GET /api/admin/heatmap?days=90&hole=7&cell=6 — anonymous combined points only. */
export async function adminHeatmap(env, user, url) {
  if (!isAdmin(user)) return error(403, 'Admins only');
  const days = Math.min(Math.max(Number(url.searchParams.get('days')) || 90, 1), 3650);
  const h = hole(url.searchParams.get('hole'));
  const cell = Math.min(Math.max(Number(url.searchParams.get('cell')) || 6, 2), 50);
  const since = new Date(Date.now() - days * 864e5).toISOString();
  let rows = [];
  try {
    rows = (await env.DB.prepare(
      `SELECT hole, lat, lng FROM usage_points WHERE created_at > ?${h ? ' AND hole = ?' : ''} LIMIT 200000`
    ).bind(...(h ? [since, h] : [since])).all()).results;
  } catch (e) { if (!missingSchema(e)) throw e; }
  const byHole = Array.from({ length: 18 }, (_, i) => ({ hole: i + 1, points: 0 }));
  for (const r of rows) if (r.hole) byHole[r.hole - 1].points++;
  return json({ days, hole: h, cell_m: cell, total_points: rows.length, by_hole: byHole, cells: gridCells(rows, cell).slice(0, 5000) });
}

/** GET /api/admin/members — every account with its play numbers. */
export async function adminMembers(env, user) {
  if (!isAdmin(user)) return error(403, 'Admins only');
  const q = async (sql, ...b) => { try { return (await env.DB.prepare(sql).bind(...b).all()).results; } catch (e) { if (missingSchema(e)) return []; throw e; } };
  let users = await q(`SELECT id, full_name, email, created_at, last_seen_at, player_type FROM users ORDER BY created_at DESC`);
  if (!users.length) users = await q(`SELECT id, full_name, email, created_at, last_seen_at FROM users ORDER BY created_at DESC`);
  if (!users.length) users = await q(`SELECT id, full_name, email, created_at FROM users ORDER BY created_at DESC`);
  const rounds = await q(
    `SELECT rp.user_id, COUNT(DISTINCT r.id) AS rounds, SUM(r.status = 'completed') AS completed, MAX(r.start_time) AS last_played
     FROM round_players rp JOIN rounds r ON r.id = rp.round_id GROUP BY rp.user_id`);
  const strokes = await q(
    `SELECT rp.user_id, COUNT(*) AS holes, ROUND(AVG(s.strokes), 2) AS avg_per_hole, SUM(s.putts) AS putts, SUM(s.putts IS NOT NULL) AS putt_holes
     FROM scores s JOIN round_players rp ON rp.id = s.round_player_id WHERE s.strokes > 0 GROUP BY rp.user_id`);
  const methods = await q(`SELECT user_id, GROUP_CONCAT(DISTINCT provider) AS providers FROM identities GROUP BY user_id`);
  const pw = await q(`SELECT id FROM users WHERE password_hash IS NOT NULL`);
  const devices = await q(`SELECT user_id, MAX(app_version) AS app_version, MAX(os_version) AS os_version, MAX(alerts_enabled) AS alerts FROM push_devices WHERE user_id IS NOT NULL GROUP BY user_id`);
  const friends = await q(`SELECT u AS user_id, COUNT(*) AS n FROM (SELECT requester_id AS u FROM friends WHERE status = 'accepted' UNION ALL SELECT receiver_id FROM friends WHERE status = 'accepted') GROUP BY u`);
  const by = (rows, k = 'user_id') => Object.fromEntries(rows.map(r => [r[k], r]));
  const R = by(rounds), S = by(strokes), M = by(methods), D = by(devices), F = by(friends), P = new Set(pw.map(r => r.id));
  return json(users.map(u => ({
    id: u.id, name: u.full_name, email: u.email, joined: u.created_at,
    player_type: u.player_type || null, is_admin: isAdmin(u), early_user: isEarlyUser(u.created_at),
    last_seen: [u.last_seen_at, R[u.id]?.last_played].filter(Boolean).sort().pop() || null,
    sign_in: [...(M[u.id]?.providers?.split(',') || []), ...(P.has(u.id) ? ['password'] : [])],
    rounds: R[u.id]?.rounds || 0, rounds_completed: R[u.id]?.completed || 0, last_played: R[u.id]?.last_played || null,
    holes_scored: S[u.id]?.holes || 0, avg_strokes_per_hole: S[u.id]?.avg_per_hole ?? null,
    avg_putts_per_hole: S[u.id]?.putt_holes ? +(S[u.id].putts / S[u.id].putt_holes).toFixed(2) : null,
    friends: F[u.id]?.n || 0, app_version: D[u.id]?.app_version || null, ios_version: D[u.id]?.os_version || null,
    alerts_on: !!D[u.id]?.alerts,
  })));
}

/** Extra numbers merged into /api/admin/stats. */
export async function usageStats(env, admins = []) {
  const q = async (sql, ...b) => { try { return (await env.DB.prepare(sql).bind(...b).all()).results; } catch (e) { if (missingSchema(e)) return []; throw e; } };
  // Rounds that had no admin in them; admins themselves are left out of every count below.
  const nonAdminRound = admins.length ? ` AND NOT EXISTS (SELECT 1 FROM round_players xa WHERE xa.round_id = r.id AND xa.user_id IN (${admins.map(() => '?').join(',')}))` : '';
  const nu = notIn('u.id', admins), nrp = notIn('user_id', admins), ns = notIn('rp.user_id', admins);
  const since30 = new Date(Date.now() - 30 * 864e5).toISOString();
  const since7 = new Date(Date.now() - 7 * 864e5).toISOString();
  const busiestHoles = await q(
    `SELECT hole, COUNT(*) AS n FROM (
       SELECT hole FROM usage_points WHERE hole IS NOT NULL AND created_at > ?
       UNION ALL SELECT hole FROM guest_events WHERE event = 'hole' AND hole IS NOT NULL AND created_at > ?
       UNION ALL SELECT s.hole_number FROM scores s JOIN round_players rp ON rp.id = s.round_player_id WHERE s.created_at > ?${ns.sql})
     GROUP BY hole ORDER BY n DESC`, since30, since30, since30, ...ns.binds);
  const features = await q(`SELECT name, COUNT(*) AS uses, SUM(member) AS by_members FROM usage_events WHERE created_at > ? GROUP BY name ORDER BY uses DESC LIMIT 40`, since30);
  const weekdays = await q(
    `SELECT CAST(strftime('%w', datetime(start_time, '-5 hours')) AS INTEGER) AS weekday, COUNT(*) AS rounds FROM rounds r WHERE start_time > ?${nonAdminRound} GROUP BY 1 ORDER BY 1`,
    new Date(Date.now() - 90 * 864e5).toISOString(), ...admins);
  const duration = await q(
    `SELECT ROUND(AVG((julianday(end_time) - julianday(start_time)) * 1440)) AS minutes, COUNT(*) AS n FROM rounds r
     WHERE status = 'completed' AND end_time IS NOT NULL AND (julianday(end_time) - julianday(start_time)) * 1440 BETWEEN 20 AND 420${nonAdminRound}`, ...admins);
  const active = await q(
    `SELECT SUM(x > ?) AS d7, COUNT(*) AS d30 FROM (SELECT MAX(COALESCE(u.last_seen_at, '')) AS x FROM users u WHERE COALESCE(u.last_seen_at, '') > ?${nu.sql} GROUP BY u.id)`, since7, since30, ...nu.binds);
  const repeat = await q(`SELECT SUM(n > 1) AS repeat_players, COUNT(*) AS players FROM (SELECT user_id, COUNT(*) AS n FROM round_players WHERE 1${nrp.sql} GROUP BY user_id)`, ...nrp.binds);
  const status = await q(`SELECT status, COUNT(*) AS n FROM rounds r WHERE 1${nonAdminRound} GROUP BY status`, ...admins);
  const points = await q(`SELECT COUNT(*) AS n FROM usage_points`);
  return {
    busiest_holes_30d: busiestHoles,
    feature_use_30d: features,
    rounds_by_weekday_90d: weekdays,
    average_round_minutes: duration[0]?.minutes ?? null,
    active_members: { last_7_days: active[0]?.d7 || 0, last_30_days: active[0]?.d30 || 0 },
    repeat_players: repeat[0] || { repeat_players: 0, players: 0 },
    rounds_by_status: status,
    usage_map_points: points[0]?.n || 0,
  };
}
