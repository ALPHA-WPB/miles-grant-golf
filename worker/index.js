import { CANONICAL_HOST, json, error, escapeHtml, isAdmin } from './util.js';
import { getSessionUser, signOut, googleStart, googleCallback, appleStart, appleCallback, unauthorized, deleteAccount } from './auth.js';
import { createRound, upsertScore, finalizeRound, roundHistory, leaderboard, adminUsers, autoCloseRounds } from './api.js';
import { lightning } from './lightning.js';
import { getPins, setPin, resetPin, requestPin, reviewPinRequest } from './pins.js';
import { registerDevice, unregisterDevice, scheduledPush } from './push.js';
import { iosProgress } from './iosProgress.js';
import {
  passwordRegister, passwordLogin, passwordResetRequest, passwordReset, getSettings, putSettings,
  listFriends, addFriend, acceptFriend, removeFriend, friendScores, contact, guestPing, putPlayerType, putDisplayName,
} from './account.js';
import { myFriendCode, addFriendByCode, inviteLanding, joinRound, roundCard } from './friendcode.js';
import { postUsage, adminHeatmap, adminMembers } from './usage.js';
import { postDiagnostics, adminDiagnostics, deleteAccountDiagnostics } from './diagnostics.js';
import { adminStats, adminMessages, adminPinRequests, notifyAdmins, maybeSendDigest } from './admin.js';

const ALERT_FROM = 'Miles Grant Golf <alerts@milesgrant.golf>';

function signupAlert(env) {
  return async user => {
    if (!env.ADMIN_EMAIL) return;
    const when = new Date().toLocaleString('en-US', { timeZone: 'America/New_York' });
    await env.EMAIL.send({
      from: ALERT_FROM,
      to: env.ADMIN_EMAIL,
      subject: `New member: ${user.full_name}`,
      text: `A new member signed up for Miles Grant Golf.\n\nName: ${user.full_name}\nEmail: ${user.email}\nWhen: ${when}`,
      html: `<p>A new member signed up for <strong>Miles Grant Golf</strong>.</p>
<table style="border-collapse:collapse;font-family:sans-serif">
<tr><td style="padding:4px 12px 4px 0;color:#666">Name</td><td>${escapeHtml(user.full_name)}</td></tr>
<tr><td style="padding:4px 12px 4px 0;color:#666">Email</td><td>${escapeHtml(user.email)}</td></tr>
<tr><td style="padding:4px 12px 4px 0;color:#666">When</td><td>${escapeHtml(when)}</td></tr>
</table>`,
    });
  };
}

/** The signed-in account as the apps see it: no password hash; is_admin comes from the server. */
function meJson(user) {
  if (!user) return null;
  const rest = { ...user };
  delete rest.password_hash;
  delete rest.settings;
  return { ...rest, player_type: user.player_type || null, has_password: !!user.password_hash, is_admin: isAdmin(user) };
}

async function handleApi(request, env, ctx, url) {
  const { pathname: p } = url;
  const m = request.method;

  if (p === '/api/auth/google' && m === 'GET') return googleStart(env, url);
  if (p === '/api/auth/google/callback' && m === 'GET') return googleCallback(request, env, ctx, signupAlert(env));
  if (p === '/api/auth/apple' && m === 'GET') return appleStart(env, url);
  if (p === '/api/auth/apple/callback' && m === 'POST') return appleCallback(request, env, ctx, signupAlert(env));
  if (p === '/api/auth/signout' && m === 'POST') return signOut(request, env);
  if (p === '/api/leaderboard' && m === 'GET') return leaderboard(env);
  if (p === '/api/lightning' && m === 'GET') return lightning(ctx);
  if (p === '/api/pins' && m === 'GET') return getPins(env);
  // Push alerts work signed in or not (a session links the device to the account).
  if (p === '/api/push/register' && m === 'POST') return registerDevice(request, env);
  if (p === '/api/push/register' && m === 'DELETE') return unregisterDevice(request, env);
  if (p === '/api/ios-progress' && m === 'GET') return iosProgress(request, env, ctx);
  // Email + password accounts (no magic links)
  if (p === '/api/auth/password/register' && m === 'POST') return passwordRegister(request, env, ctx, signupAlert(env));
  if (p === '/api/auth/password/login' && m === 'POST') return passwordLogin(request, env);
  if (p === '/api/auth/password/reset-request' && m === 'POST') return passwordResetRequest(request, env);
  if (p === '/api/auth/password/reset' && m === 'POST') return passwordReset(request, env);
  if (p === '/api/guest/ping' && m === 'POST') return guestPing(request, env);

  const inv = p.match(/^\/api\/invite\/([A-Za-z0-9_.-]{20,40})$/);
  if (inv && m === 'GET') return inviteLanding(env, inv[1]);
  const user = await getSessionUser(request, env);
  // Signed in or not: contact form and pin requests
  if (p === '/api/contact' && m === 'POST') return contact(request, env, ctx, user);
  const pinReq = p.match(/^\/api\/pins\/(\d{1,2})\/request$/);
  if (pinReq && m === 'POST') return requestPin(request, env, ctx, user, Number(pinReq[1]), notifyAdmins);
  if (p === '/api/usage' && m === 'POST') return postUsage(request, env, user);
  if (p === '/api/diagnostics' && m === 'POST') return postDiagnostics(request, env, user);
  if (p === '/api/me' && m === 'GET') return json({ user: meJson(user) });
  if (!user) return unauthorized();

  if (p === '/api/me' && m === 'DELETE') { const res = await deleteAccount(request, env, user); await deleteAccountDiagnostics(env, user.id); return res; }

  if (p === '/api/rounds' && m === 'POST') return createRound(request, env, user);
  if (p === '/api/rounds/history' && m === 'GET') return roundHistory(env, user, url);
  if (p === '/api/me/player-type' && m === 'PUT') return putPlayerType(request, env, user);
  if (p === '/api/me/name' && m === 'PUT') return putDisplayName(request, env, user, meJson);
  if (p === '/api/me/settings' && m === 'GET') return getSettings(user);
  if (p === '/api/me/settings' && m === 'PUT') return putSettings(request, env, user);
  if (p === '/api/friends/code' && m === 'GET') return myFriendCode(env, user);
  if (p === '/api/friends/code' && m === 'POST') return addFriendByCode(request, env, user);
  if (p === '/api/rounds/join' && m === 'POST') return joinRound(request, env, user);
  const card = p.match(/^\/api\/rounds\/([0-9a-f-]{36})\/card$/);
  if (card && m === 'GET') return roundCard(env, user, card[1]);
  if (p === '/api/friends' && m === 'GET') return listFriends(env, user);
  if (p === '/api/friends' && m === 'POST') return addFriend(request, env, user);
  if (p === '/api/friends/scores' && m === 'GET') return friendScores(env, user);
  const fr = p.match(/^\/api\/friends\/([0-9a-f-]{36})(\/accept)?$/);
  if (fr && fr[2] && m === 'POST') return acceptFriend(env, user, fr[1]);
  if (fr && !fr[2] && m === 'DELETE') return removeFriend(env, user, fr[1], url.searchParams.get('block') === '1');
  if (p === '/api/admin/stats' && m === 'GET') return adminStats(env, user);
  if (p === '/api/admin/heatmap' && m === 'GET') return adminHeatmap(env, user, url);
  if (p === '/api/admin/members' && m === 'GET') return adminMembers(env, user);
  if (p === '/api/admin/diagnostics' && m === 'GET') return adminDiagnostics(env, user, url);
  if (p === '/api/admin/messages' && m === 'GET') return adminMessages(env, user, url);
  if (p === '/api/admin/pin-requests' && m === 'GET') return adminPinRequests(env, user);
  const rev = p.match(/^\/api\/admin\/pin-requests\/([0-9a-f-]{36})\/(approve|reject)$/);
  if (rev && m === 'POST') return reviewPinRequest(env, user, rev[1], rev[2] === 'approve');
  if (p === '/api/scores' && m === 'PUT') return upsertScore(request, env, user);
  const fin = p.match(/^\/api\/rounds\/([0-9a-f-]{36})\/finalize$/);
  if (fin && m === 'POST') return finalizeRound(request, env, user, fin[1]);
  if (p === '/api/admin/users' && m === 'GET') return adminUsers(env, user);
  const pin = p.match(/^\/api\/pins\/(\d{1,2})$/);
  if (pin && m === 'PUT') return setPin(request, env, user, Number(pin[1]));
  if (pin && m === 'DELETE') return resetPin(env, user, Number(pin[1]));

  return error(404, 'Not found');
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);

    // Only "/" and "/api/*" reach this script (see run_worker_first); send other hostnames to the canonical one.
    const local = url.hostname === 'localhost' || url.hostname === '127.0.0.1';
    if (!local && url.hostname !== CANONICAL_HOST && url.pathname === '/') {
      return Response.redirect(`https://${CANONICAL_HOST}/${url.search}`, 301);
    }

    if (url.pathname.startsWith('/api/')) {
      try {
        return await handleApi(request, env, ctx, url);
      } catch (e) {
        console.error(e);
        return error(500, 'Something went wrong');
      }
    }
    return env.ASSETS.fetch(request);
  },

  // Cron (wrangler.jsonc "triggers"): lightning push alerts, see worker/push.js.
  async scheduled(controller, env, ctx) {
    try {
      await scheduledPush(env, ctx);
    } catch (e) {
      console.error('scheduled push', e);
    }
    // Every 10 minutes: close rounds nobody has touched for 2 hours (worker/api.js autoCloseRounds).
    if (new Date(controller.scheduledTime).getUTCMinutes() % 10 === 0) {
      try {
        await autoCloseRounds(env, controller.scheduledTime);
      } catch (e) {
        console.error('auto-close rounds', e);
      }
    }
    try {
      await maybeSendDigest(env);
    } catch (e) {
      console.error('admin digest', e);
    }
  },
};
