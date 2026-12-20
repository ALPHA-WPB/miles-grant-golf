// The iPhone app's button sounds (ios/MilesGrantGolf/Sounds): a soft click for most buttons and a slightly deeper
// tap for the map buttons down the right edge. Off when the Sound button on the Play screen is off.
// No sound ever plays while the page is not on screen (another tab or app, the screen dimmed or locked):
// pageActive() is false then, and everything that is playing stops the moment the page is hidden.
import { getOption } from "./prefs";

const players = {};
const stoppers = new Set();

export function pageActive() {
  return typeof document === "undefined" || document.visibilityState === "visible";
}

/** Call fn whenever the page leaves the screen. Returns a function that stops listening. */
export function onPageHidden(fn) {
  stoppers.add(fn);
  return () => stoppers.delete(fn);
}

function silenceAll() {
  for (const a of Object.values(players)) { try { a.pause(); } catch { /* ignore */ } }
  try { window.speechSynthesis?.cancel(); } catch { /* ignore */ }
  for (const fn of stoppers) { try { fn(); } catch { /* ignore */ } }
}
if (typeof document !== "undefined") {
  document.addEventListener("visibilitychange", () => { if (!pageActive()) silenceAll(); });
  window.addEventListener("pagehide", silenceAll);
}

export function playTap(name = "click") {
  if (!getOption("sound") || !pageActive()) return;
  try {
    let a = players[name];
    if (!a) { a = players[name] = new Audio(`/sounds/${name}.wav`); a.preload = "auto"; }
    a.volume = 0.55;
    a.currentTime = 0;
    a.play().catch(() => {});
  } catch { /* no audio here */ }
}
