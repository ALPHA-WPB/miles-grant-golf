import { api } from "./api";

/** Reads a golf code, an invite link (https://…/api/invite/<code>, mggolf://friend/<code>) or a round code. */
export function parseCode(text) {
  const t = String(text || "").trim();
  const ok = (s, a, b) => s.length >= a && s.length <= b && /^[A-Za-z0-9_.-]+$/.test(s);
  const m = t.match(/(?:\/api\/invite\/|mggolf:\/\/friend\/)([A-Za-z0-9_.-]+)/i);
  if (m && ok(m[1], 20, 40)) return { kind: "friend", code: m[1] };
  const j = t.match(/mggolf:\/\/join\/([A-Za-z0-9]+)/i);
  if (j && ok(j[1], 4, 8)) return { kind: "join", code: j[1].toUpperCase() };
  if (ok(t, 20, 40)) return { kind: "friend", code: t };
  if (/^[A-Za-z0-9]{4,8}$/.test(t)) return { kind: "join", code: t.toUpperCase() };
  return null;
}

export async function addByCode(code) {
  const r = await api("/api/friends/code", { method: "POST", body: { code } });
  return `You and ${r.friend?.name || "your friend"} are now friends.`;
}

