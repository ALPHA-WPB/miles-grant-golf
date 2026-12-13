import { useState } from "react";
import { createPortal } from "react-dom";
import ContactCreator from "./ContactCreator";

const SECTIONS = [
  ["Who we are and your agreement",
   "MG GOLF (the website at milesgrant.golf, the iPhone app and the Apple Watch app, together \"the app\") is a free, unofficial golf companion created by a Miles Grant member's son (\"the creator\", \"we\", \"us\"). It is not affiliated with, endorsed by, sponsored by, or operated by Miles Grant Country Club, its owners, management or homeowners' associations.\n\nBy opening, signing in to, or using the app you agree to this Privacy Policy and these Terms. If you do not agree, do not use the app."],
  ["Your location",
   "The app uses your device's precise location to show distances on the course, measure shots, follow your round from hole to hole and show the weather where you are. In the iPhone app, location may keep running in the background while a round is on, so Lock Screen and Watch distances stay current; it stops when the round ends.\n\nIf you have an account and mark shots, the start and end points of those shots are saved with your round so you can see them in your history.\n\nUsage map: while a round is on, the app may send occasional GPS points from on the course (not from your home or anywhere else) so the creator can see which holes and spots are busiest. These points are stored without your name or email and are only ever shown combined with everyone else's, as an anonymous heat map. They are never used to follow or identify any person.\n\nYou can turn off location for the app at any time in your device's settings; distance features will then stop working."],
  ["What we collect",
   "Account holders: your name, email address, whether you are a Miles Grant member or a guest (you choose this when you sign up and can change it), sign-in method, rounds, scores, putts, marked shots (and the club, if you turn club tracking on), handicap and statistics worked out from them, your notification choices, your friends list and your settings. Passwords are stored only as a secure one-way hash; we can never see your password. If you sign in with Google or Apple, they share only your name and email with us (Apple may give a private relay address).\n\nGuests: no name or email. The app sends anonymous play counts (a random number for the install, the hole, the time and the app version) so the creator knows how the app is used.\n\nUsage and device information: when you play and for how long, which holes and screens you use, which features you turn on, your app version, iPhone or Watch model and iOS version, and crash or error reports.\n\nPerformance and diagnostics (iPhone app): how smoothly the 3D course runs (frame rate), how much memory the app uses, how warm the phone gets (Apple's thermal level), crashes and freezes, how much battery a round uses, how accurate the GPS signal is on each hole, whether Low Power Mode is on during a round, your text size setting and whether you use Simple or Pro mode. None of this needs an extra permission and none of it includes your location history, contacts, photos or other apps. If you are signed in, it is linked to your account so the creator can fix problems on your phone, and it is deleted with your account; for guests it is stored without anything that identifies you. This helps us fix problems and improve the app.\n\nNotifications: if you allow them, the app stores a device token so it can send the alerts you choose (for example weather and lightning while you're playing).\n\nApple Health (Watch): if you allow it, a round can be saved as a golf workout in Apple Health on your own devices. Health data stays with Apple Health; we never receive, store, sell or use it for anything else.\n\nMessages and requests: messages you send with Contact the creator, and pin position requests (with the GPS reading taken at the cup), are saved so they can be read and acted on.\n\nOn your device only: your longest shots, sound and display choices, and similar settings."],
  ["How we use it",
   "Only to run the app: to show distances, scores, history, leaderboards and statistics; to let you compare with friends; to send the alerts you've asked for; to set pin positions; to answer your messages; to keep the app secure and prevent abuse; to understand how the app is used (busiest holes, busy times, sign-ups, the usage map) so it can be improved; and to meet legal obligations. We do not use your information for advertising or profiling, and we do not track you across other companies' apps or websites."],
  ["Who sees your information",
   "Other players see only your name and scores on the leaderboard, never your email. Friends you accept see your name and round statistics. The creator, as the app's administrator, can see account details, rounds, usage statistics, the anonymous usage map and messages, only to run, support and improve the app. We may disclose information if required by law, court order or to protect someone's safety, or to a successor if the app is ever transferred (this policy would continue to apply).\n\nIf ownership of the app is ever passed on to Miles Grant Country Club, whether as a gift or otherwise, your account information, including whether you are a member or a guest, may go with it so the club can keep running the app for its golfers. This policy would continue to apply, and we would tell you before it happened."],
  ["No selling, no ads",
   "We never sell, rent or trade your personal information, and we do not \"share\" it for cross-context behavioral advertising. There are no ads in the app."],
  ["Services that run the app",
   "These providers process data only to deliver their service to the app: Cloudflare (hosting, database, and privacy-first, cookie-free page-view counts); Apple (Sign in with Apple, push notifications, TestFlight and App Store, Apple Health on your device); Google (Sign in with Google, web fonts); Esri (map and satellite images); Open-Meteo, Tomorrow.io, RainViewer and NOAA (weather, radar and lightning). Like any internet service, they see basic technical details such as your IP address, but we do not send them your account details or your GPS track. Your information may be stored and processed in the United States or wherever these providers operate."],
  ["Cookies and storage",
   "The website uses one essential sign-in cookie and your browser's local storage to keep you signed in and remember your settings. We do not use advertising or tracking cookies. Browser \"Do Not Track\" signals are not needed because we do not track you."],
  ["How long we keep it",
   "Account data is kept while your account is open. When you delete your account, your personal information, rounds and shots are deleted within 30 days, except where we must keep something by law. Anonymous play counts and usage-map points contain nothing that identifies you and may be kept to show long-term trends. Sign-in sessions on a device stay active until you sign out or delete your account."],
  ["Security",
   "Data is sent over encrypted connections (HTTPS) and stored with access limited to the creator. Passwords are hashed. No system is perfectly secure, so we cannot guarantee absolute security; if a breach affecting your personal information occurs, we will notify you as the law requires."],
  ["Your choices and rights",
   "You can see your rounds and history in the app, change your notification and feature settings, turn off location or notifications in your device settings, and delete your account in the app (Me > Delete account) or by asking through Contact the creator. Depending on where you live (for example California, other U.S. states, the UK or the EU), you may have the right to access, correct, delete or get a copy of your personal information, to object to or restrict some uses, and not to be treated differently for using these rights. Ask through Contact the creator and we will respond within the time the law requires. Where EU or UK law applies, we rely on providing the service you asked for, our legitimate interest in running and improving a free app, and your consent (for location, notifications and Health), which you can withdraw at any time."],
  ["Children",
   "The app is not intended for children under 13, and we do not knowingly collect their information. If you believe a child under 13 has given us information, tell us through Contact the creator and we will delete it."],
  ["Distances, scores and pins are estimates",
   "GPS distances, plays-like numbers, slopes, pin positions, handicaps and statistics are estimates and can be off by several yards or more. They are for casual, recreational play only, not for official, handicap-posting or tournament use, and are not a substitute for the course's own markings and rules."],
  ["Weather and lightning alerts",
   "Weather, rain and lightning information comes from third-party sources and may be late, incomplete or wrong, and alerts may not arrive. Alerts are advisory only. Never rely on the app for your safety: leave the course and seek shelter at the first sound of thunder or sight of lightning, whatever the app shows."],
  ["Play safely and at your own risk",
   "Golf involves risks including flying balls, swinging clubs, carts, heat, sun, water hazards, wildlife and weather. You use the app and play at your own risk. Don't use the app while driving a golf cart, stay aware of other players, and follow the course's rules and staff."],
  ["Your account and acceptable use",
   "Keep your sign-in details private; you are responsible for activity on your account. Don't misuse the app: no false pin requests, abusive messages, impersonation, scraping, interfering with the service, or using it for anything unlawful. We may suspend or delete accounts that break these Terms, and we may change, pause or end the app or any feature at any time, without notice."],
  ["Content and ownership",
   "The app, its design, 3D course, code and content belong to the creator. You may use the app for your personal, non-commercial use. By sending messages, pin requests or other content, you allow us to use it to operate and improve the app. Course names and marks belong to their owners and are used only to identify the course."],
  ["Provided \"as is\"",
   "The app is free and provided \"as is\" and \"as available\", without warranties of any kind, express or implied, including accuracy, fitness for a particular purpose, availability and non-infringement."],
  ["Limitation of liability",
   "To the fullest extent the law allows, the creator is not liable for any indirect, incidental, special, consequential or punitive damages, or any loss, damage, or injury (including personal injury or property damage) related to your use of or reliance on the app. Our total liability for any claim is limited to US $10. Some places don't allow these limits, so they apply only as far as the law permits."],
  ["Indemnity",
   "You agree to defend and hold harmless the creator from claims, losses and costs (including reasonable legal fees) arising from your misuse of the app or your breach of these Terms."],
  ["Apple App Store terms",
   "If you got the app from Apple: these Terms are between you and the creator, not Apple. Apple is not responsible for the app, its content, maintenance, support, warranty, product claims or any third-party intellectual property claims. If the app fails any applicable warranty you may notify Apple, which may refund the purchase price (the app is free), and Apple has no other warranty obligation. You confirm you are not in a U.S.-embargoed country or on a U.S. restricted-party list. Apple and its subsidiaries are third-party beneficiaries of these Terms and may enforce them. Apple's standard licensed application end user license agreement also applies where these Terms are silent."],
  ["Law and disputes",
   "These Terms are governed by the laws of the State of Florida and the United States, without regard to conflict-of-law rules. Any dispute will be heard only in the state or federal courts serving Martin County, Florida, unless the law where you live gives you the right to bring it there. If any part of these Terms can't be enforced, the rest still applies. Not enforcing a part of these Terms is not a waiver of it."],
  ["Changes and contact",
   "We may update this Privacy Policy and these Terms from time to time; the date above shows the latest version, and important changes will be shown in the app. Continuing to use the app means you accept the current version. Questions, requests or privacy concerns: use Contact the creator below."],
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
