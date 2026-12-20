// Friend codes for "My golf code" QR, Add nearby and text invites, plus joining a friend's round (shared scorecard).
// A code is the account id plus an HMAC signature, so no new database table is needed and codes can't be guessed.
import { now, json, error, readJson, escapeHtml } from './util.js';

const SITE = 'https://www.milesgrant.golf';
const enc = new TextEncoder();
const b64u = bytes => btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const unb64u = s => Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/') + '==='.slice((s.length + 3) % 4)), c => c.charCodeAt(0));
const hexToBytes = h => Uint8Array.from(h.match(/../g), x => parseInt(x, 16));
const bytesToUuid = b => [...b].map(x => x.toString(16).padStart(2, '0')).join('').replace(/^(.{8})(.{4})(.{4})(.{4})(.{12})$/, '$1-$2-$3-$4-$5');

async function sign(secret, id) {
  const key = await crypto.subtle.importKey('raw', enc.encode(`mgg-friend-code:${secret}`), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return new Uint8Array(await crypto.subtle.sign('HMAC', key, enc.encode(id))).slice(0, 9);
}
const secretOf = env => env.WEBHOOK_SECRET || env.GOOGLE_CLIENT_SECRET || '';

/** "<22 chars id>.<12 chars signature>" for a UUID account id. */
export async function makeCode(secret, userId) {
  const hex = String(userId).replace(/-/g, '');
  if (!/^[0-9a-f]{32}$/i.test(hex)) throw new Error('bad id');
  return `${b64u(hexToBytes(hex))}.${b64u(await sign(secret, userId.toLowerCase()))}`;
}

/** The account id a code belongs to, or null if it's malformed or forged. */
export async function readCode(secret, code) {
  const m = /^([A-Za-z0-9_-]{22})\.([A-Za-z0-9_-]{12})$/.exec(String(code || '').trim());
  if (!m) return null;
  let id;
  try { id = bytesToUuid(unb64u(m[1])); } catch { return null; }
  const want = b64u(await sign(secret, id));
  let diff = want.length ^ m[2].length;
  for (let i = 0; i < want.length; i++) diff |= want.charCodeAt(i) ^ (m[2].charCodeAt(i) || 0);
  return diff === 0 ? id : null;
}

/** GET /api/friends/code — your own code and invite link. */
export async function myFriendCode(env, user) {
  const code = await makeCode(secretOf(env), user.id);
  return json({ code, url: `${SITE}/api/invite/${code}`, name: user.full_name || 'Golfer' });
}

/** POST /api/friends/code {code} — scanned, nearby or invite: both people agreed in person, so it's accepted at once. */
export async function addFriendByCode(request, env, user) {
  const { code } = await readJson(request);
  const otherId = await readCode(secretOf(env), code);
  if (!otherId) return error(400, "That code isn't valid.");
  if (otherId === user.id) return error(400, "That's your own code.");
  const other = await env.DB.prepare(`SELECT id, full_name FROM users WHERE id = ?`).bind(otherId).first();
  if (!other) return error(404, 'That account no longer exists.');
  const existing = await env.DB.prepare(
    `SELECT * FROM friends WHERE (requester_id = ? AND receiver_id = ?) OR (requester_id = ? AND receiver_id = ?)`
  ).bind(user.id, other.id, other.id, user.id).first();
  if (existing?.status === 'blocked') return error(403, "You can't add this person.");
  if (existing) {
    if (existing.status !== 'accepted') await env.DB.prepare(`UPDATE friends SET status = 'accepted', updated_at = ? WHERE id = ?`).bind(now(), existing.id).run();
  } else {
    await env.DB.prepare(`INSERT INTO friends (id, requester_id, receiver_id, status) VALUES (?, ?, ?, 'accepted')`)
      .bind(crypto.randomUUID(), user.id, other.id).run();
  }
  return json({ ok: true, status: 'accepted', friend: { id: other.id, name: other.full_name || 'Golfer' } });
}

/** GET /api/invite/:code — invite link opened in a browser (the app takes the link over when installed). */
export async function inviteLanding(env, code) {
  const id = await readCode(secretOf(env), code);
  const who = id ? await env.DB.prepare(`SELECT full_name FROM users WHERE id = ?`).bind(id).first() : null;
  const name = escapeHtml(who?.full_name || 'A friend');
  const safe = escapeHtml(code);
  const body = `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex"><title>MG GOLF invite</title>
<style>body{margin:0;font-family:-apple-system,system-ui,sans-serif;background:#06140c;color:#f0ead6;text-align:center;padding:48px 24px}
h1{color:#efd099;font-size:30px}a.b{display:block;max-width:360px;margin:14px auto;padding:18px;border-radius:16px;background:#efd099;color:#000;font-weight:800;font-size:20px;text-decoration:none}
p{font-size:18px;line-height:1.5}</style></head><body>
<h1>MG GOLF</h1><p>${id ? `${name} invited you to be golf friends.` : "This invite link isn't valid."}</p>
${id ? `<a class="b" href="mggolf://friend/${safe}">Open in the MG GOLF app</a>
<a class="b" style="background:transparent;color:#efd099;border:2px solid #efd099" href="${SITE}/?friend=${safe}">Add on the website</a>
<p>Don't have the app yet? Use the website button above, or ask ${name} for the TestFlight invite.</p>` : ''}
<p style="font-size:13px;color:#7a9e84">Unofficial app. Not affiliated with Miles Grant Country Club.</p></body></html>`;
  return new Response(body, { status: id ? 200 : 404, headers: { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store' } });
}

/** POST /api/rounds/join {joinCode, teeSelection?} — join a friend's round for one shared scorecard. */
export async function joinRound(request, env, user) {
  const { joinCode, teeSelection } = await readJson(request);
  const c = String(joinCode || '').trim().toUpperCase();
  if (!/^[A-Z0-9]{4,8}$/.test(c)) return error(400, 'Enter the round code.');
  const round = await env.DB.prepare(`SELECT * FROM rounds WHERE join_code = ? AND status = 'in_progress'`).bind(c).first();
  if (!round) return error(404, "That round isn't open.");
  const count = await env.DB.prepare(`SELECT COUNT(*) AS n FROM round_players WHERE round_id = ?`).bind(round.id).first();
  let rp = await env.DB.prepare(`SELECT * FROM round_players WHERE round_id = ? AND user_id = ?`).bind(round.id, user.id).first();
  if (!rp) {
    if ((count?.n || 0) >= 4) return error(409, 'That round already has 4 players.');
    rp = { id: crypto.randomUUID(), round_id: round.id, user_id: user.id, tee_selection: String(teeSelection || 'White').slice(0, 20) };
    await env.DB.prepare(`INSERT INTO round_players (id, round_id, user_id, tee_selection) VALUES (?, ?, ?, ?)`)
      .bind(rp.id, rp.round_id, rp.user_id, rp.tee_selection).run();
    rp = await env.DB.prepare(`SELECT * FROM round_players WHERE id = ?`).bind(rp.id).first();
  }
  return json({ round, roundPlayer: rp });
}

/** GET /api/rounds/:id/card — the shared scorecard: every player's name and scores (players in the round only). */
export async function roundCard(env, user, roundId) {
  const me = await env.DB.prepare(`SELECT 1 FROM round_players WHERE round_id = ? AND user_id = ?`).bind(roundId, user.id).first();
  if (!me) return error(403, 'Not your round');
  const round = await env.DB.prepare(`SELECT id, join_code, status, round_type, start_time, end_time FROM rounds WHERE id = ?`).bind(roundId).first();
  const { results: players } = await env.DB.prepare(
    `SELECT rp.id AS round_player_id, rp.user_id, rp.tee_selection, u.full_name AS name FROM round_players rp JOIN users u ON u.id = rp.user_id
     WHERE rp.round_id = ? ORDER BY rp.created_at`).bind(roundId).all();
  const { results: scores } = await env.DB.prepare(
    `SELECT s.round_player_id, s.hole_number AS hole, s.strokes, s.putts FROM scores s JOIN round_players rp ON rp.id = s.round_player_id
     WHERE rp.round_id = ? ORDER BY s.hole_number`).bind(roundId).all();
  return json({
    round,
    players: players.map(p => ({ ...p, name: p.name || 'Golfer', me: p.user_id === user.id,
      holes: scores.filter(s => s.round_player_id === p.round_player_id).map(({ hole, strokes, putts }) => ({ hole, strokes, putts })) })),
  });
}
