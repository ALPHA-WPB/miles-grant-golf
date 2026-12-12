import { ADMIN_EMAILS, now, json, error, missingSchema } from './util.js';

const NINE = ['front9', 'back9', 'nine'];
const ROUND_TYPES = ['open', 'all18', 'front9', 'back9', 'nine', 'partial'];

async function readJson(request) {
  try { return await request.json(); } catch { return {}; }
}

function genJoinCode() {
  return Math.random().toString(36).substring(2, 6).toUpperCase();
}

export async function createRound(request, env, user) {
  const { teeSelection, roundType } = await readJson(request);
  const round = {
    id: crypto.randomUUID(),
    creator_id: user.id,
    join_code: genJoinCode(),
    round_type: ROUND_TYPES.includes(roundType) ? roundType : 'open',
    status: 'in_progress',
  };
  const rp = { id: crypto.randomUUID(), round_id: round.id, user_id: user.id, tee_selection: String(teeSelection || 'White').slice(0, 20) };
  await env.DB.batch([
    env.DB.prepare(`INSERT INTO rounds (id, creator_id, join_code, round_type, status) VALUES (?, ?, ?, ?, ?)`)
      .bind(round.id, round.creator_id, round.join_code, round.round_type, round.status),
    env.DB.prepare(`INSERT INTO round_players (id, round_id, user_id, tee_selection) VALUES (?, ?, ?, ?)`)
      .bind(rp.id, rp.round_id, rp.user_id, rp.tee_selection),
  ]);
  return json({
    round: await env.DB.prepare(`SELECT * FROM rounds WHERE id = ?`).bind(round.id).first(),
    roundPlayer: await env.DB.prepare(`SELECT * FROM round_players WHERE id = ?`).bind(rp.id).first(),
  });
}

// Shots as sent by the app: [{from:{lat,lng}, to:{lat,lng}, yards, club?}], cleaned and capped.
export function cleanShots(shots) {
  if (!Array.isArray(shots)) return null;
  const pt = p => p && isFinite(p.lat) && isFinite(p.lng) && Math.abs(p.lat) <= 90 && Math.abs(p.lng) <= 180
    ? { lat: +Number(p.lat).toFixed(7), lng: +Number(p.lng).toFixed(7) } : null;
  const out = [];
  for (const s of shots.slice(0, 30)) {
    const from = pt(s?.from), to = pt(s?.to);
    if (!from || !to) continue;
    const shot = { from, to, yards: Math.max(0, Math.min(800, Math.round(Number(s.yards) || 0))) };
    if (typeof s.club === 'string' && s.club.trim()) shot.club = s.club.trim().slice(0, 12);
    out.push(shot);
  }
  return out;
}

export async function upsertScore(request, env, user) {
  const { roundPlayerId, holeNumber, strokes, putts, shots } = await readJson(request);
  const hole = Number(holeNumber), s = Number(strokes);
  if (!Number.isInteger(hole) || hole < 1 || hole > 18 || !Number.isInteger(s) || s < 0 || s > 30) return error(400, 'Invalid score');
  const owns = await env.DB.prepare(`SELECT 1 FROM round_players WHERE id = ? AND user_id = ?`).bind(roundPlayerId, user.id).first();
  if (!owns) return error(403, 'Not your round');
  const t = now();
  const p = Number(putts), puttsValue = Number.isInteger(p) && p >= 0 && p <= s ? p : null;
  const shotList = cleanShots(shots);
  try {
    // putts/shots only overwrite when sent, so an older app that sends strokes alone doesn't wipe them
    await env.DB.prepare(
      `INSERT INTO scores (id, round_player_id, hole_number, strokes, putts, shots, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)
       ON CONFLICT (round_player_id, hole_number) DO UPDATE SET strokes = excluded.strokes,
         putts = COALESCE(excluded.putts, scores.putts), shots = COALESCE(excluded.shots, scores.shots), updated_at = excluded.updated_at`
    ).bind(crypto.randomUUID(), roundPlayerId, hole, s, puttsValue, shotList ? JSON.stringify(shotList) : null, t).run();
  } catch (e) {
    if (!missingSchema(e)) throw e;
    await env.DB.prepare(
      `INSERT INTO scores (id, round_player_id, hole_number, strokes, updated_at) VALUES (?, ?, ?, ?, ?)
       ON CONFLICT (round_player_id, hole_number) DO UPDATE SET strokes = excluded.strokes, updated_at = excluded.updated_at`
    ).bind(crypto.randomUUID(), roundPlayerId, hole, s, t).run();
  }
  return json(await env.DB.prepare(`SELECT * FROM scores WHERE round_player_id = ? AND hole_number = ?`).bind(roundPlayerId, hole).first());
}

export async function finalizeRound(request, env, user, roundId) {
  const { roundType } = await readJson(request);
  const t = now();
  const type = ROUND_TYPES.includes(roundType) ? roundType : null;
  const r = await env.DB.prepare(
    `UPDATE rounds SET status = 'completed', end_time = ?, updated_at = ?, round_type = COALESCE(?, round_type)
     WHERE id = ? AND creator_id = ?`
  ).bind(t, t, type, roundId, user.id).run();
  if (!r.meta.changes) return error(404, 'Round not found');
  return json({ ok: true });
}

// Every completed round (newest first), each with its holes: strokes, putts and shots.
export async function roundHistory(env, user, url) {
  const limit = Math.max(1, Math.min(500, Number(url?.searchParams.get('limit')) || 100));
  const { results: rounds } = await env.DB.prepare(
    `SELECT r.*, rp.id AS round_player_id, rp.tee_selection FROM rounds r JOIN round_players rp ON rp.round_id = r.id
     WHERE rp.user_id = ? AND r.status = 'completed' ORDER BY r.end_time DESC LIMIT ?`
  ).bind(user.id, limit).all();
  if (!rounds.length) return json([]);
  let holes;
  try {
    ({ results: holes } = await env.DB.prepare(
      `SELECT s.round_player_id, s.hole_number, s.strokes, s.putts, s.shots FROM scores s
       JOIN round_players rp ON rp.id = s.round_player_id WHERE rp.user_id = ?`
    ).bind(user.id).all());
  } catch (e) {
    if (!missingSchema(e)) throw e;
    ({ results: holes } = await env.DB.prepare(
      `SELECT s.round_player_id, s.hole_number, s.strokes FROM scores s
       JOIN round_players rp ON rp.id = s.round_player_id WHERE rp.user_id = ?`
    ).bind(user.id).all());
  }
  const byRound = {};
  for (const h of holes) {
    let shots = null;
    try { shots = h.shots ? JSON.parse(h.shots) : null; } catch { /* ignore */ }
    (byRound[h.round_player_id] ||= []).push({ hole: h.hole_number, strokes: h.strokes, putts: h.putts ?? null, shots });
  }
  return json(rounds.map(r => {
    const hs = (byRound[r.round_player_id] || []).sort((a, b) => a.hole - b.hole);
    return { ...r, holes: hs, total: hs.reduce((t, h) => t + (h.strokes || 0), 0) };
  }));
}

// Completed 18- and 9-hole rounds ranked separately; partial rounds are excluded so averages compare fairly.
export async function leaderboard(env) {
  const { results } = await env.DB.prepare(
    `SELECT rp.user_id, r.round_type, u.full_name, COALESCE(SUM(s.strokes), 0) AS strokes
     FROM round_players rp
     JOIN rounds r ON r.id = rp.round_id AND r.status = 'completed'
     JOIN users u ON u.id = rp.user_id
     LEFT JOIN scores s ON s.round_player_id = rp.id
     GROUP BY rp.id`
  ).all();
  const groups = { eighteen: {}, nine: {} };
  for (const row of results) {
    const g = row.round_type === 'all18' ? groups.eighteen : NINE.includes(row.round_type) ? groups.nine : null;
    if (!g || !row.strokes) continue;
    const u = g[row.user_id] ||= { user_id: row.user_id, full_name: row.full_name || 'Golfer', rounds_played: 0, total_strokes: 0 };
    u.rounds_played++;
    u.total_strokes += row.strokes;
  }
  const rank = g => Object.values(g)
    .map(u => ({ ...u, avg_score: +(u.total_strokes / u.rounds_played).toFixed(1) }))
    .sort((a, b) => a.avg_score - b.avg_score);
  return json({ eighteen: rank(groups.eighteen), nine: rank(groups.nine) });
}

export async function adminUsers(env, user) {
  if (!ADMIN_EMAILS.includes(user.email.toLowerCase())) return error(403, 'Admins only');
  const { results } = await env.DB.prepare(
    `SELECT id, full_name, email, created_at, updated_at FROM users ORDER BY created_at DESC`
  ).all();
  return json(results);
}
