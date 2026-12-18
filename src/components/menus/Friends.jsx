// Friends, as in the iPhone app: big tiles for My golf code, Add with a code, Play together and Your friends
// (requests, compare scores, add by email). Same server endpoints as the app.
import { useEffect, useMemo, useState } from "react";
import qrcode from "qrcode-generator";
import { api } from "../../lib/api";
import { parseCode, addByCode } from "../../lib/friendCodes";
import { Page, Tile, TileGrid, Card, Sheet, BigButton, Icon } from "./ui";

export function QRCode({ text, size = 240 }) {
  const svg = useMemo(() => {
    const q = qrcode(0, "M");
    q.addData(text);
    q.make();
    return q.createSvgTag({ cellSize: 4, margin: 0, scalable: true });
  }, [text]);
  return <div className="mm-qr" style={{ width: size, height: size }} dangerouslySetInnerHTML={{ __html: svg }} />;
}

function useMyCode(signedIn) {
  const [code, setCode] = useState(null);
  const [problem, setProblem] = useState(null);
  useEffect(() => {
    if (!signedIn) return;
    api("/api/friends/code").then(setCode).catch(e => setProblem(e.message));
  }, [signedIn]);
  return [code, problem];
}

async function shareInvite(url) {
  const text = "Add me as a friend on MG GOLF: ";
  try {
    if (navigator.share) { await navigator.share({ title: "Golf with me on MG GOLF", text, url }); return null; }
    await navigator.clipboard.writeText(text + url);
    return "Invite link copied. Paste it in a text or email.";
  } catch { return null; }
}

export function MyGolfCode({ signedIn, onAddCode }) {
  const [code, problem] = useMyCode(signedIn);
  const [note, setNote] = useState(null);
  if (!signedIn) return <p className="mm-note" style={{ textAlign: "center", fontSize: 18 }}>Sign in on the Me tab to get your golf code and add friends.</p>;
  const side = Math.max(170, Math.min(window.innerWidth - 80, window.innerHeight - 440, 340));
  return (
    <>
      <Card style={{ textAlign: "center", display: "flex", flexDirection: "column", gap: 10, alignItems: "center" }}>
        <p style={{ fontSize: 22, fontWeight: 800 }}>{code?.name || " "}</p>
        {code ? <QRCode text={code.url} size={side} /> : <div className="mm-qr" style={{ width: side, height: side, color: "#000" }}>{problem || "Loading…"}</div>}
        <p className="mm-note mm-mist">A friend scans this with their phone camera, or with the MG GOLF app.</p>
      </Card>
      {note && <p className="mm-note" style={{ textAlign: "center", fontWeight: 700 }}>{note}</p>}
      {onAddCode && <BigButton icon="scan" onClick={onAddCode}>Add a friend's code</BigButton>}
      {code && <button type="button" className="mm-plain-btn" onClick={async () => setNote(await shareInvite(code.url))}>
        <span style={{ display: "inline-flex", gap: 8, alignItems: "center" }}><Icon name="message" size={20} />Text an invite</span>
      </button>}
    </>
  );
}

/** Type or paste a friend's golf code or invite link (the web has no camera scanner). */
export function AddCodeSheet({ onClose, onJoinRound, initial = "" }) {
  const [text, setText] = useState(initial);
  const [note, setNote] = useState(null);
  const [busy, setBusy] = useState(false);
  const go = async e => {
    e?.preventDefault();
    const t = parseCode(text);
    if (!t) { setNote("That doesn't look like a golf code, invite link or round code."); return; }
    setBusy(true);
    try {
      if (t.kind === "friend") setNote(await addByCode(t.code));
      else if (onJoinRound) { await onJoinRound(t.code); onClose(); return; }
      else setNote("That's a round code. Use Play together > Join a friend's round.");
    } catch (err) { setNote(err.message); }
    setBusy(false);
  };
  return (
    <Sheet title="Add a friend's code" onClose={onClose}>
      <form onSubmit={go} style={{ display: "flex", flexDirection: "column", gap: 12 }}>
        <p className="mm-note">Paste the invite link your friend sent, or type the code under their QR. A round code (like K7Q2) joins their round.</p>
        <input className="mm-input" value={text} onChange={e => setText(e.target.value)} placeholder="Code or invite link" autoCapitalize="none" autoCorrect="off" spellCheck={false} autoFocus />
        <BigButton gold type="submit" disabled={busy || !text.trim()}>{busy ? "Adding…" : "Add"}</BigButton>
        {note && <p className="mm-note" style={{ fontWeight: 700, textAlign: "center" }}>{note}</p>}
      </form>
    </Sheet>
  );
}

/** Play together: your round's code for friends, or join a friend's round (one shared scorecard). */
export function PlayTogetherSheet({ onClose, joinCode, signedIn, onJoinRound }) {
  const [text, setText] = useState("");
  const [note, setNote] = useState(null);
  const [busy, setBusy] = useState(false);
  const join = async e => {
    e.preventDefault();
    const t = parseCode(text);
    if (!t || t.kind !== "join") { setNote("Type the round code from your friend's screen."); return; }
    setBusy(true);
    try { await onJoinRound(t.code); onClose(); } catch (err) { setNote(err.message); setBusy(false); }
  };
  return (
    <Sheet title="Play with friends" onClose={onClose}>
      {joinCode ? (
        <Card style={{ textAlign: "center", display: "flex", flexDirection: "column", alignItems: "center", gap: 10 }}>
          <p style={{ fontSize: 20, fontWeight: 800 }}>Friends join this round</p>
          <QRCode text={`mggolf://join/${joinCode}`} size={200} />
          <p className="mm-code">{joinCode}</p>
          <p className="mm-note mm-mist">They tap Join a friend's round and type this code (or scan it in the app). Up to 4 players; everyone sees one scorecard.</p>
        </Card>
      ) : (
        <p style={{ fontSize: 18, fontWeight: 700, textAlign: "center" }}>
          {signedIn ? "Start keeping score to get a code friends can join." : "Sign in on the Me tab to play a round with friends."}
        </p>
      )}
      {signedIn && (
        <form onSubmit={join} style={{ display: "flex", flexDirection: "column", gap: 10 }}>
          <p className="mm-label">Join a friend's round</p>
          <div className="mm-input-row">
            <input className="mm-input" value={text} onChange={e => setText(e.target.value.toUpperCase())} placeholder="Round code" maxLength={8}
              autoCapitalize="characters" autoCorrect="off" spellCheck={false} style={{ letterSpacing: 3, fontWeight: 800 }} />
            <button className="mm-small-btn" type="submit" disabled={busy || text.trim().length < 4}>{busy ? "…" : "Join"}</button>
          </div>
        </form>
      )}
      {note && <p className="mm-note" style={{ fontWeight: 700, textAlign: "center" }}>{note}</p>}
    </Sheet>
  );
}

/** Your friends: requests, compare scores, add by email, remove or block. */
export function FriendsList() {
  const [links, setLinks] = useState([]);
  const [scores, setScores] = useState([]);
  const [email, setEmail] = useState("");
  const [note, setNote] = useState(null);
  const [problem, setProblem] = useState(null);
  const load = async () => {
    try {
      const [l, s] = await Promise.all([api("/api/friends"), api("/api/friends/scores")]);
      setLinks(l); setScores(s); setProblem(null);
    } catch (e) { setProblem(e.message); }
  };
  useEffect(() => {
    let dead = false;
    Promise.all([api("/api/friends"), api("/api/friends/scores")])
      .then(([l, sc]) => { if (!dead) { setLinks(l); setScores(sc); } })
      .catch(e => { if (!dead) setProblem(e.message); });
    return () => { dead = true; };
  }, []);
  const add = async e => {
    e.preventDefault();
    try {
      const r = await api("/api/friends", { method: "POST", body: { email: email.trim() } });
      setNote(r.status === "accepted" ? "You're now friends." : "Request sent. They'll see it on their Friends screen.");
      setEmail(""); load();
    } catch (err) { setNote(err.message); }
  };
  const act = async (path, method) => { try { await api(path, { method }); } catch { /* reload shows the truth */ } load(); };
  const incoming = links.filter(l => l.incoming);
  const mine = links.filter(l => !l.incoming);
  const ranked = [...scores].sort((a, b) => (a.eighteen?.avg ?? 999) - (b.eighteen?.avg ?? 999));
  return (
    <>
      <Card>
        <h3>Add a friend</h3>
        <form onSubmit={add} className="mm-input-row">
          <input className="mm-input" type="email" value={email} onChange={e => setEmail(e.target.value)} placeholder="Friend's email" autoCapitalize="none" />
          <button className="mm-small-btn" type="submit" disabled={!email.includes("@")}>Add</button>
        </form>
        {note && <p className="mm-note">{note}</p>}
        <p className="mm-note mm-muted">They need an MG GOLF account. Friends compare scores; to play in the same round, use Play together.</p>
      </Card>
      {incoming.length > 0 && (
        <Card>
          <h3>Requests</h3>
          {incoming.map(l => (
            <div key={l.id} style={{ display: "flex", alignItems: "center", gap: 8, padding: "6px 0" }}>
              <span style={{ flex: 1, fontSize: 17 }}>{l.friend.full_name}</span>
              <button className="mm-small-btn" style={{ height: 36 }} onClick={() => act(`/api/friends/${l.id}/accept`, "POST")}>Accept</button>
              <button className="mm-small-btn ghost" style={{ height: 36 }} onClick={() => act(`/api/friends/${l.id}`, "DELETE")}>Decline</button>
            </div>
          ))}
        </Card>
      )}
      <Card>
        <h3>Compare scores</h3>
        {scores.length <= 1 && !links.some(l => l.status === "accepted") && <p className="mm-note mm-muted">Add a friend to compare average and best scores.</p>}
        {ranked.map(s => (
          <div key={s.user_id} style={{ padding: "6px 0" }}>
            <p style={{ fontSize: 17, fontWeight: 800, color: s.me ? "#d4af37" : "#f0ead6" }}>{s.me ? `${s.full_name} (you)` : s.full_name}</p>
            <p style={{ fontSize: 13, color: "#c8d8cc", display: "flex", gap: 14, flexWrap: "wrap" }}>
              {s.eighteen && <span>18: avg {s.eighteen.avg.toFixed(1)} · best {s.eighteen.best} · {s.eighteen.rounds} rds</span>}
              {s.nine && <span>9: avg {s.nine.avg.toFixed(1)} · best {s.nine.best}</span>}
              {!s.eighteen && !s.nine && <span>No full rounds yet</span>}
            </p>
          </div>
        ))}
      </Card>
      {mine.length > 0 && (
        <Card>
          <h3>Friends</h3>
          {mine.map(l => (
            <div key={l.id} style={{ display: "flex", alignItems: "center", gap: 8, padding: "6px 0" }}>
              <span style={{ flex: 1, fontSize: 17 }}>{l.friend.full_name}{l.status === "pending" && <span className="mm-muted" style={{ fontSize: 13 }}> · Invited</span>}</span>
              <button className="mm-small-btn ghost" style={{ height: 34, fontSize: 14 }}
                onClick={() => window.confirm(`Remove ${l.friend.full_name}?`) && act(`/api/friends/${l.id}`, "DELETE")}>Remove</button>
              <button className="mm-small-btn ghost" style={{ height: 34, fontSize: 14 }}
                onClick={() => window.confirm(`Block ${l.friend.full_name}? They can't ask again.`) && act(`/api/friends/${l.id}?block=1`, "DELETE")}>Block</button>
            </div>
          ))}
        </Card>
      )}
      {problem && <p className="mm-note mm-red">{problem}</p>}
    </>
  );
}

/** More > Friends and Me > Friends. */
export function FriendsHome({ title = "Friends", back, onBack, signedIn, joinCode, onJoinRound, initialCode }) {
  const [view, setView] = useState(null);   // code | list
  const [sheet, setSheet] = useState(initialCode ? "add" : null);   // add | together
  const [code] = useMyCode(signedIn);
  const [note, setNote] = useState(null);
  if (view === "code") return (
    <Page title="My golf code" back={title} onBack={() => setView(null)}>
      <MyGolfCode signedIn={signedIn} onAddCode={() => setSheet("add")} />
      {sheet === "add" && <AddCodeSheet onClose={() => setSheet(null)} onJoinRound={onJoinRound} />}
    </Page>
  );
  if (view === "list") return (
    <Page title="Your friends" back={title} onBack={() => setView(null)}><FriendsList /></Page>
  );
  return (
    <Page title={title} back={back} onBack={onBack}>
      {!signedIn ? (
        <Card><h3>Friends need an account</h3><p className="mm-note">Sign in on the Me tab (free) to get your golf code, add friends and play rounds together.</p></Card>
      ) : (
        <>
          <TileGrid>
            <Tile title="My golf code" subtitle="Show your QR" icon="qr" tint="#d4af37" photo="top" onClick={() => setView("code")} />
            <Tile title="Add a code" subtitle="Paste or type it" icon="scan" tint="#22d3ee" photo="bottom" onClick={() => setSheet("add")} />
            <Tile title="Play together" subtitle="One shared scorecard" icon="people" tint="#fb923c" photo="trailing" onClick={() => setSheet("together")} />
            <Tile title="Text an invite" subtitle="Send your link" icon="message" tint="#6ee7b7" photo="leading" onClick={async () => code && setNote(await shareInvite(code.url))} />
          </TileGrid>
          <Tile title="Your friends" subtitle="Requests and their rounds" icon="people" tint="#4ade80" photo="center" height={112} onClick={() => setView("list")} />
          {note && <p className="mm-note" style={{ textAlign: "center", fontWeight: 700 }}>{note}</p>}
        </>
      )}
      {sheet === "add" && <AddCodeSheet onClose={() => setSheet(null)} onJoinRound={onJoinRound} initial={initialCode || ""} />}
      {sheet === "together" && <PlayTogetherSheet onClose={() => setSheet(null)} joinCode={joinCode} signedIn={signedIn} onJoinRound={onJoinRound} />}
    </Page>
  );
}
