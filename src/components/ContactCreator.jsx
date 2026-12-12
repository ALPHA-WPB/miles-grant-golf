import { useState } from "react";

// "Contact the creator": the message goes to the app's admin inbox (POST /api/contact); no email address is shown.
export default function ContactCreator({ onClose }) {
  const [message, setMessage] = useState("");
  const [replyTo, setReplyTo] = useState("");
  const [state, setState] = useState("idle"); // idle | sending | sent | error
  const [problem, setProblem] = useState("");

  async function send(e) {
    e.preventDefault();
    if (!message.trim()) return;
    setState("sending");
    try {
      const r = await fetch("/api/contact", {
        method: "POST", credentials: "include", headers: { "content-type": "application/json" },
        body: JSON.stringify({ message: message.trim(), replyTo: replyTo.trim() || undefined }),
      });
      if (!r.ok) throw new Error((await r.json().catch(() => ({}))).error || "Couldn't send. Try again.");
      setState("sent");
    } catch (err) {
      setProblem(err.message);
      setState("error");
    }
  }

  const box = { width: "100%", padding: "12px 14px", borderRadius: 12, border: "1px solid rgba(212,175,55,0.4)", background: "rgba(255,255,255,0.06)", color: "#f0ead6", fontSize: 17, fontFamily: "'Inter',sans-serif" };
  return (
    <div role="dialog" aria-modal="true" aria-label="Contact the creator"
      style={{ position: "fixed", inset: 0, zIndex: 4600, background: "rgba(6,20,12,0.97)", overflowY: "auto", fontFamily: "'Inter',sans-serif", color: "#f0ead6" }}>
      <form onSubmit={send} style={{ maxWidth: 480, margin: "0 auto", padding: "max(env(safe-area-inset-top),28px) 1.25rem 4rem", display: "flex", flexDirection: "column", gap: 12 }}>
        <h2 style={{ fontFamily: "'Playfair Display',serif", fontSize: 28, color: "#d4af37", textAlign: "center" }}>Contact the creator</h2>
        {state === "sent" ? (
          <p style={{ fontSize: 18, textAlign: "center", lineHeight: 1.5 }}>Thanks! Your message was sent.</p>
        ) : (
          <>
            <p style={{ fontSize: 15, color: "#c8d8cc", textAlign: "center" }}>Ideas, problems or a pin that's wrong: send a note.</p>
            <textarea value={message} onChange={e => setMessage(e.target.value)} maxLength={2000} rows={6} required
              placeholder="Your message" style={{ ...box, resize: "vertical" }} />
            <input value={replyTo} onChange={e => setReplyTo(e.target.value)} type="email" autoComplete="email"
              placeholder="Your email, if you'd like a reply (optional)" style={box} />
            {state === "error" && <p style={{ color: "#f87171", fontSize: 15 }}>{problem}</p>}
            <button type="submit" disabled={state === "sending" || !message.trim()}
              style={{ padding: 16, borderRadius: 14, border: "none", background: "#d4af37", color: "#000", fontWeight: 900, fontSize: 19, cursor: "pointer" }}>
              {state === "sending" ? "Sending…" : "Send"}
            </button>
          </>
        )}
        <button type="button" onClick={onClose}
          style={{ padding: 14, borderRadius: 14, border: "1px solid rgba(200,216,204,0.4)", background: "transparent", color: "#c8d8cc", fontWeight: 700, fontSize: 17, cursor: "pointer" }}>
          Close
        </button>
      </form>
    </div>
  );
}
