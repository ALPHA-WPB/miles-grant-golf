// Per-user performance and device diagnostics (change list 5, 2026-12-13). Everything here is data iOS gives an app
// without a permission prompt (MetricKit, thermal state, memory, battery level, Low Power Mode, GPS accuracy the app
// already has). Shown only to admins. Rows are deleted with the account (see deleteAccountDiagnostics).
import { json, error, readJson, isAdmin, missingSchema, adminIds } from './util.js';

const KINDS = new Set(['perf', 'round', 'crash', 'hang', 'cpu', 'disk', 'launch']);
const THERMAL = ['nominal', 'fair', 'serious', 'critical'];

const str = (v, n) => { const s = String(v ?? '').trim().slice(0, n); return s || null; };
const num = (v, lo, hi) => { const x = Number(v); return v === null || v === undefined || v === '' || !isFinite(x) ? null : Math.min(Math.max(x, lo), hi); };
const int = (v, lo, hi) => { const x = num(v, lo, hi); return x === null ? null : Math.round(x); };

/** Pure: cleans one posted report; returns null if it isn't usable. */
export function cleanReport(r, device = {}) {
  if (!r || typeof r !== 'object' || !KINDS.has(r.kind)) return null;
  const d = { ...device, ...r };
  return {
    kind: r.kind,
    device_model: str(d.deviceModel, 40), os_version: str(d.osVersion, 20), app_version: str(d.appVersion, 20),
    mode: ['simple', 'pro'].includes(d.mode) ? d.mode : null, text_size: str(d.textSize, 40), gfx_level: str(d.gfxLevel, 20),
    hole: Number.isInteger(Number(r.hole)) && r.hole >= 1 && r.hole <= 18 ? Number(r.hole) : null, fps_avg: num(r.fpsAvg, 0, 240), fps_min: num(r.fpsMin, 0, 240), frame_ms_p95: num(r.frameMsP95, 0, 10000),
    mem_mb: num(r.memMb, 0, 100000), mem_peak_mb: num(r.memPeakMb, 0, 100000), thermal: int(r.thermal, 0, 3),
    low_power: int(r.lowPower, 0, 100000), gps_acc_m: num(r.gpsAccM, 0, 10000), battery_used: num(r.batteryUsed, 0, 100),
    minutes: num(r.minutes, 0, 100000), round_id: str(r.roundId, 40), detail: str(r.detail, 2000),
  };
}

const COLS = ['kind', 'device_model', 'os_version', 'app_version', 'mode', 'text_size', 'gfx_level', 'hole', 'fps_avg', 'fps_min',
  'frame_ms_p95', 'mem_mb', 'mem_peak_mb', 'thermal', 'low_power', 'gps_acc_m', 'battery_used', 'minutes', 'round_id', 'detail'];

/** POST /api/diagnostics {device:{deviceModel,osVersion,appVersion,mode,textSize,gfxLevel}, reports:[{kind,...}]} — auth optional. */
export async function postDiagnostics(request, env, user) {
  const body = await readJson(request);
  const reports = (Array.isArray(body.reports) ? body.reports.slice(0, 50) : []).map(r => cleanReport(r, body.device || {})).filter(Boolean);
  if (isAdmin(user) && !body.includeAdmin) return json({ ok: true, saved: 0 }); // admins' own phones stay out unless asked
  const sql = `INSERT INTO diagnostics (user_id, member, ${COLS.join(', ')}) VALUES (?, ?, ${COLS.map(() => '?').join(', ')})`;
  const stmts = reports.map(r => env.DB.prepare(sql).bind(user?.id ?? null, user ? 1 : 0, ...COLS.map(c => r[c])));
  try { if (stmts.length) await env.DB.batch(stmts); } catch (e) { if (!missingSchema(e)) throw e; return json({ ok: true, saved: 0, pending: true }); }
  return json({ ok: true, saved: stmts.length });
}

const avg = xs => { const v = xs.filter(x => x !== null && x !== undefined); return v.length ? +(v.reduce((a, b) => a + b, 0) / v.length).toFixed(1) : null; };
const max = xs => { const v = xs.filter(x => x !== null && x !== undefined); return v.length ? Math.max(...v) : null; };

/** Pure: groups rows into totals, per device model, per user and per hole. */
export function summarize(rows, names = new Map()) {
  const perf = rows.filter(r => r.kind === 'perf'), rounds = rows.filter(r => r.kind === 'round');
  const problems = rows.filter(r => ['crash', 'hang', 'cpu', 'disk'].includes(r.kind));
  const group = (list, key) => { const m = new Map(); for (const r of list) { const k = key(r) ?? 'unknown'; if (!m.has(k)) m.set(k, []); m.get(k).push(r); } return m; };
  const perfStats = list => ({
    samples: list.length, fps_avg: avg(list.map(r => r.fps_avg)), fps_low: avg(list.map(r => r.fps_min)),
    frame_ms_p95: avg(list.map(r => r.frame_ms_p95)), mem_mb: avg(list.map(r => r.mem_mb)), mem_peak_mb: max(list.map(r => r.mem_peak_mb)),
    hot_share: list.length ? +(list.filter(r => r.thermal >= 2).length / list.length).toFixed(2) : null,
    worst_heat: THERMAL[max(list.map(r => r.thermal)) ?? -1] ?? null,
  });
  const users = [...group(rows, r => r.user_id || 'guests')].map(([id, list]) => {
    const last = list.reduce((a, b) => (a.created_at > b.created_at ? a : b));
    const rr = list.filter(r => r.kind === 'round');
    return {
      user_id: id === 'guests' ? null : id, name: id === 'guests' ? 'Guests (combined)' : names.get(id) || 'Member',
      device_model: last.device_model, os_version: last.os_version, app_version: last.app_version, mode: last.mode, text_size: last.text_size,
      ...perfStats(list.filter(r => r.kind === 'perf')),
      rounds: rr.length, battery_per_round: avg(rr.map(r => r.battery_used)), gps_acc_m: avg(list.map(r => r.gps_acc_m)),
      low_power_rounds: rr.filter(r => r.low_power > 0).length,
      crashes: list.filter(r => r.kind === 'crash').length, freezes: list.filter(r => r.kind === 'hang').length, last_seen: last.created_at,
    };
  }).sort((a, b) => (b.last_seen > a.last_seen ? 1 : -1));
  return {
    totals: { ...perfStats(perf), rounds: rounds.length, battery_per_round: avg(rounds.map(r => r.battery_used)),
      crashes: problems.filter(r => r.kind === 'crash').length, freezes: problems.filter(r => r.kind === 'hang').length,
      low_power_rounds: rounds.filter(r => r.low_power > 0).length },
    by_device: [...group(perf, r => r.device_model)].map(([k, l]) => ({ device_model: k, ...perfStats(l) })).sort((a, b) => b.samples - a.samples),
    by_app_version: [...group(rows, r => r.app_version)].map(([k, l]) => ({ app_version: k, ...perfStats(l.filter(r => r.kind === 'perf')),
      crashes: l.filter(r => r.kind === 'crash').length, freezes: l.filter(r => r.kind === 'hang').length })),
    by_hole: Array.from({ length: 18 }, (_, i) => ({ hole: i + 1, ...perfStats(perf.filter(r => r.hole === i + 1)),
      gps_acc_m: avg(rows.filter(r => r.hole === i + 1).map(r => r.gps_acc_m)) })),
    by_os: [...group(rows, r => r.os_version)].map(([k, l]) => ({ os_version: k, reports: l.length })),
    by_mode: [...group(rows, r => r.mode)].map(([k, l]) => ({ mode: k, reports: l.length })),
    by_text_size: [...group(rows, r => r.text_size)].map(([k, l]) => ({ text_size: k, reports: l.length })),
    recent_problems: problems.sort((a, b) => (b.created_at > a.created_at ? 1 : -1)).slice(0, 50)
      .map(r => ({ kind: r.kind, name: r.user_id ? names.get(r.user_id) || 'Member' : 'Guest', device_model: r.device_model,
        os_version: r.os_version, app_version: r.app_version, detail: r.detail, at: r.created_at })),
    users,
  };
}

/** GET /api/admin/diagnostics?days=30&user=<id> */
export async function adminDiagnostics(env, user, url) {
  if (!isAdmin(user)) return error(403, 'Admins only');
  const days = Math.min(Math.max(Number(url.searchParams.get('days')) || 30, 1), 3650);
  const one = str(url.searchParams.get('user'), 40);
  const since = new Date(Date.now() - days * 864e5).toISOString();
  const admins = one ? [] : await adminIds(env);
  const exSql = admins.length ? ` AND (d.user_id IS NULL OR d.user_id NOT IN (${admins.map(() => '?').join(',')}))` : '';
  let rows, names = new Map();
  try {
    rows = (await env.DB.prepare(
      `SELECT d.* FROM diagnostics d WHERE d.created_at > ?${one ? ' AND d.user_id = ?' : ''}${exSql} ORDER BY d.created_at DESC LIMIT 100000`
    ).bind(since, ...(one ? [one] : []), ...admins).all()).results;
    const ids = [...new Set(rows.map(r => r.user_id).filter(Boolean))];
    for (let i = 0; i < ids.length; i += 90) {
      const part = ids.slice(i, i + 90);
      const res = await env.DB.prepare(`SELECT id, COALESCE(full_name, 'Member') AS name FROM users WHERE id IN (${part.map(() => '?').join(',')})`).bind(...part).all();
      for (const u of res.results) names.set(u.id, u.name);
    }
  } catch (e) { if (!missingSchema(e)) throw e; return json({ days, pending: true, ...summarize([]) }); }
  return json({ days, ...summarize(rows, names) });
}

/** Called after an account is deleted; separate so a missing table never blocks deletion. */
export async function deleteAccountDiagnostics(env, userId) {
  try { await env.DB.prepare(`DELETE FROM diagnostics WHERE user_id = ?`).bind(userId).run(); } catch (e) { if (!missingSchema(e)) throw e; }
}
