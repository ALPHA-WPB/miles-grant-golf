// The iPhone app's button sounds (ios/MilesGrantGolf/Sounds): a soft click for most buttons and a slightly deeper
// tap for the map buttons down the right edge. Off when the Sound button on the Play screen is off.
import { getOption } from "./prefs";

const players = {};
export function playTap(name = "click") {
  if (!getOption("sound")) return;
  try {
    let a = players[name];
    if (!a) { a = players[name] = new Audio(`/sounds/${name}.wav`); a.preload = "auto"; }
    a.volume = 0.55;
    a.currentTime = 0;
    a.play().catch(() => {});
  } catch { /* no audio here */ }
}
