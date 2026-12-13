import { useEffect, useState } from "react";
import { api } from "../lib/api";
import { pinAge, resetPin } from "../lib/pins";

// Only these sign-ins can open the admin page (the server checks again; /api/me also says is_admin).
export const ADMIN_EMAILS = ["rpdwpb@gmail.com", "richard@wpbit.com"];
export const isAdmin = (user) => !!user?.is_admin || (!!user?.email && ADMIN_EMAILS.includes(user.email.toLowerCase()));

const TYPE_LABEL = { member: "Member", guest: "Guest" };
const typeBadge = (t) => ({
  fontSize: 12, fontWeight: 800, letterSpacing: "0.05em", textTransform: "uppercase", padding: "2px 8px", borderRadius: 999, marginLeft: 8, verticalAlign: "middle",
  background: t === "member" ? "rgba(212,175,55,0.2)" : t === "guest" ? "rgba(96,165,250,0.18)" : t === "early" ? "rgba(167,139,250,0.18)" : "rgba(255,255,255,0.08)",
  color: t === "member" ? "#d4af37" : t === "guest" ? "#93c5fd" : t === "early" ? "#c4b5fd" : "#7a9e84",
});

function fmtDate(d) {
  if (!d) return "—";
  return new Date(d).toLocaleDateString(undefined, { month: "short", day: "numeric", year: "numeric" });
}

export default function AdminUsers({ onClose }) {
  const [users, setUsers] = useState(null);
  const [error, setError] = useState(null);
  const [q, setQ] = useState("");
  const [type, setType] = useState("all"); // all | member | guest | unknown
  const [pins, setPins] = useState(null);
  const [stats, setStats] = useState(null);

  useEffect(() => {
    api("/api/admin/users").then(setUsers).catch(e => setError(e.message));
    api("/api/pins").then(d => setPins(d.pins)).catch(() => setPins([]));
    api("/api/admin/stats").then(setStats).catch(() => setStats(false));
  }, []);
  const reset = async (hole) => {
    if (!window.confirm(`Put hole ${hole}'s pin back to the middle of the green for everyone?`)) return;
    try { await resetPin(hole); setPins(p => p.filter(x => x.hole !== hole)); } catch (e) { window.alert(`Couldn't reset: ${e.message}`); }
  };

  const count = (t) => (users || []).filter(u => (u.player_type || "unknown") === t).length;
  const shown = (users || []).filter(u =>
    (type === "all" || (u.player_type || "unknown") === type) &&
    (!q || `${u.full_name || ""} ${u.email || ""}`.toLowerCase().includes(q.toLowerCase())));

  return (
    <div style={{flex:1, overflowY:"auto", padding:"1rem 1rem 2rem", background:"#0a1c12", fontFamily:"'Inter',sans-serif", color:"#f0ead6"}}>
      <div style={{display:"flex", alignItems:"center", justifyContent:"space-between", marginBottom:14}}>
        <h2 style={{fontFamily:"'Playfair Display',serif", fontSize:26, color:"#d4af37"}}>Admin · Users</h2>
        <button onClick={onClose}
          style={{fontSize:16, padding:"8px 14px", borderRadius:10, border:"1px solid #2d5a3d", background:"transparent", color:"#c8d8cc", cursor:"pointer"}}>
          Back
        </button>
      </div>

      <div style={{background:"#06140c", border:"2px solid rgba(212,175,55,0.55)", borderRadius:16, padding:"14px", textAlign:"center", marginBottom:14}}>
        <p style={{fontSize:15, fontWeight:800, textTransform:"uppercase", letterSpacing:"0.06em"}}>Total users</p>
        <p style={{fontSize:64, fontWeight:900, color:"#d4af37", lineHeight:1.05}}>{users ? users.length : "…"}</p>
        {users && <p style={{fontSize:15, color:"#c8d8cc"}}>{count("member")} members · {count("guest")} guests{count("unknown") ? ` · ${count("unknown")} not answered yet` : ""}</p>}
        {users && <p style={{fontSize:15, color:"#c8d8cc"}}>{users.filter(u => u.early_user).length} early users · {users.filter(u => !u.early_user).length} new sign-ups since Dec 13</p>}
      </div>

      <a href="/build/" target="_blank" rel="noopener"
        style={{display:"block", textDecoration:"none", background:"rgba(255,255,255,0.05)", border:"0.5px solid rgba(212,175,55,0.45)", borderRadius:14, padding:"12px 14px", marginBottom:14, color:"#f0ead6"}}>
        <p style={{fontSize:15, fontWeight:800, color:"#d4af37", letterSpacing:"0.04em"}}>📱 APP PROGRESS ›</p>
        <p style={{fontSize:13, color:"#c8d8cc"}}>iPhone 3D graphics upgrades (%), change lists, TestFlight builds and what waits for "recode".</p>
      </a>

      <WeeklyTrend stats={stats} />

      <div style={{background:"rgba(255,255,255,0.05)", border:"0.5px solid rgba(212,175,55,0.45)", borderRadius:14, padding:"12px 14px", marginBottom:14}}>
        <p style={{fontSize:15, fontWeight:800, color:"#d4af37", letterSpacing:"0.04em", marginBottom:4}}>📍 PIN POSITIONS</p>
        <p style={{fontSize:13, color:"#c8d8cc", marginBottom:8}}>
          To move a pin: on that hole's screen, tap <b>📍 Set pin</b> while standing at the cup. Holes not listed use the middle of the green.
        </p>
        {pins === null ? <p style={{fontSize:14, color:"#7a9e84"}}>Loading…</p>
          : pins.length === 0 ? <p style={{fontSize:14, color:"#7a9e84"}}>No pins set yet.</p>
          : pins.map(p => (
            <div key={p.hole} style={{display:"flex", alignItems:"center", justifyContent:"space-between", gap:8, padding:"6px 0", borderTop:"0.5px solid rgba(255,255,255,0.08)"}}>
              <span style={{fontSize:15}}><b>Hole {p.hole}</b> <span style={{color:"#c8d8cc", fontSize:13}}>· {pinAge(p.set_at)} {new Date(p.set_at).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" })}{p.accuracy_m ? ` · ±${Math.round(p.accuracy_m * 1.094)} yds` : ""}</span></span>
              <button onClick={() => reset(p.hole)} style={{fontSize:13, padding:"5px 10px", borderRadius:8, border:"1px solid #2d5a3d", background:"transparent", color:"#c8d8cc", cursor:"pointer"}}>Reset</button>
            </div>
          ))}
      </div>

      <input type="text" placeholder="Search name or email" value={q} onChange={e => setQ(e.target.value)}
        style={{width:"100%", fontSize:17, padding:"12px 14px", borderRadius:12, marginBottom:12}} />

      <div style={{display:"flex", gap:6, marginBottom:12, flexWrap:"wrap"}}>
        {[["all", "All"], ["member", "Members"], ["guest", "Guests"], ["unknown", "Not answered"]].map(([k, label]) => (
          <button key={k} onClick={() => setType(k)}
            style={{fontSize:14, padding:"7px 12px", borderRadius:999, cursor:"pointer", border:"1px solid #2d5a3d",
              background: type === k ? "#d4af37" : "transparent", color: type === k ? "#0a1c12" : "#c8d8cc", fontWeight:700}}>
            {label}
          </button>
        ))}
      </div>

      {error && <p style={{color:"#f87171", fontSize:16, marginBottom:12}}>Couldn't load users: {error}</p>}
      {users && users.length > 0 && shown.length === 0 && <p style={{color:"#c8d8cc", fontSize:16}}>No matches.</p>}

      <div style={{display:"flex", flexDirection:"column", gap:8}}>
        {shown.map((u, i) => (
          <div key={u.id} style={{background:"rgba(255,255,255,0.05)", border:"0.5px solid rgba(255,255,255,0.1)", borderRadius:12, padding:"12px 14px"}}>
            <p style={{fontSize:18, fontWeight:700}}>
              <span style={{color:"#7a9e84", marginRight:8}}>{shown.length - i}.</span>{u.full_name || "—"}
              <span style={typeBadge(u.player_type)}>{TYPE_LABEL[u.player_type] || "Not answered"}</span>
              {u.is_admin && <span style={typeBadge("admin")}>Admin</span>}
              {u.early_user && !u.is_admin && <span style={typeBadge("early")}>Early user</span>}
            </p>
            <p style={{fontSize:15, color:"#c8d8cc", wordBreak:"break-all"}}>{u.email}</p>
            <p style={{fontSize:13, color:"#7a9e84", marginTop:4}}>
              Joined {fmtDate(u.created_at)} · Last sign-in {fmtDate(u.updated_at)}
            </p>
          </div>
        ))}
      </div>
    </div>
  );
}

// Weekly players and rounds (admins left out by the server), early users vs new sign-ups since Dec 13.
function WeeklyTrend({ stats }) {
  const weeks = stats?.weekly_trend || [];
  const box = {background:"rgba(255,255,255,0.05)", border:"0.5px solid rgba(212,175,55,0.45)", borderRadius:14, padding:"12px 14px", marginBottom:14};
  const cell = {padding:"4px 6px", textAlign:"right", fontVariantNumeric:"tabular-nums"};
  const fmt = (w) => new Date(`${w}T12:00:00Z`).toLocaleDateString(undefined, { month: "short", day: "numeric" });
  const max = Math.max(1, ...weeks.map(w => w.active_players + w.guest_rounds));
  return (
    <div style={box}>
      <p style={{fontSize:15, fontWeight:800, color:"#d4af37", letterSpacing:"0.04em", marginBottom:4}}>📈 WEEKLY TREND</p>
      <p style={{fontSize:13, color:"#c8d8cc", marginBottom:8}}>Players and rounds each week (Monday start). Admins aren't counted. Early users signed up before Dec 13; new = since then.</p>
      {stats === null ? <p style={{fontSize:14, color:"#7a9e84"}}>Loading…</p>
        : !weeks.length ? <p style={{fontSize:14, color:"#7a9e84"}}>No rounds yet.</p>
        : <div style={{overflowX:"auto"}}><table style={{width:"100%", borderCollapse:"collapse", fontSize:13.5}}>
          <thead><tr style={{color:"#7a9e84", fontSize:12}}>
            <th style={{...cell, textAlign:"left"}}>Week</th><th style={cell}>Players<br/>early · new</th><th style={cell}>Rounds<br/>early · new</th><th style={cell}>Guest<br/>rounds</th><th style={cell}>Sign-<br/>ups</th><th style={{...cell, width:"30%"}}></th>
          </tr></thead>
          <tbody>{weeks.map(w => (
            <tr key={w.week} style={{borderTop:"0.5px solid rgba(255,255,255,0.08)"}}>
              <td style={{...cell, textAlign:"left"}}>{fmt(w.week)}</td>
              <td style={cell}>{w.active_early_users} · <b style={{color:"#d4af37"}}>{w.active_new_users}</b></td>
              <td style={cell}>{w.rounds_early_users} · <b style={{color:"#d4af37"}}>{w.rounds_new_users}</b></td>
              <td style={cell}>{w.guest_rounds}</td>
              <td style={cell}>{w.signups}</td>
              <td style={cell}><div style={{height:8, borderRadius:4, background:"rgba(255,255,255,0.08)", overflow:"hidden"}}>
                <i style={{display:"block", height:"100%", width:`${(w.active_players + w.guest_rounds) / max * 100}%`, background:"#d4af37"}} /></div></td>
            </tr>
          ))}</tbody>
        </table></div>}
    </div>
  );
}
