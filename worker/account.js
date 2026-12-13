// Accounts beyond Google/Apple: email + password sign-in, per-account settings, friends, the
// "Contact the creator" form and anonymous guest play counts. Tables: migrations/0004_recode.sql.
import { now, json, error, readJson, sha256Hex, b64urlEncode, b64urlDecode, escapeHtml, missingSchema } from './util.js';
import { startSession, sessionJson } from './auth.js';

const ALERT_FROM = 'Miles Grant Golf <alerts@milesgrant.golf>';
const ITERATIONS = 100000; // the most PBKDF2 iterations Workers allow
const EMAIL_RE = /^[^\s@]{1,64}@[^\s@]{1,190}\.[^\s@]{2,}$/;
const publicUser = u => ({ id: u.id, email: u.email, full_name: u.full_name, avatar_url: u.avatar_url, created_at: u.created_at, player_type: u.player_type || null });

/** 'member' (Miles Grant member) or 'guest'; anything else is null (not answered). */
export const playerType = v => (v === 'member' || v === 'guest' ? v : null);

// ---- Passwords ----

async function pbkdf2(password, salt, iterations) {
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(password), 'PBKDF2', false, ['deriveBits']);
  const bits = await crypto.subtle.deriveBits({ name: 'PBKDF2', hash: 'SHA-256', salt, iterations }, key, 256);
  return new Uint8Array(bits);
}

export async function hashPassword(password) {
  const salt = crypto.getRandomValues(new Uint8Array(16));
  return `pbkdf2$${ITERATIONS}$${b64urlEncode(salt)}$${b64urlEncode(await pbkdf2(password, salt, ITERATIONS))}`;
}

export async function verifyPassword(password, stored) {
  const [kind, iter, salt, hash] = String(stored || '').split('$');
  if (kind !== 'pbkdf2' || !hash) return false;
  const got = b64urlEncode(await pbkdf2(password, b64urlDecode(salt), Number(iter)));
  if (got.length !== hash.length) return false;
  let diff = 0;
  for (let i = 0; i < got.length; i++) diff |= got.charCodeAt(i) ^ hash.charCodeAt(i);
  return diff === 0;
}

export const passwordProblem = p =>
  typeof p !== 'string' || p.length < 8 ? 'Use at least 8 characters for your password.'
  : p.length > 200 ? 'That password is too long.' : null;

export async function passwordRegister(request, env, ctx, onNewUser) {
  const { email, password, name, playerType: pt } = await readJson(request);
  const e = String(email || '').toLowerCase().trim();
  if (!EMAIL_RE.test(e)) return error(400, 'Enter a valid email address.');
  const type = playerType(pt);
  const bad = passwordProblem(password);
  if (bad) return error(400, bad);
  const fullName = String(name || '').trim().slice(0, 80) || e.split('@')[0];
  const existing = await env.DB.prepare(`SELECT * FROM users WHERE email = ?`).bind(e).first();
  const hash = await hashPassword(password);
  let user;
  if (existing) {
    // An account made with Google or Apple can add a password once; an account that has one must sign in instead.
    if (existing.password_hash) return error(409, 'That email already has an account. Sign in instead.');
    await env.DB.prepare(`UPDATE users SET password_hash = ?, updated_at = ? WHERE id = ?`).bind(hash, now(), existing.id).run();
    user = existing;
    if (type && !existing.player_type) user = { ...existing, player_type: await savePlayerType(env, existing.id, type) };
  } else {
    user = { id: crypto.randomUUID(), email: e, full_name: fullName, avatar_url: null, created_at: now(), player_type: type };
    await env.DB.prepare(`INSERT INTO users (id, email, full_name, password_hash) VALUES (?, ?, ?, ?)`)
      .bind(user.id, e, fullName, hash).run();
    if (type) await savePlayerType(env, user.id, type);
    ctx.waitUntil(onNewUser(user).catch(err => console.error('signup alert failed', err)));
  }
  { const token = await startSession(env, user.id, 'password'); return sessionJson(token, { token, user: publicUser(user) }); }
}

export async function passwordLogin(request, env) {
  const { email, password } = await readJson(request);
  const e = String(email || '').toLowerCase().trim();
  const user = e && await env.DB.prepare(`SELECT * FROM users WHERE email = ?`).bind(e).first();
  if (!user || !user.password_hash || !(await verifyPassword(String(password || ''), user.password_hash))) {
    return error(401, "That email and password don't match.");
  }
  { const token = await startSession(env, user.id, 'password'); return sessionJson(token, { token, user: publicUser(user) }); }
}

/** Emails a 6-digit code. Always answers OK, so it can't be used to find out who has an account. */
export async function passwordResetRequest(request, env) {
  const { email } = await readJson(request);
  const e = String(email || '').toLowerCase().trim();
  if (!EMAIL_RE.test(e)) return error(400, 'Enter a valid email address.');
  const user = await env.DB.prepare(`SELECT id FROM users WHERE email = ?`).bind(e).first();
  if (user) {
    const code = String(crypto.getRandomValues(new Uint32Array(1))[0] % 1000000).padStart(6, '0');
    await env.DB.prepare(
      `INSERT INTO password_resets (email, code_hash, expires_at, attempts) VALUES (?, ?, ?, 0)
       ON CONFLICT(email) DO UPDATE SET code_hash = excluded.code_hash, expires_at = excluded.expires_at, attempts = 0`
    ).bind(e, await sha256Hex(`${e}:${code}`), new Date(Date.now() + 15 * 60000).toISOString()).run();
    try {
      await env.EMAIL.send({
        from: ALERT_FROM, to: e, subject: `Your MG GOLF code: ${code}`,
        text: `Your MG GOLF password reset code is ${code}. It works for 15 minutes. If you didn't ask for it, ignore this email.`,
        html: `<p>Your MG GOLF password reset code is</p><p style="font-size:28px;font-weight:700;letter-spacing:4px">${escapeHtml(code)}</p><p>It works for 15 minutes. If you didn't ask for it, ignore this email.</p>`,
      });
    } catch (err) { console.error('reset email failed', err); }
  }
  return json({ ok: true });
}

export async function passwordReset(request, env) {
  const { email, code, password } = await readJson(request);
  const e = String(email || '').toLowerCase().trim();
  const bad = passwordProblem(password);
  if (bad) return error(400, bad);
  const row = await env.DB.prepare(`SELECT * FROM password_resets WHERE email = ?`).bind(e).first();
  if (!row || Date.parse(row.expires_at) < Date.now() || row.attempts >= 5) return error(400, 'That code has expired. Ask for a new one.');
  if (row.code_hash !== await sha256Hex(`${e}:${String(code || '').trim()}`)) {
    await env.DB.prepare(`UPDATE password_resets SET attempts = attempts + 1 WHERE email = ?`).bind(e).run();
    return error(400, "That code isn't right.");
  }
  const user = await env.DB.prepare(`SELECT * FROM users WHERE email = ?`).bind(e).first();
  if (!user) return error(400, "That code isn't right.");
  await env.DB.batch([
    env.DB.prepare(`UPDATE users SET password_hash = ?, updated_at = ? WHERE id = ?`).bind(await hashPassword(password), now(), user.id),
    env.DB.prepare(`DELETE FROM password_resets WHERE email = ?`).bind(e),
    env.DB.prepare(`DELETE FROM sessions WHERE user_id = ?`).bind(user.id),
  ]);
  { const token = await startSession(env, user.id, 'password'); return sessionJson(token, { token, user: publicUser(user) }); }
}

// ---- Settings ----

const SETTING_KEYS = ['notify_weather', 'notify_stats', 'notify_friends', 'club_tracking'];
const DEFAULT_SETTINGS = { notify_weather: true, notify_stats: true, notify_friends: true, club_tracking: false };

export function readSettings(user) {
  let s = {};
  try { s = JSON.parse(user?.settings || '{}') || {}; } catch { /* default */ }
  return Object.fromEntries(SETTING_KEYS.map(k => [k, typeof s[k] === 'boolean' ? s[k] : DEFAULT_SETTINGS[k]]));
}

export const getSettings = user => json(readSettings(user));

export async function putSettings(request, env, user) {
  const body = await readJson(request);
  const next = readSettings(user);
  for (const k of SETTING_KEYS) if (typeof body[k] === 'boolean') next[k] = body[k];
  await env.DB.prepare(`UPDATE users SET settings = ?, updated_at = ? WHERE id = ?`).bind(JSON.stringify(next), now(), user.id).run();
  return json(next);
}

// ---- Member or guest (asked at sign-up; Google/Apple sign-ups are asked once right after) ----

async function savePlayerType(env, userId, type) {
  try {
    await env.DB.prepare(`UPDATE users SET player_type = ?, updated_at = ? WHERE id = ?`).bind(type, now(), userId).run();
    return type;
  } catch (e) { if (missingSchema(e)) return null; throw e; }
}

/** PUT /api/me/player-type {playerType: 'member' | 'guest'} */
export async function putPlayerType(request, env, user) {
  const type = playerType((await readJson(request)).playerType);
  if (!type) return error(400, "Choose 'member' or 'guest'.");
  await savePlayerType(env, user.id, type);
  return json({ ok: true, player_type: type });
}

/** Pure: a display name, 1-40 chars, no control characters, spaces collapsed; null if unusable. */
export function cleanDisplayName(v) {
  // eslint-disable-next-line no-control-regex
  const s = String(v ?? '').replace(/[\u0000-\u001f\u007f]/g, '').replace(/\s+/g, ' ').trim();
  return s.length >= 1 && s.length <= 40 ? s : null;
}

/** PUT /api/me/name {name}: the name friends and shared scorecards show. Sign-in never overwrites it. */
export async function putDisplayName(request, env, user, toJson) {
  const name = cleanDisplayName((await readJson(request)).name);
  if (!name) return error(400, 'Use 1 to 40 characters.');
  await env.DB.prepare(`UPDATE users SET full_name = ? WHERE id = ?`).bind(name, user.id).run();
  return json({ ok: true, user: toJson({ ...user, full_name: name }) });
}

// ---- Friends (compare scores; no playing together) ----

export async function listFriends(env, user) {
  const { results } = await env.DB.prepare(
    `SELECT f.id, f.status, f.requester_id, f.created_at,
            u.id AS user_id, u.full_name, u.avatar_url
     FROM friends f JOIN users u ON u.id = CASE WHEN f.requester_id = ? THEN f.receiver_id ELSE f.requester_id END
     WHERE (f.requester_id = ? OR f.receiver_id = ?) AND f.status IN ('pending','accepted')
     ORDER BY f.status, u.full_name`
  ).bind(user.id, user.id, user.id).all();
  return json(results.map(r => ({
    id: r.id, status: r.status, incoming: r.status === 'pending' && r.requester_id !== user.id,
    friend: { id: r.user_id, full_name: r.full_name || 'Golfer', avatar_url: r.avatar_url },
  })));
}

export async function addFriend(request, env, user) {
  const { email } = await readJson(request);
  const e = String(email || '').toLowerCase().trim();
  const other = e && await env.DB.prepare(`SELECT id FROM users WHERE email = ?`).bind(e).first();
  // Same answer whether or not the address has an account, so emails can't be probed.
  if (!other || other.id === user.id) return json({ ok: true, status: 'sent' });
  const existing = await env.DB.prepare(
    `SELECT * FROM friends WHERE (requester_id = ? AND receiver_id = ?) OR (requester_id = ? AND receiver_id = ?)`
  ).bind(user.id, other.id, other.id, user.id).first();
  if (existing?.status === 'blocked') return json({ ok: true, status: 'sent' });
  if (existing) {
    // They had already asked us: adding them back accepts.
    if (existing.status === 'pending' && existing.receiver_id === user.id) {
      await env.DB.prepare(`UPDATE friends SET status = 'accepted', updated_at = ? WHERE id = ?`).bind(now(), existing.id).run();
      return json({ ok: true, status: 'accepted' });
    }
    return json({ ok: true, status: existing.status === 'accepted' ? 'accepted' : 'sent' });
  }
  await env.DB.prepare(`INSERT INTO friends (id, requester_id, receiver_id, status) VALUES (?, ?, ?, 'pending')`)
    .bind(crypto.randomUUID(), user.id, other.id).run();
  return json({ ok: true, status: 'sent' });
}

export async function acceptFriend(env, user, id) {
  const r = await env.DB.prepare(`UPDATE friends SET status = 'accepted', updated_at = ? WHERE id = ? AND receiver_id = ? AND status = 'pending'`)
    .bind(now(), id, user.id).run();
  return r.meta.changes ? json({ ok: true }) : error(404, 'Request not found');
}

/** Remove a friend or decline a request. `?block=1` keeps a blocked row so they can't ask again. */
export async function removeFriend(env, user, id, block) {
  const row = await env.DB.prepare(`SELECT * FROM friends WHERE id = ? AND (requester_id = ? OR receiver_id = ?)`).bind(id, user.id, user.id).first();
  if (!row) return error(404, 'Not found');
  if (block) {
    const other = row.requester_id === user.id ? row.receiver_id : row.requester_id;
    await env.DB.batch([
      env.DB.prepare(`DELETE FROM friends WHERE id = ?`).bind(id),
      env.DB.prepare(`INSERT INTO friends (id, requester_id, receiver_id, status) VALUES (?, ?, ?, 'blocked')`).bind(crypto.randomUUID(), user.id, other),
    ]);
  } else {
    await env.DB.prepare(`DELETE FROM friends WHERE id = ?`).bind(id).run();
  }
  return json({ ok: true });
}

/** Each accepted friend's (and your own) completed-round averages and best rounds, to compare. */
export async function friendScores(env, user) {
  const { results } = await env.DB.prepare(
    `WITH ids AS (
       SELECT ? AS uid
       UNION SELECT CASE WHEN requester_id = ? THEN receiver_id ELSE requester_id END
       FROM friends WHERE status = 'accepted' AND (requester_id = ? OR receiver_id = ?)
     )
     SELECT u.id AS user_id, u.full_name, r.round_type, r.end_time, SUM(s.strokes) AS strokes
     FROM ids JOIN users u ON u.id = ids.uid
     JOIN round_players rp ON rp.user_id = u.id
     JOIN rounds r ON r.id = rp.round_id AND r.status = 'completed' AND r.round_type IN ('all18','front9','back9','nine')
     JOIN scores s ON s.round_player_id = rp.id
     GROUP BY rp.id`
  ).bind(user.id, user.id, user.id, user.id).all();
  const people = {};
  for (const row of results) {
    const p = people[row.user_id] ||= { user_id: row.user_id, full_name: row.full_name || 'Golfer', me: row.user_id === user.id, eighteen: [], nine: [], last_played: null };
    (row.round_type === 'all18' ? p.eighteen : p.nine).push(row.strokes);
    if (!p.last_played || row.end_time > p.last_played) p.last_played = row.end_time;
  }
  const sum = a => a.length ? { rounds: a.length, avg: +(a.reduce((x, y) => x + y, 0) / a.length).toFixed(1), best: Math.min(...a) } : null;
  return json(Object.values(people).map(p => ({ user_id: p.user_id, full_name: p.full_name, me: p.me, last_played: p.last_played,
    eighteen: sum(p.eighteen), nine: sum(p.nine) })));
}

// ---- Contact the creator ----

export async function contact(request, env, ctx, user) {
  const { message, replyTo, name } = await readJson(request);
  const text = String(message || '').trim();
  if (text.length < 1 || text.length > 2000) return error(400, 'Write a message of up to 2000 characters.');
  const reply = String(replyTo || user?.email || '').trim().slice(0, 200);
  const from = String(name || user?.full_name || '').trim().slice(0, 80);
  const id = crypto.randomUUID();
  try {
    await env.DB.prepare(`INSERT INTO contact_messages (id, user_id, name, reply_to, message) VALUES (?, ?, ?, ?, ?)`)
      .bind(id, user?.id ?? null, from || null, reply || null, text).run();
  } catch (e) {
    if (!missingSchema(e)) throw e;
  }
  // Also email it to the admin (address kept in the ADMIN_EMAIL secret, never in the app or the repo).
  if (env.ADMIN_EMAIL) {
    ctx.waitUntil(env.EMAIL.send({
      from: ALERT_FROM, to: env.ADMIN_EMAIL, subject: `MG GOLF message${from ? ` from ${from}` : ''}`,
      text: `${text}\n\nFrom: ${from || 'not given'}\nReply to: ${reply || 'not given'}`,
      html: `<p style="white-space:pre-wrap">${escapeHtml(text)}</p><p style="color:#666">From: ${escapeHtml(from || 'not given')}<br>Reply to: ${escapeHtml(reply || 'not given')}</p>`,
    }).catch(err => console.error('contact email failed', err)));
  }
  return json({ ok: true });
}

// ---- Guest play counts (anonymous) ----

export async function guestPing(request, env) {
  const { deviceId, event, hole, appVersion, osVersion } = await readJson(request);
  const id = String(deviceId || '');
  if (!/^[A-Za-z0-9-]{8,64}$/.test(id)) return error(400, 'Bad device id');
  if (!['round_start', 'hole', 'round_end'].includes(event)) return error(400, 'Bad event');
  const h = Number(hole);
  try {
    await env.DB.prepare(`INSERT INTO guest_events (device_id, event, hole, app_version, os_version) VALUES (?, ?, ?, ?, ?)`)
      .bind(id, event, Number.isInteger(h) && h >= 1 && h <= 18 ? h : null,
        String(appVersion || '').slice(0, 20) || null, String(osVersion || '').slice(0, 20) || null).run();
  } catch (e) {
    if (!missingSchema(e)) throw e;
  }
  return json({ ok: true });
}
