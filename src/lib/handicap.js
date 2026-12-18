// Unofficial handicap index from the rounds in the app, worked out the same way as the iPhone app
// (ios/MGGKit/Sources/MGGKit/HandicapEstimate.swift): World Handicap System differentials from the most recent 20
// eighteen-hole scores (two nines make one), then the average of the best few. No course rating or slope yet, so each
// differential is the adjusted score minus par at slope 113.

const RANGE = [-10, 54];
const clamp = v => Math.min(Math.max(v, RANGE[0]), RANGE[1]);
const roundAway = v => Math.sign(v) * Math.round(Math.abs(v));   // Swift's .rounded(): halves away from zero

function rule(n) {
  if (n < 3) return null;
  if (n === 3) return [1, -2];
  if (n === 4) return [1, -1];
  if (n === 5) return [1, 0];
  if (n === 6) return [2, -1];
  if (n <= 8) return [2, 0];
  if (n <= 11) return [3, 0];
  if (n <= 14) return [4, 0];
  if (n <= 16) return [5, 0];
  if (n <= 18) return [6, 0];
  if (n === 19) return [7, 0];
  return [8, 0];
}

export function playingHandicap(index, holeCount) {
  const i = clamp(index);
  return roundAway(holeCount <= 9 ? i / 2 : i);
}

/** Handicap strokes on each hole (by hole number), hardest hole first; a plus handicap gives back on the easiest. */
export function strokesByHole(ph, holes) {
  const ranked = [...holes].sort((a, b) => (a.handicap - b.handicap) || (a.number - b.number));
  const out = Object.fromEntries(holes.map(h => [h.number, 0]));
  if (!ranked.length || ph === 0) return out;
  const n = ranked.length, total = Math.abs(ph), sign = ph > 0 ? 1 : -1;
  (ph > 0 ? ranked : ranked.reverse()).forEach((h, i) => { out[h.number] = sign * (Math.floor(total / n) + (i < total % n ? 1 : 0)); });
  return out;
}

/** `cards`: newest first, each { holeNumber: strokes }. Returns { index, used, of } or null (fewer than 3 scores). */
export function estimateHandicap(cards, holes, currentIndex = null) {
  const byNumber = Object.fromEntries(holes.map(h => [h.number, h]));
  const received = currentIndex == null ? null : strokesByHole(playingHandicap(currentIndex, 18), holes);
  const diff = card => {
    let total = 0, par = 0;
    for (const [k, s] of Object.entries(card)) {
      const h = byNumber[k];
      if (!h) continue;
      total += Math.min(s, received ? h.par + 2 + received[h.number] : h.par + 5);
      par += h.par;
    }
    return total - par;
  };
  const has = (c, a, b) => { for (let i = a; i <= b; i++) if (c[i] == null) return false; return true; };
  const diffs = [];
  let pending = null;
  for (const c of cards) {
    if (diffs.length >= 20) break;
    const front = has(c, 1, 9), back = has(c, 10, 18);
    if (front && back) { diffs.push(diff(c)); continue; }
    if (Object.keys(c).length !== 9 || !(front || back)) continue;
    if (pending) { diffs.push(diff({ ...c, ...pending })); pending = null; } else pending = c;
  }
  const r = rule(diffs.length);
  if (!r) return null;
  const best = [...diffs].sort((a, b) => a - b).slice(0, r[0]);
  const raw = best.reduce((a, b) => a + b, 0) / best.length + r[1];
  return { index: clamp(roundAway(raw * 10) / 10), used: r[0], of: diffs.length };
}

/** History rounds from /api/rounds/history to the cards above. */
export const cardsFromHistory = rounds => rounds.map(r => Object.fromEntries((r.holes || []).filter(h => h.strokes).map(h => [h.hole, h.strokes])));
