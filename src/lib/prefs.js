// Settings kept in this browser, the same ones the iPhone app keeps on the phone: Simple or Pro, Tournament mode,
// your own handicap index, and whether a hole's fly-through plays when it opens. useOption re-renders every screen
// that reads an option when any screen changes it.
import { useSyncExternalStore } from "react";

// sound: the Play screen's Sound button (voice and button sounds), like the iPhone's. lowGfx: lighter 3D graphics.
const DEFAULTS = { appMode: "pro", tournamentMode: false, handicapIndex: null, autoFly: true, voice: true, sound: true, lowGfx: false };
const KEY = k => `mgg_opt_${k}`;
const listeners = new Set();

export function getOption(k) {
  try {
    const raw = localStorage.getItem(KEY(k));
    return raw == null ? DEFAULTS[k] : JSON.parse(raw);
  } catch { return DEFAULTS[k]; }
}

export function setOption(k, v) {
  try {
    if (v == null) localStorage.removeItem(KEY(k)); else localStorage.setItem(KEY(k), JSON.stringify(v));
  } catch { /* private mode */ }
  listeners.forEach(l => l());
}

const subscribe = l => { listeners.add(l); return () => listeners.delete(l); };

export function useOption(k) {
  const raw = useSyncExternalStore(subscribe, () => { try { return localStorage.getItem(KEY(k)); } catch { return null; } });
  let v = DEFAULTS[k];
  try { if (raw != null) v = JSON.parse(raw); } catch { /* default */ }
  return [v, next => setOption(k, next)];
}

export const APP_MODE_INFO = {
  simple: "Simple: big numbers, the satellite map, the voice on, and fewer buttons.",
  pro: "Pro: everything, including the 3D hole, fly-throughs and all the extras.",
};

export const TOURNAMENT_INFO = "For events that don't allow distance aids beyond yardage: hides \"plays like\" distances (wind). Yardages, the map and scoring all stay.";

/** A plus handicap is stored negative and shown with a +. */
export function showIndex(v) {
  const s = Math.abs(v).toFixed(1);
  return v < 0 ? `+${s}` : s;
}
