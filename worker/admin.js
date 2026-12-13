// Admin screen data (Me > Admin in the app) and the admin's once-a-day digest push.
import { ADMIN_EMAILS, now, json, error, isAdmin, missingSchema, adminIds, notIn, isEarlyUser, EARLY_USER_CUTOFF } from './util.js';
import { sendPlain } from './push.js';
import { usageStats } from './usage.js';

const TZ = 'America/New_York';
const DIGEST_HOUR = 20; // 8 PM Eastern, once a day (owner: no more than one admin notification a day)

const etParts = ms => Object.fromEntries(new Intl.DateTimeFormat('en-US', {
  timeZone: TZ, year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', hourCycle: 'h23', weekday: 'short',
}).formatToParts(new Date(ms)).map(p => [p.type, p.value]));
export const etDate = ms => { const p = etParts(ms); return `${p.year}-${p.month}-${p.day}`; };
export const etHour = ms => Number(etParts(ms).hour);

async function all(env, sql, ...binds) {
  try { return (await env.DB.prepare(sql).bind(...binds).all()).results; } catch (e) { if (missingSchema(e)) return []; throw e; }
}
async function first(env, sql, ...binds) {
  try { return await env.DB.prepare(sql).bind(...binds).first(); } catch (e) { if (missingSchema(e)) return null; throw e; }
}

/** Monday-start week key (ET) for a timestamp. */
export function weekKey(ms) {
  const d = new Date(`${etDate(ms)}T12:00:00Z`);
  d.setUTCDate(d.getUTCDate() - ((d.getUTCDay() + 6) % 7));
  return d.toISOString().slice(0, 10);
}

/** Pure: buckets timestamps (ms) by key function into a sorted [{key, count}] list. */
export function bucket(times, keyOf) {
  const m = {};
  for (const t of times) { const k = keyOf(t); m[k] = (m[k] || 0) + 1; }
  return Object.entries(m).sort(([a], [b]) => (a < b ? -1 : 1)).map(([key, count]) => ({ key, count }));
}

export async function adminStats(env, user) {
  if (!isAdmin(user)) return error(403, 'Admins only');
  const nowMs = Date.now();
  const since90 = new Date(nowMs - 90 * 864e5).toISOString();
  const since30 = new Date(nowMs - 30 * 864e5).toISOString();
  // Admins' own accounts and play are left out of every number here (owner, 2026-12-13: "true usage").
  const admins = await adminIds(env);
  const nu = notIn('id', admins), nrp = notIn('rp.user_id', admins), nd = notIn('user_id', admins);

  const users = await all(env, `SELECT created_at FROM users WHERE 1${nu.sql}`, ...nu.binds);
  const memberRounds = await all(env,
    `SELECT r.start_time, r.status, rp.user_id, u.created_at AS user_created FROM rounds r JOIN round_players rp ON rp.round_id = r.id
     JOIN users u ON u.id = rp.user_id WHERE r.start_time > ? AND r.status != 'abandoned'${nrp.sql}`, since90, ...nrp.binds);
  const guestStarts = await all(env, `SELECT device_id, created_at FROM guest_events WHERE event = 'round_start' AND created_at > ?`, since90);
  const t = s => Date.parse(s);

  const playersByWeek = {};
  for (const r of memberRounds) (playersByWeek[weekKey(t(r.start_time))] ||= { members: new Set(), guests: new Set() }).members.add(r.user_id);
  for (const g of guestStarts) (playersByWeek[weekKey(t(g.created_at))] ||= { members: new Set(), guests: new Set() }).guests.add(g.device_id);

  // Weekly trend (last 12 weeks): players and rounds, early users vs new sign-ups, plus guest rounds and sign-ups.
  const trend = {};
  const wk = k => (trend[k] ||= { early: new Set(), fresh: new Set(), early_rounds: 0, new_rounds: 0, guest_rounds: 0, signups: 0 });
  for (const r of memberRounds) {
    const w = wk(weekKey(t(r.start_time))), early = isEarlyUser(r.user_created);
    (early ? w.early : w.fresh).add(r.user_id);
    early ? w.early_rounds++ : w.new_rounds++;
  }
  for (const g of guestStarts) wk(weekKey(t(g.created_at))).guest_rounds++;
  for (const u of users) if (t(u.created_at) > nowMs - 90 * 864e5) wk(weekKey(t(u.created_at))).signups++;
  const weeklyTrend = Object.entries(trend).sort(([a], [b]) => (a < b ? -1 : 1)).slice(-12).map(([week, v]) => ({
    week, active_early_users: v.early.size, active_new_users: v.fresh.size, active_players: v.early.size + v.fresh.size,
    rounds_early_users: v.early_rounds, rounds_new_users: v.new_rounds, rounds: v.early_rounds + v.new_rounds,
    guest_rounds: v.guest_rounds, signups: v.signups,
  }));

  const roundsByDay = {};
  for (const r of memberRounds) if (t(r.start_time) > nowMs - 30 * 864e5) (roundsByDay[etDate(t(r.start_time))] ||= { members: 0, guests: 0 }).members++;
  for (const g of guestStarts) if (t(g.created_at) > nowMs - 30 * 864e5) (roundsByDay[etDate(t(g.created_at))] ||= { members: 0, guests: 0 }).guests++;

  const hours = Array(24).fill(0);
  for (const r of memberRounds) hours[etHour(t(r.start_time))]++;
  for (const g of guestStarts) hours[etHour(t(g.created_at))]++;

  const holeAvg = await all(env,
    `SELECT s.hole_number AS hole, ROUND(AVG(s.strokes), 2) AS avg_strokes, COUNT(*) AS scores
     FROM scores s JOIN round_players rp ON rp.id = s.round_player_id JOIN rounds r ON r.id = rp.round_id
     WHERE r.status = 'completed' AND s.strokes > 0${nrp.sql} GROUP BY s.hole_number ORDER BY s.hole_number`, ...nrp.binds);
  const providers = await all(env, `SELECT provider, COUNT(DISTINCT user_id) AS users FROM identities WHERE 1${nd.sql} GROUP BY provider`, ...nd.binds);
  const password = await first(env, `SELECT COUNT(*) AS n FROM users WHERE password_hash IS NOT NULL${nu.sql}`, ...nu.binds);
  const devices = await first(env, `SELECT COUNT(*) AS total, SUM(alerts_enabled) AS alerts_on FROM push_devices WHERE (user_id IS NULL OR 1${nd.sql})`, ...nd.binds);
  const appVersions = await all(env, `SELECT COALESCE(app_version, '?') AS version, COUNT(*) AS devices FROM push_devices WHERE (user_id IS NULL OR 1${nd.sql}) GROUP BY 1 ORDER BY 2 DESC LIMIT 10`, ...nd.binds);
  const osVersions = await all(env, `SELECT COALESCE(os_version, '?') AS version, COUNT(*) AS devices FROM push_devices WHERE (user_id IS NULL OR 1${nd.sql}) GROUP BY 1 ORDER BY 2 DESC LIMIT 10`, ...nd.binds);
  const guests30 = await first(env, `SELECT COUNT(DISTINCT device_id) AS devices, SUM(event = 'round_start') AS rounds FROM guest_events WHERE created_at > ?`, since30);
  const members30 = await first(env,
    `SELECT COUNT(DISTINCT rp.user_id) AS players, COUNT(*) AS rounds FROM rounds r JOIN round_players rp ON rp.round_id = r.id WHERE r.start_time > ?${nrp.sql}`, since30, ...nrp.binds);
  const withAdmin = admins.length ? ` AND NOT EXISTS (SELECT 1 FROM round_players rp WHERE rp.round_id = r.id AND rp.user_id IN (${admins.map(() => '?').join(',')}))` : '';
  const completed = await first(env, `SELECT COUNT(*) AS n FROM rounds r WHERE status = 'completed'${withAdmin}`, ...admins);
  const pendingPins = await first(env, `SELECT COUNT(*) AS n FROM pin_requests WHERE status = 'pending'`);
  const unread = await first(env, `SELECT COUNT(*) AS n FROM contact_messages WHERE read_at IS NULL`);
  const types = await all(env, `SELECT COALESCE(player_type, 'unknown') AS type, COUNT(*) AS n FROM users WHERE 1${nu.sql} GROUP BY 1`, ...nu.binds);
  const today = etDate(nowMs);

  return json({
    generated_at: now(),
    users: { total: users.length, today: users.filter(u => etDate(t(u.created_at)) === today).length,
      signups_by_week: bucket(users.map(u => t(u.created_at)), weekKey).slice(-12),
      by_type: Object.fromEntries(types.map(r => [r.type, r.n])),
      early_users: users.filter(u => isEarlyUser(u.created_at)).length,
      new_signups: users.filter(u => !isEarlyUser(u.created_at)).length,
      early_cutoff: EARLY_USER_CUTOFF },
    weekly_trend: weeklyTrend,
    players_by_week: Object.entries(playersByWeek).sort(([a], [b]) => (a < b ? -1 : 1)).slice(-12)
      .map(([week, v]) => ({ week, members: v.members.size, guests: v.guests.size })),
    rounds_by_day: Object.entries(roundsByDay).sort(([a], [b]) => (a < b ? -1 : 1)).map(([day, v]) => ({ day, ...v })),
    last_30_days: { member_players: members30?.players || 0, member_rounds: members30?.rounds || 0,
      guest_devices: guests30?.devices || 0, guest_rounds: guests30?.rounds || 0 },
    rounds_completed_all_time: completed?.n || 0,
    busy_hours_et: hours.map((count, hour) => ({ hour, count })),
    hole_averages: holeAvg,
    sign_in_methods: [...providers, { provider: 'password', users: password?.n || 0 }],
    push: { devices: devices?.total || 0, alerts_on: devices?.alerts_on || 0 },
    app_versions: appVersions,
    os_versions: osVersions,
    pending_pin_requests: pendingPins?.n || 0,
    unread_messages: unread?.n || 0,
    admins_excluded: admins.length,
    ...(await usageStats(env, admins)),
  });
}

export async function adminMessages(env, user, url) {
  if (!isAdmin(user)) return error(403, 'Admins only');
  const rows = await all(env, `SELECT * FROM contact_messages ORDER BY created_at DESC LIMIT 200`);
  if (url?.searchParams.get('markRead') === '1') {
    try { await env.DB.prepare(`UPDATE contact_messages SET read_at = ? WHERE read_at IS NULL`).bind(now()).run(); } catch (e) { if (!missingSchema(e)) throw e; }
  }
  return json(rows);
}

export async function adminPinRequests(env, user) {
  if (!isAdmin(user)) return error(403, 'Admins only');
  return json(await all(env, `SELECT * FROM pin_requests WHERE status = 'pending' ORDER BY created_at DESC LIMIT 100`));
}

/** Phones signed in to an admin account. */
async function adminDevices(env) {
  const marks = ADMIN_EMAILS.map(() => '?').join(',');
  return all(env, `SELECT d.token, d.env FROM push_devices d JOIN users u ON u.id = d.user_id WHERE lower(u.email) IN (${marks})`, ...ADMIN_EMAILS);
}

export async function notifyAdmins(env, message) {
  return sendPlain(env, await adminDevices(env), message);
}

/** Pure: the digest's text from today's numbers. */
export function digestText({ totalUsers, newUsers, members, guestRounds }) {
  const parts = [];
  parts.push(members.length ? `Played today: ${members.slice(0, 6).join(', ')}${members.length > 6 ? ` +${members.length - 6} more` : ''}.` : 'No members played today.');
  if (guestRounds) parts.push(`${guestRounds} guest round${guestRounds === 1 ? '' : 's'}.`);
  parts.push(newUsers.length ? `New: ${newUsers.slice(0, 4).join(', ')}${newUsers.length > 4 ? ` +${newUsers.length - 4}` : ''}.` : 'No new signups.');
  parts.push(`${totalUsers} member${totalUsers === 1 ? '' : 's'} in all.`);
  return parts.join(' ');
}

/** Called every minute by the cron; sends at most one digest a day, at 8 PM Eastern. */
export async function maybeSendDigest(env, nowMs = Date.now()) {
  if (etHour(nowMs) < DIGEST_HOUR) return;
  const today = etDate(nowMs);
  const last = await first(env, `SELECT value FROM push_state WHERE key = 'admin_digest'`);
  if (last?.value === JSON.stringify(today)) return;
  await env.DB.prepare(
    `INSERT INTO push_state (key, value, updated_at) VALUES ('admin_digest', ?, ?)
     ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at`
  ).bind(JSON.stringify(today), now()).run();

  const since = new Date(nowMs - 26 * 3600 * 1000).toISOString();
  const isToday = s => etDate(Date.parse(s)) === today;
  const admins = await adminIds(env), nu = notIn('u.id', admins);
  const users = await all(env, `SELECT full_name, created_at FROM users u WHERE 1${nu.sql}`, ...nu.binds);
  const played = await all(env,
    `SELECT DISTINCT u.full_name, r.start_time FROM rounds r JOIN round_players rp ON rp.round_id = r.id JOIN users u ON u.id = rp.user_id WHERE r.start_time > ?${nu.sql}`, since, ...nu.binds);
  const guests = await all(env, `SELECT created_at FROM guest_events WHERE event = 'round_start' AND created_at > ?`, since);
  const body = digestText({
    totalUsers: users.length,
    newUsers: users.filter(u => isToday(u.created_at)).map(u => u.full_name || 'Golfer'),
    members: [...new Set(played.filter(p => isToday(p.start_time)).map(p => p.full_name || 'Golfer'))],
    guestRounds: guests.filter(g => isToday(g.created_at)).length,
  });
  await notifyAdmins(env, { title: 'MG GOLF today', body, collapseId: 'admin-digest' });
}
