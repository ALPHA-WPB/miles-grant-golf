import LegalFooter from "./PrivacyTerms";
import ContactCreator from "./ContactCreator";
import { APP_VERSION } from "../lib/version";
import { useEffect, useRef, useState } from 'react';
import { authService } from '../services/authService';
import { api } from '../lib/api';
import './openingScene.js';
import { ICONS, WORDS } from './WeatherPanel';
import { pageActive, onPageHidden } from '../lib/sounds';
import { APP_STORE_URL, offerApp, chooseWebsite } from '../lib/getApp';

// MG GOLF opening screen (same design as the iPhone app): course photo with the pond, fountain, ripples,
// birds and drifting clouds; cup sound on open, driver sound on sign-in; Sound on/off pill.
const css = `
  .mg-open { position: relative; min-height: 100vh; min-height: 100dvh; display: grid; grid-template-rows: auto minmax(8rem,1fr) auto;
    isolation: isolate; color: #fcf8ef; font-family: system-ui, -apple-system, 'Inter', sans-serif; overflow-x: hidden; }
  .mg-open *, .mg-open *::before, .mg-open *::after { box-sizing: border-box; }
  .mg-open p, .mg-open h1 { margin: 0; }
  .mg-open button { font: inherit; cursor: pointer; -webkit-tap-highlight-color: transparent; }
  .mg-open button:focus-visible, .mg-open input:focus-visible { outline: 2px solid #efd099; outline-offset: 3px; }
  .mg-back, .mg-back > * { position: absolute; inset: 0; width: 100%; height: 100%; }
  .mg-back { pointer-events: none; z-index: -1; background: #192016; }
  .mg-back img { object-fit: cover; object-position: 64% center; }
  .mg-shade { background: linear-gradient(180deg, #161a12ab 0%, #14180f26 24%, #1a1b0e12 52%, #10190fc9 80%, #10180ff5 100%); }
  .mg-bar { padding: max(1.1rem, env(safe-area-inset-top)) max(1.1rem, env(safe-area-inset-right)) 0 max(1.1rem, env(safe-area-inset-left));
    display: flex; justify-content: flex-end; gap: .5rem; min-width: 0; }
  .mg-pill { background: #171c15b8; border: 1px solid #fff4df42; border-radius: 999px; backdrop-filter: blur(12px); -webkit-backdrop-filter: blur(12px);
    color: #fcf8ef; min-height: 2.8rem; padding: .35rem .9rem; font-size: .8rem; font-weight: 650; white-space: nowrap; }
  .mg-brand { display: grid; place-items: center; align-self: start; margin: clamp(2.2rem,9vh,6.85rem) 0 1.6rem; user-select: none; text-shadow: 0 3px 30px #17180f99; }
  .mg-logo { margin: 0; text-align: center; font-weight: 900; letter-spacing: -.085em; line-height: .77; font-size: clamp(4.9rem,12vw,10rem); }
  .mg-logo span { display: block; font-size: .35em; padding-left: .45em; letter-spacing: .46em; margin-top: .57em; }
  .mg-access { width: min(100%,28rem); justify-self: center; padding: 0 1.45rem max(1.1rem,env(safe-area-inset-bottom)); text-align: center; }
  .mg-actions { display: grid; gap: .45rem; }
  .mg-actions button { position: relative; min-height: 2.9rem; border: 1px solid transparent; border-radius: .55rem; font-size: .95rem; font-weight: 730; padding-inline: 2.5rem; }
  .mg-actions button:disabled { opacity: .6; cursor: default; }
  .mg-google { background: #fff; color: #242424; }
  .mg-apple { background: #171a16; color: #fff; border-color: #ffffff69 !important; }
  .mg-second { background: #1d251ac9; color: #fcf8ef; border-color: #eae2cc66 !important; }
  .mg-store { display: grid; place-content: center; min-height: 3.5rem; border-radius: .55rem; background: #efd099; color: #1a1f14;
    font-size: 1.05rem; font-weight: 800; text-decoration: none; -webkit-tap-highlight-color: transparent; }
  .mg-store:focus-visible { outline: 2px solid #efd099; outline-offset: 3px; }
  .mg-actions > .mg-link { font-size: .9rem; }
  .mg-gold { background: #efd099; color: #1a1f14; }
  .mg-link { background: none; border: none; color: #ede6d5; font-size: .8rem; text-decoration: underline; text-underline-offset: .17em; padding: .35rem; }
  .mg-provider { position: absolute; width: 1.14rem; height: 1.14rem; left: .9rem; top: 50%; transform: translateY(-50%); }
  .mg-status { font-size: .9rem; font-weight: 700; color: #efd099; margin: 0 0 .5rem; line-height: 1.3; min-height: 1em; text-shadow: 0 1px 3px #000, 0 0 14px #000c; }
  .mg-links { display: flex; flex-wrap: wrap; justify-content: center; gap: 0 1rem; }
  .mg-input { width: 100%; min-height: 2.9rem; border-radius: .55rem; border: 1px solid #eae2cc66; background: #10170ee0; color: #fcf8ef; padding: 0 .9rem; font-size: 16px; }
  .mg-input::placeholder { color: #a9b29c; }
  .mg-choice { display: grid; grid-template-columns: 1fr 1fr; gap: .45rem; }
  .mg-actions .mg-choice button { padding-inline: .5rem; background: #1d251ac9; color: #fcf8ef; border-color: #eae2cc66; }
  .mg-actions .mg-choice button[aria-pressed="true"] { background: #efd099; color: #1a1f14; border-color: #efd099; }
  .mg-wx { margin-right: auto; flex: 0 1 auto; min-width: 0; overflow: hidden; display: flex; align-items: center; gap: .45rem; text-align: left;
    border-radius: 1.1rem; padding: .3rem .8rem .3rem .55rem; line-height: 1.2; }
  .mg-wx .ic { font-size: 1.3rem; line-height: 1; flex: none; }
  .mg-wx .tx { min-width: 0; overflow: hidden; }
  .mg-wx b, .mg-wx small { display: block; overflow: hidden; text-overflow: ellipsis; }
  .mg-wx b { font-size: .82rem; font-weight: 750; }
  .mg-wx small { font-size: .68rem; font-weight: 600; color: #e6dcc3; white-space: normal; }
  @media (max-width: 430px) { .mg-bar { gap: .35rem; padding-left: max(.7rem, env(safe-area-inset-left)); padding-right: max(.7rem, env(safe-area-inset-right)); }
    .mg-bar .mg-pill { padding-inline: .65rem; } .mg-bar .mg-wx { padding-left: .45rem; gap: .35rem; } }
  .mg-ver { font-size: .7rem; color: #cfc8b6; margin-top: .35rem; }
  @media (hover:hover) { .mg-open button:hover { filter: brightness(1.1); } }
  @media (max-height:600px) { .mg-brand { margin: .8rem 0 .3rem; } .mg-logo { font-size: 3.6rem; } }
  @media (max-height:450px) { .mg-open { grid-template-rows: auto auto auto; } .mg-brand { margin: .2rem 0 .6rem; } .mg-logo { font-size: 2.6rem; } .mg-actions button, .mg-input { min-height: 2.4rem; } }
`;

// Weather at the top of the opening screen (as on the iPhone): now, hours until the next rain, hours since the last.
// Open-Meteo (free, no key): the last 7 days and the next 3, hour by hour. Rain = 0.01 in or more in an hour; rain is
// "expected" in an hour with that much forecast or a 50%+ chance.
const WX_URL = 'https://api.open-meteo.com/v1/forecast?latitude=27.147&longitude=-80.179'
  + '&current=temperature_2m,weather_code,is_day,precipitation&hourly=precipitation,precipitation_probability'
  + '&temperature_unit=fahrenheit&precipitation_unit=inch&timezone=America%2FNew_York&past_days=7&forecast_days=3';
function rainHours(d) {
  const h = d?.hourly, nowKey = (d?.current?.time || '').slice(0, 13);
  if (!h?.time || !nowKey) return null;
  const now = h.time.findIndex(t => t.slice(0, 13) === nowKey);
  if (now < 0) return null;
  const raining = (d.current.precipitation ?? 0) >= 0.01;
  let next = null, last = null;
  for (let i = now + 1; i < h.time.length; i++) {
    if ((h.precipitation[i] ?? 0) >= 0.01 || (h.precipitation_probability[i] ?? 0) >= 50) { next = i - now; break; }
  }
  for (let i = now - 1; i >= 0; i--) {
    if ((h.precipitation[i] ?? 0) >= 0.01) { last = now - i; break; }
  }
  return { raining, next, last, pastHours: now, aheadHours: h.time.length - 1 - now };
}
function OpeningWeather() {
  const [d, setD] = useState(null);
  useEffect(() => {
    let dead = false;
    fetch(WX_URL).then(r => r.ok ? r.json() : null).then(j => { if (!dead && j?.current) setD(j); }).catch(() => {});
    return () => { dead = true; };
  }, []);
  if (!d) return <span className="mg-wx" aria-hidden="true" />;
  const c = d.current, r = rainHours(d);
  const hrs = n => `${n} hr${n === 1 ? '' : 's'}`;
  const nextTxt = !r ? '' : r.raining ? 'Raining now' : r.next != null ? `Rain in ${hrs(r.next)}` : `No rain next ${r.aheadHours} hrs`;
  const lastTxt = !r || r.raining ? '' : r.last != null ? `Last rain ${hrs(r.last)} ago` : `No rain last ${r.pastHours}+ hrs`;
  const line2 = [nextTxt, lastTxt].filter(Boolean).join('. ');
  return (
    <div className="mg-pill mg-wx" role="status" aria-label={`${Math.round(c.temperature_2m)} degrees, ${WORDS(c.weather_code)}. ${line2}`}>
      <span className="ic" aria-hidden="true">{ICONS(c.weather_code, c.is_day === 1)}</span>
      <span className="tx">
        <b>{Math.round(c.temperature_2m)}° {WORDS(c.weather_code)}</b>
        {nextTxt && <small>{nextTxt}</small>}
        {lastTxt && <small>{lastTxt}</small>}
      </span>
    </div>
  );
}

function soundPref() {
  try { return localStorage.getItem('mgg_sound') !== 'off'; } catch { return true; }
}

function useOpeningScene(canvasRef, imgRef) {
  useEffect(() => {
    const canvas = canvasRef.current, course = imgRef.current;
    if (!canvas || !course || !globalThis.MGGolfMotion) return;
    const ctx = canvas.getContext('2d');
    const cloud = new Image();
    const reduce = matchMedia('(prefers-reduced-motion: reduce)');
    let width = 0, height = 0, frame = 0, start;
    const render = (t) => {
      cancelAnimationFrame(frame);
      if (course.naturalWidth && width) {
        start ??= t;
        const moving = !reduce.matches;
        ctx.clearRect(0, 0, width, height);
        globalThis.MGGolfMotion.render(ctx, width, height, {
          course: { image: course, width: course.naturalWidth, height: course.naturalHeight },
          cloud: cloud.naturalWidth ? cloud : null,
        }, moving ? (t - start) / 1000 : 7, moving);
      }
      if (!reduce.matches && !document.hidden) frame = requestAnimationFrame(render);
    };
    const layout = () => {
      width = canvas.clientWidth; height = canvas.clientHeight;
      const dpr = Math.min(devicePixelRatio || 1, 2);
      canvas.width = width * dpr; canvas.height = height * dpr;
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      render(performance.now());
    };
    const wake = () => render(performance.now());
    course.addEventListener('load', layout);
    cloud.addEventListener('load', layout);
    cloud.src = '/opening/cloud.png';
    addEventListener('resize', layout);
    document.addEventListener('visibilitychange', wake);
    reduce.addEventListener?.('change', wake);
    layout();
    return () => {
      cancelAnimationFrame(frame);
      course.removeEventListener('load', layout);
      removeEventListener('resize', layout);
      document.removeEventListener('visibilitychange', wake);
      reduce.removeEventListener?.('change', wake);
    };
  }, [canvasRef, imgRef]);
}

/** Miles Grant member or guest, two buttons (owner, 2026-12-13). Also used by the one-time question after Google/Apple sign-up. */
export function MemberGuestChoice({ value, onChange, disabled }) {
  return (
    <div className="mg-choice" role="group" aria-label="Member or guest">
      <button type="button" aria-pressed={value === 'member'} disabled={disabled} onClick={() => onChange('member')}>Member</button>
      <button type="button" aria-pressed={value === 'guest'} disabled={disabled} onClick={() => onChange('guest')}>Guest</button>
    </div>
  );
}

function EmailSignIn({ onBack, onDone, playDriver }) {
  const [mode, setMode] = useState('signin'); // signin | register | forgot | reset
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [name, setName] = useState('');
  const [playerType, setPlayerType] = useState(null); // 'member' | 'guest', asked at sign-up
  const [code, setCode] = useState('');
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState('');

  async function submit(e) {
    e.preventDefault();
    setBusy(true); setMsg('');
    try {
      if (mode === 'forgot') {
        await api('/api/auth/password/reset-request', { method: 'POST', body: { email } });
        setMode('reset'); setMsg('If that email has an account, a 6-digit code is on its way.');
      } else if (mode === 'register' && !playerType) {
        setMsg('Are you a club member or a guest?');
      } else {
        const path = mode === 'register' ? 'register' : mode === 'reset' ? 'reset' : 'login';
        const body = mode === 'register' ? { email, password, name, playerType } : mode === 'reset' ? { email, code, password } : { email, password };
        await api(`/api/auth/password/${path}`, { method: 'POST', body });
        playDriver();
        onDone();
      }
    } catch (err) {
      setMsg(err.message);
    } finally {
      setBusy(false);
    }
  }

  const title = { signin: 'Sign in with email', register: 'Create a free account', forgot: 'Reset your password', reset: 'Enter your code' }[mode];
  return (
    <form onSubmit={submit} className="mg-actions" aria-label={title}>
      <p className="mg-status" role="status">{msg || title}</p>
      {mode === 'register' && <input className="mg-input" placeholder="Your name" autoComplete="name" value={name} onChange={e => setName(e.target.value)} />}
      {mode === 'register' && <MemberGuestChoice value={playerType} onChange={setPlayerType} />}
      <input className="mg-input" type="email" required placeholder="Email" autoComplete="username" value={email} onChange={e => setEmail(e.target.value)} />
      {mode === 'reset' && <input className="mg-input" inputMode="numeric" required placeholder="6-digit code" autoComplete="one-time-code" value={code} onChange={e => setCode(e.target.value)} />}
      {mode !== 'forgot' && <input className="mg-input" type="password" required minLength={mode === 'signin' ? undefined : 8}
        placeholder={mode === 'signin' ? 'Password' : 'New password (8+ characters)'}
        autoComplete={mode === 'signin' ? 'current-password' : 'new-password'} value={password} onChange={e => setPassword(e.target.value)} />}
      <button className="mg-gold" type="submit" disabled={busy}>
        {busy ? 'One moment…' : { signin: 'Sign in', register: 'Create account', forgot: 'Send code', reset: 'Set password and sign in' }[mode]}
      </button>
      <div className="mg-links">
        {mode === 'signin' && <>
          <button type="button" className="mg-link" onClick={() => { setMode('register'); setMsg(''); }}>Create an account</button>
          <button type="button" className="mg-link" onClick={() => { setMode('forgot'); setMsg(''); }}>Forgot password?</button>
        </>}
        {mode !== 'signin' && <button type="button" className="mg-link" onClick={() => { setMode('signin'); setMsg(''); }}>I have a password</button>}
        <button type="button" className="mg-link" onClick={onBack}>Back</button>
      </div>
    </form>
  );
}

// `revisit`: the opening screen shown again from More or Me (iPhone app's daily opening screen): who you are,
// Continue, and Sign out (or Sign in for a guest) instead of the sign-in buttons.
export default function Auth({ onGuest, onShowInstructions, revisit, signedInAs, onContinue, onGuestSignIn }) {
  const [loading, setLoading] = useState(false);
  const [email, setEmail] = useState(false);
  const [contact, setContact] = useState(false);
  const [getApp, setGetApp] = useState(() => !revisit && offerApp());   // iPhone: the App Store app first
  const [sound, setSound] = useState(soundPref);
  const [blocked, setBlocked] = useState(false);
  const canvasRef = useRef(null);
  const imgRef = useRef(null);
  const clips = useRef(null);
  useOpeningScene(canvasRef, imgRef);

  const playCup = () => {
    const c = clips.current;
    if (!c || c.cupPlayed || !pageActive()) return;   // never while the page is off screen
    c.cup.currentTime = 0;
    c.cup.play().then(() => { c.cupPlayed = true; setBlocked(false); }).catch(() => setBlocked(true));
  };

  // Cup on open. Browsers often block sound until the first tap; the pill then reads "Enable sound".
  useEffect(() => {
    const c = { cup: new Audio('/opening/cup.wav'), driver: new Audio('/opening/driver.wav'), cupPlayed: false };
    c.cup.preload = c.driver.preload = 'auto';
    clips.current = c;
    if (soundPref()) playCup();
    // Screen dimmed or locked, another app or tab: silence at once
    const off = onPageHidden(() => { c.cup.pause(); c.driver.pause(); });
    return () => { off(); c.cup.pause(); };
  }, []);

  function toggleSound() {
    const next = blocked ? true : !sound;
    setSound(next); setBlocked(false);
    try { localStorage.setItem('mgg_sound', next ? 'on' : 'off'); } catch { /* private mode */ }
    const c = clips.current;
    if (!c) return;
    if (next) { c.cupPlayed = false; playCup(); } else { c.cup.pause(); c.driver.pause(); }
  }

  const playDriver = () => {
    const c = clips.current;
    if (!sound || !c || !pageActive()) return;
    c.cup.pause();
    c.driver.currentTime = 0;
    c.driver.play().catch(() => {});
  };

  // Let the driver sound start before the page leaves for Google or Apple.
  const go = (fn) => { setLoading(true); playDriver(); setTimeout(fn, sound ? 450 : 0); };

  return (
    <main className="mg-open">
      <style>{css}</style>
      <div className="mg-back" aria-hidden="true">
        <img ref={imgRef} src="/opening/course.jpg" alt="" />
        <canvas ref={canvasRef} />
        <div className="mg-shade" />
      </div>
      <header className="mg-bar">
        <OpeningWeather />
        {onShowInstructions && <button type="button" className="mg-pill" onClick={onShowInstructions} aria-label="How this app works">? Help</button>}
        <button type="button" className="mg-pill" onClick={toggleSound} aria-pressed={sound && !blocked}>
          {!sound ? 'Sound off' : blocked ? 'Enable sound' : 'Sound on'}
        </button>
      </header>
      <div className="mg-brand">
        <h1 className="mg-logo" aria-label="MG GOLF">MG <span>GOLF</span></h1>
      </div>
      <section className="mg-access" aria-label="Account access">
        {revisit ? (
          <div className="mg-actions">
            <p style={{ textAlign: 'center', color: '#f0ead6', font: '700 17px Inter,sans-serif', margin: '0 0 4px' }}>
              {signedInAs ? `Signed in as ${signedInAs.full_name?.trim() || signedInAs.email}` : 'Playing as a guest'}
              {signedInAs?.full_name?.trim() && !signedInAs.email?.endsWith('privaterelay.appleid.com') &&
                <span style={{ display: 'block', font: '500 14px Inter,sans-serif', color: 'rgba(240,234,214,0.75)' }}>{signedInAs.email}</span>}
            </p>
            <button className="mg-google" type="button" onClick={() => { playDriver(); onContinue(); }}>Continue</button>
            <button className="mg-second" type="button" onClick={() => signedInAs ? authService.signOut() : onGuestSignIn()}>
              {signedInAs ? 'Sign out' : 'Sign in'}
            </button>
          </div>
        ) : getApp ? (
          <div className="mg-actions">
            <p className="mg-status">Free for iPhone and Apple Watch</p>
            <a className="mg-store" href={APP_STORE_URL}>Get MG GOLF on the App Store</a>
            <button className="mg-link" type="button" onClick={() => { chooseWebsite(); setGetApp(false); }}>Continue on the website</button>
          </div>
        ) : email ? (
          <EmailSignIn onBack={() => setEmail(false)} playDriver={playDriver} onDone={() => window.location.replace('/')} />
        ) : (
          <div className="mg-actions">
            <button className="mg-google" type="button" onClick={() => go(() => authService.signInWithGoogle())} disabled={loading}>
              Continue with Google
              <svg className="mg-provider" viewBox="0 0 48 48" aria-hidden="true">
                <path fill="#EA4335" d="M24 9.5c3.6 0 6.8 1.2 9.4 3.7l7-7C36.1 2.4 30.5 0 24 0 14.6 0 6.5 5.4 2.6 13.2l8.1 6.3C12.6 13.7 17.8 9.5 24 9.5Z"/>
                <path fill="#4285F4" d="M46.9 24.5c0-1.6-.1-3.2-.4-4.9H24v9.2h12.9c-.6 3-2.2 5.5-4.8 7.2l7.8 6C44.5 37.8 46.9 31.8 46.9 24.5Z"/>
                <path fill="#FBBC05" d="M10.7 28.5a14.4 14.4 0 0 1 0-9l-8.1-6.3a24 24 0 0 0 0 21.6l8.1-6.3Z"/>
                <path fill="#34A853" d="M24 48c6.5 0 12-2.1 16-5.9l-7.9-6.1c-2.1 1.4-4.8 2.3-8.1 2.3-6.2 0-11.4-4.2-13.3-9.8l-8.1 6.3C6.5 42.6 14.6 48 24 48Z"/>
              </svg>
            </button>
            <button className="mg-apple" type="button" onClick={() => go(() => authService.signInWithApple())} disabled={loading}>
              Continue with Apple
              <svg className="mg-provider" viewBox="0 0 24 24" aria-hidden="true" fill="currentColor">
                <path d="M17.1 12.3c0-2 1.7-3 1.8-3.1-.9-1.4-2.4-1.6-2.9-1.7-1.2-.1-2.4.8-3 .8-.7 0-1.7-.8-2.8-.8-1.4 0-2.7.8-3.4 2.1-1.4 2.4-.4 6 1 7.9.6.9 1.4 2 2.4 1.9 1 0 1.4-.6 2.8-.6 1.4 0 1.8.6 2.9.6 1.1 0 1.7-1 2.3-1.9.8-1 1-2.1 1.1-2.2-.1 0-2.2-.9-2.2-3Zm-1.9-6c.5-.7.9-1.6.8-2.5-.8 0-1.8.6-2.4 1.2-.5.5-1 1.4-.9 2.3.9.1 1.8-.4 2.5-1Z"/>
              </svg>
            </button>
            <button className="mg-second" type="button" onClick={() => setEmail(true)} disabled={loading}>Continue with email</button>
            {/* Guest play removed before the App Store launch (owner, 2026-12-20): an account is needed. */}
          </div>
        )}
        <LegalFooter style={{ marginTop: 12, fontSize: 11, color: '#ede6d5' }} />
        <p className="mg-ver">
          <button type="button" className="mg-link" onClick={() => setContact(true)}>Contact the creator</button>
          {' · '}Version {APP_VERSION}
        </p>
        {contact && <ContactCreator onClose={() => setContact(false)} />}
      </section>
    </main>
  );
}
