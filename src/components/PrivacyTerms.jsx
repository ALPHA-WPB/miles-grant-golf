import { useState } from "react";
import { createPortal } from "react-dom";
import ContactCreator from "./ContactCreator";

const SECTIONS = [
  ["Unofficial app",
   "This is a free, unofficial app made by a Miles Grant member. It is not affiliated with, endorsed by, or operated by Miles Grant Country Club."],
  ["Your location",
   "The app uses your phone's location to show distances on the course. Your live position is never tracked or stored. If you have an account and mark shots, the start and end points of those shots are saved with your round so you can see them in your history. In the iPhone app, location may keep running in the background during a round so the Lock Screen distances stay current; it stops when the round ends."],
  ["What we save",
   "Guests: no name, email or location is saved. The iPhone app sends an anonymous play count (a random number for the install, the hole, and the app version) so the creator knows how many people play. Guests don't appear on the leaderboard.\n\nOn your phone only: your longest shots, sound and display choices, and similar settings.\n\nAccount holders: your name, email address, rounds, scores, putts, marked shots (and the club, if you turn club tracking on), your notification choices and your friends list are saved so you can see your history and compare with friends. Passwords are stored only as a secure one-way hash. If you sign in with Google or Apple, they share only your name and email with us.\n\nNotifications: if you allow them, the iPhone app stores a device token so it can send weather alerts while you're playing.\n\nMessages you send with Contact the creator, and pin requests, are saved so they can be read and acted on."],
  ["Who sees your information",
   "Other players see only your name on the leaderboard, never your email. Friends you accept see your name and round averages. Only the app's creator can see account holders, usage counts and messages, to run the app."],
  ["No selling or sharing",
   "We never sell, rent, or share your personal information with anyone. There are no ads."],
  ["Services that run the app",
   "The app is hosted by Cloudflare, which also stores account data. We use Cloudflare's privacy-first, cookie-free page-view counts (no names, emails, or locations). Map images load from Esri and fonts from Google Fonts. Like any website, these services see basic technical details such as your IP address, but not your GPS location or account."],
  ["Deleting your data",
   "Delete your account in the iPhone app (Me > Delete account), or send a request with Contact the creator below and we will delete your account and scores."],
  ["Distances are estimates",
   "GPS distances can be off by several yards. They are for casual play only, not for official or tournament use."],
  ["Weather and lightning alerts",
   "Weather, rain and lightning information comes from third-party sources and may be late, incomplete or wrong. Alerts are advisory only. Never rely on the app for your safety: leave the course and seek shelter at the first sound of thunder or sight of lightning, whatever the app shows."],
  ["Play safely",
   "Don't use the app while driving a golf cart. Stay aware of other players, carts, and errant golf balls."],
  ["Provided \"as is\"",
   "The app is free and provided \"as is\" without warranties of any kind. By using it, you agree that its creator is not liable for any loss, damage, or injury related to its use."],
  ["Children",
   "The app is not intended for children under 13, and we do not knowingly collect their information."],
  ["Changes",
   "These terms may be updated from time to time. Continuing to use the app means you accept the current version."],
];

export function PrivacyTerms({ onClose }) {
  const [contact, setContact] = useState(false);
  return (
    <div role="dialog" aria-modal="true"
      style={{position:"fixed", inset:0, zIndex:4500, background:"#06140c", overflowY:"auto", fontFamily:"'Inter',sans-serif", color:"#f0ead6", textAlign:"left"}}>
      <div style={{maxWidth:560, margin:"0 auto", padding:"max(env(safe-area-inset-top),24px) 1.25rem 7rem"}}>
        <h2 style={{fontFamily:"'Playfair Display',serif", fontSize:30, color:"#d4af37", textAlign:"center", marginBottom:4}}>Privacy &amp; Terms</h2>
        <p style={{textAlign:"center", fontSize:14, color:"#c8d8cc", marginBottom:18}}>MG GOLF · The unofficial Miles Grant golf companion app · Updated December 2026</p>
        <div style={{display:"flex", flexDirection:"column", gap:12}}>
          {SECTIONS.map(([t, b]) => (
            <div key={t} style={{background:"rgba(255,255,255,0.05)", border:"1px solid rgba(212,175,55,0.3)", borderRadius:14, padding:"14px 16px"}}>
              <p style={{fontWeight:800, fontSize:19, color:"#d4af37", marginBottom:6}}>{t}</p>
              <p style={{fontSize:17, lineHeight:1.5, whiteSpace:"pre-line"}}>{b}</p>
            </div>
          ))}
        </div>
        <button onClick={() => setContact(true)}
          style={{display:"block", margin:"16px auto 0", background:"none", border:"none", color:"#d4af37", fontSize:17, fontWeight:700, textDecoration:"underline", cursor:"pointer", fontFamily:"'Inter',sans-serif"}}>
          Contact the creator
        </button>
        {contact && <ContactCreator onClose={() => setContact(false)} />}
        <button onClick={onClose}
          style={{width:"100%", marginTop:18, padding:"20px", borderRadius:16, border:"none", background:"#d4af37", color:"#000", fontWeight:900, fontSize:22, cursor:"pointer", fontFamily:"'Inter',sans-serif"}}>
          Close
        </button>
      </div>
    </div>
  );
}

// Small footer used on the sign-in and round-start screens
export default function LegalFooter({ style }) {
  const [open, setOpen] = useState(false);
  return (
    <>
      <p style={{textAlign:"center", fontSize:10, color:"#7a9e84", lineHeight:1.45, ...style}}>
        Unofficial app. Not affiliated with Miles Grant Country Club. Your location is used to show distances and is never shared or sold. By using this app you confirm you are 13 or older and agree to the{" "}
        <button onClick={() => setOpen(true)}
          style={{background:"none", border:"none", padding:0, color:"#d4af37", fontSize:11, fontWeight:700, textDecoration:"underline", cursor:"pointer", fontFamily:"'Inter',sans-serif"}}>
          Privacy &amp; Terms
        </button>.
      </p>
      {open && createPortal(<PrivacyTerms onClose={() => setOpen(false)} />, document.body)}
    </>
  );
}
