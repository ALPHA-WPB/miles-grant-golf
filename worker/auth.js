import {
  CANONICAL_HOST, now, json, error, parseCookies, cookie, randomToken, sha256Hex,
  b64urlDecode, b64urlEncode, decodeJwtPayload, escapeHtml,
} from './util.js';

const SESSION_COOKIE = 'mgg_s';
const STATE_COOKIE = 'mgg_oauth';
const SESSION_DAYS = 365;
// Each use renews a session that has less than this many days left, so regular players stay signed in for good.
const RENEW_BELOW_DAYS = 300;

const callbackUrl = provider => `https://${CANONICAL_HOST}/api/auth/${provider}/callback`;

// The website sends the session token as a cookie; the iPhone and Watch apps send the same token as
// "Authorization: Bearer <token>".
function sessionToken(request) {
  const auth = request.headers.get('authorization') || '';
  if (auth.startsWith('Bearer ')) return auth.slice(7).trim();
  return parseCookies(request)[SESSION_COOKIE];
}

export async function getSessionUser(request, env) {
  const token = sessionToken(request);
  if (!token) return null;
  const id = await sha256Hex(token);
  const row = await env.DB.prepare(
    `SELECT u.*, s.expires_at AS session_expires FROM sessions s JOIN users u ON u.id = s.user_id WHERE s.id = ? AND s.expires_at > ?`
  ).bind(id, now()).first();
  if (!row) return null;
  const { session_expires: exp, ...user } = row;
  if (Date.parse(exp) - Date.now() < RENEW_BELOW_DAYS * 864e5) {
    await env.DB.prepare(`UPDATE sessions SET expires_at = ? WHERE id = ?`)
      .bind(new Date(Date.now() + SESSION_DAYS * 864e5).toISOString(), id).run();
  }
  return user;
}

export async function startSession(env, userId, method = null) {
  const token = randomToken();
  const expires = new Date(Date.now() + SESSION_DAYS * 864e5).toISOString();
  try {
    await env.DB.prepare(`INSERT INTO sessions (id, user_id, expires_at, method) VALUES (?, ?, ?, ?)`)
      .bind(await sha256Hex(token), userId, expires, method).run();
  } catch (e) {
    // Before migrations/0004 adds sessions.method
    if (!/no column|has no column/i.test(String(e?.message))) throw e;
    await env.DB.prepare(`INSERT INTO sessions (id, user_id, expires_at) VALUES (?, ?, ?)`)
      .bind(await sha256Hex(token), userId, expires).run();
  }
  return token;
}

/** JSON answer for a password sign-in: the token for the apps, plus the session cookie for the website. */
export function sessionJson(token, body) {
  return json(body, 200, { 'set-cookie': cookie(SESSION_COOKIE, token, { maxAge: SESSION_DAYS * 86400 }) });
}

export async function signOut(request, env) {
  const token = sessionToken(request);
  if (token) await env.DB.prepare(`DELETE FROM sessions WHERE id = ?`).bind(await sha256Hex(token)).run();
  return json({ ok: true }, 200, { 'set-cookie': cookie(SESSION_COOKIE, '', { maxAge: 0 }) });
}

// Apple posts the callback cross-site (form_post), so the state cookie must be SameSite=None.
function redirectWithState(url, state) {
  return new Response(null, {
    status: 302,
    headers: { location: url, 'set-cookie': cookie(STATE_COOKIE, state, { maxAge: 600, sameSite: 'None' }) },
  });
}

function stateMatches(request, state) {
  const expected = parseCookies(request)[STATE_COOKIE];
  return !!state && !!expected && state === expected;
}

// Sign-in started from the iPhone/Watch app (`?native=1`) is marked by an "n." prefix on the state, which
// the state cookie check already ties to this browser.
const NATIVE_PREFIX = 'n.';
const NATIVE_CALLBACK = 'milesgrant://auth';
const newState = url => (url?.searchParams.get('native') === '1' ? NATIVE_PREFIX : '') + randomToken(16);

// Website: set the session cookie and go home. App: hand the token back through the app's callback URL,
// which ASWebAuthenticationSession delivers only to the app that opened the sign-in sheet.
function finish(token, state) {
  const native = String(state || '').startsWith(NATIVE_PREFIX);
  const headers = new Headers({ location: native ? `${NATIVE_CALLBACK}?token=${encodeURIComponent(token)}` : '/' });
  if (!native) headers.append('set-cookie', cookie(SESSION_COOKIE, token, { maxAge: SESSION_DAYS * 86400 }));
  headers.append('set-cookie', cookie(STATE_COOKIE, '', { maxAge: 0, sameSite: 'None' }));
  return new Response(null, { status: 303, headers });
}

function loginFailed(message) {
  return new Response(
    `<!doctype html><meta name=viewport content="width=device-width"><body style="font-family:sans-serif;background:#0a1c12;color:#f0ead6;padding:2rem">` +
    `<h2>Sign-in didn't finish</h2><p>${escapeHtml(message)}</p><p><a style="color:#d4af37" href="/">Back to Miles Grant Golf</a></p>`,
    { status: 400, headers: { 'content-type': 'text/html; charset=utf-8' } }
  );
}

async function findOrCreateUser(env, ctx, { provider, sub, email, emailVerified, name, avatar }, onNewUser) {
  const linked = await env.DB.prepare(
    `SELECT u.* FROM identities i JOIN users u ON u.id = i.user_id WHERE i.provider = ? AND i.provider_id = ?`
  ).bind(provider, sub).first();
  if (linked) {
    await env.DB.prepare(`UPDATE users SET updated_at = ?, avatar_url = COALESCE(?, avatar_url) WHERE id = ?`)
      .bind(now(), avatar || null, linked.id).run();
    return linked;
  }

  const normalized = email?.toLowerCase().trim();
  if (normalized && emailVerified) {
    const existing = await env.DB.prepare(`SELECT * FROM users WHERE email = ?`).bind(normalized).first();
    if (existing) {
      await env.DB.batch([
        env.DB.prepare(`INSERT INTO identities (provider, provider_id, user_id) VALUES (?, ?, ?)`).bind(provider, sub, existing.id),
        env.DB.prepare(`UPDATE users SET updated_at = ? WHERE id = ?`).bind(now(), existing.id),
      ]);
      return existing;
    }
  }

  if (!normalized) throw new Error('Your account did not share an email address.');
  const user = {
    id: crypto.randomUUID(),
    email: normalized,
    full_name: name || normalized.split('@')[0],
    avatar_url: avatar || null,
  };
  await env.DB.batch([
    env.DB.prepare(`INSERT INTO users (id, email, full_name, avatar_url) VALUES (?, ?, ?, ?)`)
      .bind(user.id, user.email, user.full_name, user.avatar_url),
    env.DB.prepare(`INSERT INTO identities (provider, provider_id, user_id) VALUES (?, ?, ?)`).bind(provider, sub, user.id),
  ]);
  ctx.waitUntil(onNewUser(user).catch(e => console.error('signup alert failed', e)));
  return user;
}

// ---- Google ----

export function googleStart(env, url) {
  const state = newState(url);
  const q = new URLSearchParams({
    client_id: env.GOOGLE_CLIENT_ID,
    redirect_uri: callbackUrl('google'),
    response_type: 'code',
    scope: 'openid email profile',
    state,
    prompt: 'select_account',
  });
  return redirectWithState(`https://accounts.google.com/o/oauth2/v2/auth?${q}`, state);
}

export async function googleCallback(request, env, ctx, onNewUser) {
  const url = new URL(request.url);
  if (url.searchParams.get('error')) return loginFailed('Google sign-in was cancelled.');
  if (!stateMatches(request, url.searchParams.get('state'))) return loginFailed('Your sign-in link expired. Please try again.');

  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      code: url.searchParams.get('code') || '',
      client_id: env.GOOGLE_CLIENT_ID,
      client_secret: env.GOOGLE_CLIENT_SECRET,
      redirect_uri: callbackUrl('google'),
      grant_type: 'authorization_code',
    }),
  });
  const tok = await res.json();
  if (!res.ok || !tok.id_token) return loginFailed('Google did not accept the sign-in.');

  // Token came straight from Google over TLS with our client secret, so claim checks suffice (OIDC Core 3.1.3.7).
  const p = decodeJwtPayload(tok.id_token);
  if (p.aud !== env.GOOGLE_CLIENT_ID || !['accounts.google.com', 'https://accounts.google.com'].includes(p.iss) || p.exp * 1000 < Date.now()) {
    return loginFailed('Google sign-in could not be verified.');
  }
  try {
    const user = await findOrCreateUser(env, ctx, {
      provider: 'google', sub: p.sub, email: p.email, emailVerified: p.email_verified === true || p.email_verified === 'true',
      name: p.name, avatar: p.picture,
    }, onNewUser);
    return finish(await startSession(env, user.id, 'google'), url.searchParams.get('state'));
  } catch (e) {
    return loginFailed(e.message);
  }
}

// ---- Apple ----

async function appleClientSecret(env) {
  const header = { alg: 'ES256', kid: env.APPLE_KEY_ID };
  const iat = Math.floor(Date.now() / 1000);
  const payload = { iss: env.APPLE_TEAM_ID, iat, exp: iat + 300, aud: 'https://appleid.apple.com', sub: env.APPLE_SERVICES_ID };
  const enc = o => b64urlEncode(new TextEncoder().encode(JSON.stringify(o)));
  const input = `${enc(header)}.${enc(payload)}`;
  const pem = env.APPLE_PRIVATE_KEY.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const key = await crypto.subtle.importKey('pkcs8', b64urlDecode(pem.replace(/\+/g, '-').replace(/\//g, '_')),
    { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
  const sig = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, new TextEncoder().encode(input));
  return `${input}.${b64urlEncode(sig)}`;
}

export function appleStart(env, url) {
  const state = newState(url);
  const q = new URLSearchParams({
    client_id: env.APPLE_SERVICES_ID,
    redirect_uri: callbackUrl('apple'),
    response_type: 'code',
    response_mode: 'form_post',
    scope: 'name email',
    state,
  });
  return redirectWithState(`https://appleid.apple.com/auth/authorize?${q}`, state);
}

export async function appleCallback(request, env, ctx, onNewUser) {
  const form = await request.formData();
  if (form.get('error')) return loginFailed('Apple sign-in was cancelled.');
  if (!stateMatches(request, form.get('state'))) return loginFailed('Your sign-in link expired. Please try again.');

  const res = await fetch('https://appleid.apple.com/auth/token', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      client_id: env.APPLE_SERVICES_ID,
      client_secret: await appleClientSecret(env),
      code: form.get('code') || '',
      grant_type: 'authorization_code',
      redirect_uri: callbackUrl('apple'),
    }),
  });
  const tok = await res.json();
  if (!res.ok || !tok.id_token) return loginFailed('Apple did not accept the sign-in.');

  const p = decodeJwtPayload(tok.id_token);
  if (p.aud !== env.APPLE_SERVICES_ID || p.iss !== 'https://appleid.apple.com' || p.exp * 1000 < Date.now()) {
    return loginFailed('Apple sign-in could not be verified.');
  }
  // Apple sends the person's name only on the very first authorization, as a form field.
  let name;
  try {
    const u = JSON.parse(form.get('user') || '{}');
    name = [u.name?.firstName, u.name?.lastName].filter(Boolean).join(' ') || undefined;
  } catch { /* no name supplied */ }
  try {
    const user = await findOrCreateUser(env, ctx, {
      provider: 'apple', sub: p.sub, email: p.email, emailVerified: p.email_verified === true || p.email_verified === 'true',
      name,
    }, onNewUser);
    return finish(await startSession(env, user.id, 'apple'), form.get('state'));
  } catch (e) {
    return loginFailed(e.message);
  }
}

export const unauthorized = () => error(401, 'Please sign in');

// ---- Delete account ----
// Apple requires apps with sign-in to offer account deletion in the app (App Review 5.1.1(v)).
// Removes the golfer, their sign-ins, sessions, scores, friends and invites. Rounds they started stay for the
// other golfers in them, with no creator; rounds where they were the only player go too.
export async function deleteAccount(request, env, user) {
  const id = user.id;
  const db = env.DB;
  await db.batch([
    db.prepare(`DELETE FROM scores WHERE round_player_id IN (SELECT id FROM round_players WHERE user_id = ?)`).bind(id),
    db.prepare(`DELETE FROM round_players WHERE user_id = ?`).bind(id),
    db.prepare(`DELETE FROM round_invites WHERE invited_user_id = ? OR invited_by = ?`).bind(id, id),
    db.prepare(`DELETE FROM friends WHERE requester_id = ? OR receiver_id = ?`).bind(id, id),
    db.prepare(`DELETE FROM rounds WHERE creator_id = ? AND NOT EXISTS (SELECT 1 FROM round_players rp WHERE rp.round_id = rounds.id)`).bind(id),
    db.prepare(`UPDATE rounds SET creator_id = NULL WHERE creator_id = ?`).bind(id),
    db.prepare(`DELETE FROM sessions WHERE user_id = ?`).bind(id),
    db.prepare(`DELETE FROM identities WHERE user_id = ?`).bind(id),
    db.prepare(`DELETE FROM users WHERE id = ?`).bind(id),
  ]);
  return json({ ok: true, deleted: true }, 200, { 'set-cookie': cookie(SESSION_COOKIE, '', { maxAge: 0 }) });
}
