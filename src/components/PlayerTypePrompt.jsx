import { useState } from "react";
import { api } from "../lib/api";

// Asked once of accounts that haven't said yet (Google/Apple sign-ups, and accounts made before 2026-12-13).
// The email sign-up form asks the same question itself.
const btn = (on) => ({
  flex: 1, minHeight: 52, borderRadius: 12, fontSize: 18, fontWeight: 800, cursor: "pointer",
  border: `1px solid ${on ? "#efd099" : "rgba(234,226,204,0.4)"}`, background: on ? "#efd099" : "rgba(29,37,26,0.8)", color: on ? "#1a1f14" : "#fcf8ef",
});

export default function PlayerTypePrompt({ onDone }) {
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");

  async function pick(type) {
    setBusy(true); setErr("");
    try {
      await api("/api/me/player-type", { method: "PUT", body: { playerType: type } });
      onDone(type);
    } catch (e) {
      setErr(e.message || "Couldn't save. Try again.");
      setBusy(false);
    }
  }

  return (
    <div role="dialog" aria-modal="true" aria-labelledby="mg-pt-title"
      style={{position:"fixed", inset:0, zIndex:3000, background:"rgba(0,0,0,0.6)", display:"flex", alignItems:"center", justifyContent:"center", padding:20}}>
      <div style={{width:"min(100%, 380px)", background:"#0a1c12", border:"1px solid rgba(212,175,55,0.55)", borderRadius:18, padding:"22px 18px", color:"#f0ead6", fontFamily:"'Inter',sans-serif", textAlign:"center"}}>
        <h2 id="mg-pt-title" style={{fontFamily:"'Playfair Display',serif", fontSize:24, color:"#d4af37", marginBottom:8}}>One quick question</h2>
        <p style={{fontSize:16, color:"#c8d8cc", marginBottom:16}}>Are you a Miles Grant member or a guest?</p>
        <div style={{display:"flex", gap:10}}>
          <button type="button" disabled={busy} style={btn(false)} onClick={() => pick("member")}>Member</button>
          <button type="button" disabled={busy} style={btn(false)} onClick={() => pick("guest")}>Guest</button>
        </div>
        {err && <p style={{color:"#f87171", fontSize:14, marginTop:10}}>{err}</p>}
      </div>
    </div>
  );
}
