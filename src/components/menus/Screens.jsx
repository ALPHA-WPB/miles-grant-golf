// The More and Me tabs and the screens behind their tiles, laid out like the iPhone app
// (ios/MilesGrantGolf/RoundScreens.swift MoreScreen, MeScreen.swift, AccountScreens.swift, InfoScreens.swift).
import { useEffect, useState } from "react";
import { api } from "../../lib/api";
import { authService } from "../../services/authService";
import { useOption, APP_MODE_INFO, TOURNAMENT_INFO, showIndex } from "../../lib/prefs";
import { estimateHandicap, cardsFromHistory } from "../../lib/handicap";
import { GLOSSARY, RULES } from "../../lib/learnText";
import { Page, Tile, TileGrid, Card, Toggle, Segmented, Row, Sheet, BigButton, Icon } from "./ui";
import { FriendsHome, MyGolfCode, AddCodeSheet } from "./Friends";
import Leaderboard from "../Leaderboard";
import About from "../About";
import { PrivacyTerms } from "../PrivacyTerms";
import ContactCreator from "../ContactCreator";
import AdminUsers from "../AdminUsers";

const DISCLAIMER = "Unofficial app. Not affiliated with Miles Grant Country Club.";
const isRelay = e => !!e && e.endsWith("privaterelay.appleid.com");
const initials = name => (name || "").split(" ").filter(Boolean).slice(0, 2).map(p => p[0]).join("").toUpperCase() || "⛳";
const typeLabel = t => ({ all18: "18 holes", front9: "Front 9", back9: "Back 9", nine: "9 holes" }[t] || "Round");
const when = s => { const d = new Date(s && !/Z|[+-]\d\d:?\d\d$/.test(s) ? s.replace(" ", "T") + "Z" : s); return isNaN(d) ? "" : d.toLocaleString([], { dateStyle: "medium", timeStyle: "short" }); };

// ── Shared cards ───────────────────────────────────────────

function ModeCard() {
  const [mode, setMode] = useOption("appMode");
  return (
    <Card>
      <h3>Simple or Pro</h3>
      <Segmented label="App mode" value={mode} onChange={m => { setMode(m); }} options={[["simple", "Simple"], ["pro", "Pro"]]} />
      <p className="mm-icon-label" style={{ opacity: mode === "simple" ? 1 : 0.7 }}><Icon name="glossary" size={20} color="#d4af37" />{APP_MODE_INFO.simple}</p>
      <p className="mm-icon-label" style={{ opacity: mode === "simple" ? 0.7 : 1 }}><Icon name="map" size={20} color="#d4af37" />{APP_MODE_INFO.pro}</p>
    </Card>
  );
}

function TournamentCard() {
  const [on, setOn] = useOption("tournamentMode");
  return (
    <Card>
      <Toggle label="Tournament mode" checked={on} onChange={setOn} note={TOURNAMENT_INFO} />
    </Card>
  );
}

// ── Round history ──────────────────────────────────────────

function RoundDetail({ round, holes, onBack }) {
  const byHole = Object.fromEntries(round.holes.map(h => [h.hole, h]));
  const played = holes.filter(h => byHole[h.number]?.strokes);
  const par = played.reduce((s, h) => s + h.par, 0);
  const diff = round.total - par;
  const putts = round.holes.reduce((s, h) => s + (h.putts || 0), 0);
  return (
    <Page title={typeLabel(round.round_type)} back="History" onBack={onBack}>
      <Card style={{ textAlign: "center" }}>
        <p className="mm-mist">{when(round.end_time || round.start_time)}</p>
        <p style={{ font: "900 56px 'Playfair Display',Georgia,serif", color: "#d4af37", lineHeight: 1.1 }}>{round.total}</p>
        <p style={{ fontSize: 18, fontWeight: 700, color: diff < 0 ? "#4ade80" : diff > 0 ? "#f87171" : "#f0ead6" }}>
          {diff === 0 ? "Even par" : diff > 0 ? `+${diff} over par` : `${diff} under par`}{putts ? ` · ${putts} putts` : ""}
        </p>
      </Card>
      <div className="mm-list">
        {played.map(h => {
          const s = byHole[h.number].strokes, d = s - h.par;
          return (
            <div key={h.number} className="mm-row" style={{ cursor: "default" }}>
              <span style={{ width: 34, color: "#d4af37", fontWeight: 800 }}>{h.number}</span>
              <span className="mm-row-label mm-mist" style={{ fontSize: 15 }}>Par {h.par}{byHole[h.number].putts ? ` · ${byHole[h.number].putts} putts` : ""}</span>
              <span style={{ fontWeight: 900, fontSize: 19 }}>{s}</span>
              <span style={{ width: 34, textAlign: "right", fontWeight: 700, color: d < 0 ? "#4ade80" : d === 0 ? "#c8d8cc" : d === 1 ? "#fbbf24" : "#f87171" }}>{d === 0 ? "E" : d > 0 ? `+${d}` : d}</span>
            </div>
          );
        })}
      </div>
    </Page>
  );
}

function History({ signedIn, holes, back, onBack, onCreateAccount }) {
  const [rounds, setRounds] = useState(null);
  const [problem, setProblem] = useState(null);
  const [open, setOpen] = useState(null);
  useEffect(() => {
    if (!signedIn) return;
    api("/api/rounds/history?limit=100").then(setRounds).catch(e => setProblem(e.message));
  }, [signedIn]);
  if (open) return <RoundDetail round={open} holes={holes} onBack={() => setOpen(null)} />;
  return (
    <Page title="Round history" back={back} onBack={onBack}>
      {!signedIn ? (
        <Card>
          <h3>Save your rounds</h3>
          <p className="mm-note">Create a free account to save your rounds here and join the leaderboard.</p>
          {onCreateAccount && <div style={{ marginTop: 12 }}><BigButton gold onClick={onCreateAccount}>Create account</BigButton></div>}
        </Card>
      ) : problem ? <p className="mm-note mm-red">{problem}</p>
        : !rounds ? <p className="mm-note mm-mist" style={{ textAlign: "center" }}>Loading…</p>
        : rounds.length === 0 ? <p className="mm-note mm-mist" style={{ textAlign: "center" }}>No completed rounds yet.</p>
        : (
          <div className="mm-list">
            {rounds.map(r => (
              <button key={r.id} type="button" className="mm-row" onClick={() => setOpen(r)}>
                <span className="mm-row-label">
                  <span style={{ display: "block", fontSize: 17, fontWeight: 800 }}>{typeLabel(r.round_type)}</span>
                  <span className="mm-mist" style={{ fontSize: 14, fontWeight: 500 }}>{when(r.end_time || r.start_time)}</span>
                </span>
                <span style={{ fontSize: 22, fontWeight: 900, color: "#d4af37" }}>{r.total}</span>
                <Icon name="chevron" size={16} color="rgba(200,216,204,0.6)" />
              </button>
            ))}
          </div>
        )}
    </Page>
  );
}

// ── Handicap ───────────────────────────────────────────────

function Handicap({ signedIn, holes, back, onBack, onSettings }) {
  const [index, setIndex] = useOption("handicapIndex");
  const [loaded, setLoaded] = useState(undefined);
  const [problem, setProblem] = useState(null);
  useEffect(() => {
    if (!signedIn) return;
    api("/api/rounds/history?limit=60")
      .then(rs => setLoaded(estimateHandicap(cardsFromHistory(rs), holes, index)))
      .catch(e => { setProblem(e.message); setLoaded(null); });
  }, [signedIn]);   // eslint-disable-line react-hooks/exhaustive-deps
  const est = signedIn ? loaded : null;
  return (
    <Page title="Handicap" back={back} onBack={onBack}>
      <Card style={{ textAlign: "center", display: "flex", flexDirection: "column", gap: 6, alignItems: "center" }}>
        <p style={{ fontSize: 17, fontWeight: 700, color: "#c8d8cc" }}>Your estimated handicap</p>
        {est ? (
          <>
            <p style={{ font: "900 64px Inter,sans-serif", color: "#d4af37", lineHeight: 1 }}>{showIndex(est.index)}</p>
            <p>Best {est.used} of your last {est.of} scores</p>
            {index !== est.index
              ? <div style={{ width: "100%", marginTop: 6 }}><BigButton gold onClick={() => setIndex(est.index)}>Use {showIndex(est.index)} for net scores</BigButton></div>
              : <p style={{ color: "#4ade80", fontWeight: 700 }}>✓ Used for your net scores</p>}
          </>
        ) : est === undefined ? <p className="mm-mist">Working it out…</p> : (
          <>
            <p style={{ font: "900 44px Inter,sans-serif", color: "#d4af37" }}>Not yet</p>
            <p>{signedIn ? "Play 3 rounds of 18 holes (or 6 nines) to see an estimate." : "Sign in so your rounds are saved, then play 3 rounds of 18 (or 6 nines)."}</p>
          </>
        )}
        {problem && <p className="mm-note mm-red">{problem}</p>}
      </Card>
      <Card>
        <h3>How it works</h3>
        <p className="mm-note">Worked out the World Handicap System way from your most recent 20 scores: each hole counts at most a double bogey plus your strokes, then the average of your best scores. Two nines count as one round.</p>
        <p className="mm-note mm-mist">Unofficial. The app doesn't have the course's rating and slope yet, so it uses par and a slope of 113. An official index comes from posting scores with GHIN.</p>
        <a href="https://www.ghin.com" target="_blank" rel="noreferrer" className="mm-plain-btn" style={{ display: "inline-flex", gap: 8, alignItems: "center", marginTop: 8, textDecoration: "none" }}>
          <Icon name="link" size={18} />Post official scores at GHIN
        </a>
      </Card>
      <button type="button" className="mm-plain-btn" onClick={onSettings} style={{ display: "inline-flex", gap: 8, alignItems: "center", alignSelf: "center" }}>
        <Icon name="pencil" size={18} />Type your own index instead
      </button>
    </Page>
  );
}

// ── Settings ───────────────────────────────────────────────

const TEES = [["champ", "Blue", "#1e3a5f", "#60a5fa"], ["mens", "White", "#3a3a3a", "#f0f0f0"], ["womens", "Red", "#5a1a1a", "#f87171"]];

export function TeePicker({ tee, onTee }) {
  return (
    <div style={{ display: "flex", gap: 8 }}>
      {TEES.map(([k, l, bg, fg]) => (
        <button key={k} type="button" onClick={() => onTee(k)} aria-pressed={tee === k}
          style={{ flex: 1, padding: "14px 0", borderRadius: 12, fontSize: 18, fontWeight: 800, cursor: "pointer", fontFamily: "'Inter',sans-serif",
            background: tee === k ? bg : "rgba(255,255,255,0.04)", color: tee === k ? fg : "#c8d8cc",
            border: tee === k ? `2px solid ${fg}` : "1px solid rgba(255,255,255,0.3)" }}>{l}</button>
      ))}
    </div>
  );
}

function Settings({ back, onBack, tee, onTee }) {
  const [index, setIndex] = useOption("handicapIndex");
  const [autoFly, setAutoFly] = useOption("autoFly");
  const [voice, setVoice] = useOption("voice");
  const [lowGfx, setLowGfx] = useOption("lowGfx");
  const [tournament, setTournament] = useOption("tournamentMode");
  const [text, setText] = useState(index == null ? "" : showIndex(index));
  const save = () => {
    const raw = text.trim().replace(",", ".");
    if (!raw) { setIndex(null); return; }
    const plus = raw.startsWith("+");
    const v = Number(plus ? raw.slice(1) : raw);
    if (!isFinite(v)) { setText(index == null ? "" : showIndex(index)); return; }
    const c = Math.round(Math.min(Math.max(plus ? -v : v, -10), 54) * 10) / 10;
    setIndex(c); setText(showIndex(c));
  };
  return (
    <Page title="Settings" back={back} onBack={onBack}>
      <p className="mm-label">Your tees</p>
      <Card><TeePicker tee={tee} onTee={onTee} /></Card>
      <p className="mm-label">Handicap</p>
      <Card>
        <div style={{ display: "flex", alignItems: "center", gap: 12 }}>
          <span className="mm-toggle-label">Handicap index</span>
          <input className="mm-input" style={{ width: 100, textAlign: "right" }} inputMode="decimal" placeholder="None" value={text}
            onChange={e => setText(e.target.value)} onBlur={save} onKeyDown={e => e.key === "Enter" && e.currentTarget.blur()} aria-label="Handicap index" />
        </div>
        {index != null && <button type="button" className="mm-plain-btn mm-red" style={{ color: "#f87171", marginTop: 6 }} onClick={() => { setIndex(null); setText(""); }}>Clear handicap</button>}
        <p className="mm-note mm-muted">Used for net scores, with each hole's handicap rating. Kept in this browser. For a plus handicap, type a minus sign (e.g. -1.2).</p>
      </Card>
      <ModeCard />
      <p className="mm-label">Settings</p>
      <Card>
        <Toggle label="Play fly-through when a hole opens" checked={autoFly} onChange={setAutoFly} note="At most once a week on each hole. The FLY button plays it any time." />
        <Toggle label="Voice" checked={voice} onChange={setVoice} note="Says how far each measured shot went and what's left to the pin." />
        <Toggle label="Lighter 3D graphics" checked={lowGfx} onChange={setLowGfx} note="Simpler 3D course for older phones. Uses less memory." />
        <Toggle label="Tournament mode" checked={tournament} onChange={setTournament} note={TOURNAMENT_INFO} />
      </Card>
      <p className="mm-note mm-muted" style={{ textAlign: "center" }}>{DISCLAIMER}</p>
    </Page>
  );
}

// ── Learn ──────────────────────────────────────────────────

function Glossary({ onBack }) {
  const [q, setQ] = useState("");
  const list = q ? GLOSSARY.filter(([t, d]) => (t + " " + d).toLowerCase().includes(q.toLowerCase())) : GLOSSARY;
  return (
    <Page title="Golf glossary" back="Learn" onBack={onBack}>
      <input className="mm-input" type="search" placeholder="Search golf words" value={q} onChange={e => setQ(e.target.value)} />
      <div className="mm-list">
        {list.map(([t, d]) => <div key={t} className="mm-term"><b>{t}</b><span>{d}</span></div>)}
        {list.length === 0 && <div className="mm-term"><span className="mm-mist">No matches.</span></div>}
      </div>
    </Page>
  );
}

function Rules({ onBack }) {
  return (
    <Page title="Rules of golf" back="Learn" onBack={onBack}>
      <p className="mm-note mm-mist">A plain-English summary of the main rules. The Rules of Golf are written and kept by the R&amp;A and the USGA together; this summary follows the current edition (2023, updated every four years). For the full rules, use the official site.</p>
      <a href="https://www.usga.org/rules" target="_blank" rel="noreferrer" className="mm-plain-btn" style={{ display: "inline-flex", gap: 8, alignItems: "center", textDecoration: "none" }}>
        <Icon name="link" size={18} />Official Rules of Golf (USGA)
      </a>
      {RULES.map(([t, d]) => (
        <Card key={t}><p style={{ fontSize: 18, fontWeight: 800, color: "#d4af37" }}>{t}</p><p className="mm-note" style={{ fontSize: 16 }}>{d}</p></Card>
      ))}
      <p className="mm-note mm-muted">The club may have its own local rules; check the scorecard or the pro shop.</p>
    </Page>
  );
}

function Learn({ back, onBack, onShowInstructions }) {
  const [view, setView] = useState(null);
  const [privacy, setPrivacy] = useState(false);
  const [contact, setContact] = useState(false);
  if (view === "glossary") return <Glossary onBack={() => setView(null)} />;
  if (view === "rules") return <Rules onBack={() => setView(null)} />;
  return (
    <Page title="Learn" back={back} onBack={onBack}>
      <div className="mm-list">
        <Row icon="glossary" label="Golf glossary" onClick={() => setView("glossary")} />
        <Row icon="book" label="Rules of golf" onClick={() => setView("rules")} />
      </div>
      <div className="mm-list">
        <Row icon="hand" label="Privacy & Terms" onClick={() => setPrivacy(true)} />
        <Row icon="mail" label="Contact the creator" onClick={() => setContact(true)} />
        {onShowInstructions && <Row icon="sparkle" label="How it works" onClick={onShowInstructions} />}
      </div>
      {privacy && <PrivacyTerms onClose={() => setPrivacy(false)} />}
      {contact && <ContactCreator onClose={() => setContact(false)} />}
    </Page>
  );
}

function Accessibility({ back, onBack }) {
  return (
    <Page title="Accessibility" back={back} onBack={onBack}>
      <ModeCard />
      <p className="mm-note mm-mist">Larger text: the app follows your browser's text size (pinch to zoom, or your phone's text size settings).</p>
    </Page>
  );
}

// ── More ───────────────────────────────────────────────────

const MORE_TITLES = { round: "This round", history: "Round history", leaders: "Leaderboard", friends: "Friends", learn: "Learn", access: "Accessibility", about: "About" };

/** More tab: big picture tiles (This round when a hole is open, History, Leaders, Friends, Learn, Accessibility, About,
 *  Opening screen). `ctx` carries what the screens need from the play screen. */
export function MoreScreen({ ctx, section, onSection }) {
  const back = () => onSection(null);
  const t = MORE_TITLES[section];
  switch (section) {
    case "round": return <Page title={t} back="More" onBack={back}>{ctx.thisRound}</Page>;
    case "history": return <History signedIn={ctx.signedIn} holes={ctx.holes} back="More" onBack={back} onCreateAccount={ctx.onExitGuest} />;
    case "leaders": return <Page title={t} back="More" onBack={back} pad={false}><Leaderboard /></Page>;
    case "friends": return <FriendsHome back="More" onBack={back} signedIn={ctx.signedIn} joinCode={ctx.joinCode} onJoinRound={ctx.onJoinRound} initialCode={ctx.initialCode} />;
    case "learn": return <Learn back="More" onBack={back} onShowInstructions={ctx.onShowInstructions} />;
    case "access": return <Accessibility back="More" onBack={back} />;
    case "about": return <Page title={t} back="More" onBack={back} pad={false}><About /></Page>;
    default: break;
  }
  return (
    <Page>
      <h1 className="mm-h1">More</h1>
      <TileGrid>
        {ctx.inRound && <Tile title="This round" subtitle="Shots and finish" icon="checkered" tint="#4ade80" photo="top" onClick={() => onSection("round")} />}
        <Tile title="Round history" subtitle="Every round" icon="clock" tint="#d4af37" photo="bottomLeading" onClick={() => onSection("history")} />
        <Tile title="Leaderboard" subtitle="Best rounds" icon="trophy" tint="#facc15" photo="topTrailing" onClick={() => onSection("leaders")} />
        <Tile title="Friends" subtitle="Add and play together" icon="people" tint="#22d3ee" photo="bottom" onClick={() => onSection("friends")} />
        <Tile title="Learn" subtitle="Glossary and rules" icon="book" tint="#fb923c" photo="leading" onClick={() => onSection("learn")} />
        <Tile title="Accessibility" subtitle="Simple or Pro mode" icon="access" tint="#c084fc" photo="center" onClick={() => onSection("access")} />
        <Tile title="About" subtitle="Version and what's new" icon="info" tint="#6ee7b7" photo="trailing" onClick={() => onSection("about")} />
        <Tile title="Opening screen" subtitle="Back to the start" icon="house" tint="#d4af37" photo="bottomTrailing" onClick={ctx.onOpening} />
      </TileGrid>
    </Page>
  );
}

// ── Me ─────────────────────────────────────────────────────

function EditSheet({ user, onClose, onUser }) {
  const [name, setName] = useState(user.full_name || "");
  const [saving, setSaving] = useState(false);
  const [problem, setProblem] = useState(null);
  const saveName = async e => {
    e?.preventDefault();
    setSaving(true); setProblem(null);
    try { const r = await api("/api/me/name", { method: "PUT", body: { name } }); onUser(r.user); }
    catch (err) { setProblem(err.message); }
    setSaving(false);
  };
  const setType = async t => {
    try { await api("/api/me/player-type", { method: "PUT", body: { playerType: t } }); onUser({ ...user, player_type: t }); }
    catch (err) { setProblem(err.message); }
  };
  return (
    <Sheet title="Edit" onClose={onClose}>
      <p className="mm-label">Your name</p>
      <form onSubmit={saveName} className="mm-input-row">
        <input className="mm-input" value={name} onChange={e => setName(e.target.value)} maxLength={40} autoComplete="name" placeholder="Your name" />
        {name.trim() !== (user.full_name || "") && <button className="mm-small-btn" type="submit" disabled={saving || !name.trim()}>{saving ? "Saving…" : "Save"}</button>}
      </form>
      <p className="mm-note mm-muted">Shown to friends, on shared scorecards and on the leaderboard.</p>
      <p className="mm-label">Email</p>
      <Card style={{ padding: "12px 14px" }}><p style={{ wordBreak: "break-all" }}>{user.email}</p></Card>
      <p className="mm-note mm-muted">Your email comes from how you signed in.</p>
      <p className="mm-label">About you</p>
      <Segmented label="I'm a" value={user.player_type || ""} onChange={setType} options={[["member", "Club member"], ["guest", "Guest"]]} />
      {problem && <p className="mm-note mm-red">{problem}</p>}
    </Sheet>
  );
}

const ME_TITLES = { history: "Round history", friends: "Friends", code: "My golf code", handicap: "Handicap", settings: "Settings", admin: "Admin" };

/** Me tab: who you are (Edit at the top right), Simple or Pro, Tournament mode, big tiles, Opening screen, Sign out,
 *  then Delete account at the very bottom with a clear warning. */
export function MeScreen({ ctx, section, onSection }) {
  const { user, signedIn } = ctx;
  const [editing, setEditing] = useState(false);
  const [confirmDelete, setConfirmDelete] = useState(false);
  const [deleting, setDeleting] = useState(false);
  const [deleteProblem, setDeleteProblem] = useState(null);
  const [addCode, setAddCode] = useState(false);
  const [index] = useOption("handicapIndex");
  const back = () => onSection(null);
  switch (section) {
    case "history": return <History signedIn={signedIn} holes={ctx.holes} back="Me" onBack={back} onCreateAccount={ctx.onExitGuest} />;
    case "friends": return <FriendsHome back="Me" onBack={back} signedIn={signedIn} joinCode={ctx.joinCode} onJoinRound={ctx.onJoinRound} />;
    case "code": return (
      <Page title="My golf code" back="Me" onBack={back}>
        <MyGolfCode signedIn={signedIn} onAddCode={() => setAddCode(true)} />
        {addCode && <AddCodeSheet onClose={() => setAddCode(false)} onJoinRound={ctx.onJoinRound} />}
      </Page>
    );
    case "handicap": return <Handicap signedIn={signedIn} holes={ctx.holes} back="Me" onBack={back} onSettings={() => onSection("settings")} />;
    case "settings": return <Settings back="Me" onBack={back} tee={ctx.tee} onTee={ctx.onTee} />;
    case "admin": return <Page title="Admin" back="Me" onBack={back} pad={false}><AdminUsers onClose={back} /></Page>;
    default: break;
  }
  const del = async () => {
    setDeleting(true); setDeleteProblem(null);
    try { await api("/api/me", { method: "DELETE" }); window.location.replace("/"); }
    catch (e) { setDeleteProblem(e.message); setDeleting(false); setConfirmDelete(false); }
  };
  const name = user?.full_name?.trim() || "";
  return (
    <Page>
      <div style={{ display: "flex", alignItems: "center" }}>
        <h1 className="mm-h1" style={{ flex: 1 }}>Me</h1>
        {signedIn && <button type="button" className="mm-plain-btn" style={{ fontSize: 18 }} onClick={() => setEditing(true)}>Edit</button>}
      </div>
      {signedIn ? (
        <Card>
          <div className="mm-me-head">
            <div className="mm-avatar" aria-hidden="true">{initials(name || user.email)}</div>
            <div style={{ minWidth: 0 }}>
              <p className="mm-me-name">{name || "Golfer"}</p>
              {!isRelay(user.email) && <p className="mm-me-email">{user.email}</p>}
              {!name && <button type="button" className="mm-plain-btn" onClick={() => setEditing(true)}>Add your name</button>}
              {user.player_type && <span className="mm-badge">{user.player_type === "member" ? "Club member" : "Guest"}</span>}
            </div>
          </div>
        </Card>
      ) : (
        <Card>
          <h3 style={{ fontSize: 22 }}>Sign in</h3>
          <p className="mm-note mm-mist">Playing as a guest: nothing is saved. A free account (same account as the MG GOLF iPhone app) saves your rounds, puts you on the leaderboard and lets you add friends.</p>
          <div style={{ marginTop: 12 }}><BigButton gold onClick={ctx.onExitGuest}>Sign in or create account</BigButton></div>
        </Card>
      )}
      <ModeCard />
      <TournamentCard />
      <TileGrid>
        {signedIn && <Tile title="Round history" subtitle="Every round" icon="clock" tint="#d4af37" photo="bottomLeading" onClick={() => onSection("history")} />}
        {signedIn && <Tile title="Friends" subtitle="Add and play together" icon="people" tint="#22d3ee" photo="top" onClick={() => onSection("friends")} />}
        {signedIn && <Tile title="My golf code" subtitle="QR for friends" icon="qr" tint="#ffffff" photo="trailing" onClick={() => onSection("code")} />}
        <Tile title="Handicap" subtitle={index != null ? `Index ${showIndex(index)}` : "Estimate yours"} icon="chart" tint="#6ee7b7" photo="leading" onClick={() => onSection("handicap")} />
        <Tile title="Settings" subtitle="Tees, voice, modes" icon="gear" tint="#fb923c" photo="bottom" onClick={() => onSection("settings")} />
        {ctx.isAdmin && <Tile title="Admin" subtitle="Members, usage, pins" icon="bars" tint="#facc15" photo="center" onClick={() => onSection("admin")} />}
      </TileGrid>
      <BigButton icon="house" onClick={ctx.onOpening}>Opening screen</BigButton>
      {signedIn && <BigButton onClick={() => authService.signOut()}>Sign out</BigButton>}
      <p className="mm-note mm-mist" style={{ textAlign: "center" }}>{DISCLAIMER}</p>
      {signedIn && (
        <div style={{ marginTop: 10 }}>
          <button type="button" className="mm-danger" onClick={() => setConfirmDelete(true)} disabled={deleting}>{deleting ? "Deleting…" : "Delete account"}</button>
          {deleteProblem && <p className="mm-note mm-red">{deleteProblem}</p>}
        </div>
      )}
      {editing && <EditSheet user={user} onClose={() => setEditing(false)} onUser={ctx.onUser} />}
      {confirmDelete && (
        <Sheet title="Delete your account?" onClose={() => setConfirmDelete(false)}>
          <p style={{ fontSize: 17, lineHeight: 1.45 }}>This fully deletes your MG GOLF account and ALL of its data: your rounds, scores, shots, friends and settings. It can't be undone.</p>
          <button type="button" className="mm-danger" style={{ background: "#b91c1c", color: "#fff", border: "none", height: 54, fontSize: 18 }} onClick={del} disabled={deleting}>
            {deleting ? "Deleting…" : "Delete everything"}
          </button>
          <BigButton onClick={() => setConfirmDelete(false)}>Keep my account</BigButton>
        </Sheet>
      )}
    </Page>
  );
}

export { ME_TITLES };
