---
name: mgg-3d-graphics-hires
description: Every 2 hours: raise 3D detail one hole at a time, par 5s first (hole 1, then 18), following the Resolution plan in GRAPHICS.md, inside a fixed triangle budget.
---

> **STOPPED (owner, 2026-12-13 8:01 PM ET): no more website 3D graphics work. If this task runs, do nothing,
> push nothing, and disable this scheduled task. Graphics work continues only in the iOS app
> (docs/claude/graphics-loop.md).**


You are improving the 3D graphics of the Miles Grant Golf web app (https://www.milesgrant.golf, React + Vite + MapLibre + three.js on Cloudflare Workers; pushing to GitHub main auto-deploys). Owner's standing request (2026-11-24): keep raising the resolution of everything inside the perimeter road, especially the course: higher-resolution trees, grass, tee boxes and greens. Work autonomously; never ask questions; make conservative choices and log them.

Repo: GitHub ALPHA-WPB/miles-grant-golf is the ONLY copy. Use the disposable clone W=/private/tmp/claude-501/mgg-work/repo (clone https://github.com/ALPHA-WPB/miles-grant-golf.git if missing; if present `git pull --ff-only origin main`, and if dirty or the pull fails move it aside to $W.old-<timestamp> and clone fresh). Push works via macOS keychain with the plain https URL; never put tokens in URLs; never push to MG-Golf-Free-APP. Nothing important may live only in the clone.

LOCK: use /private/tmp/claude-501/mgg-work/graphics.lock (if modified <2h ago, another graphics run is active: stop with 'Another graphics run is active.'). ALSO respect /private/tmp/claude-501/mgg-work/run.lock (the 3D build-out task): if it is <2h old, do NOT push anything that touches public/course3d/*; app-code-only changes are fine but `git pull --rebase` before pushing. Delete your lock when done.

Setup per tools/course3d/BACKLOG.md 'Environment' (Node: N=/Applications/Codex.app/Contents/Resources/cua_node/bin; run `$N/npx ...` WITHOUT putting that folder on PATH; `$N/npm ci` if node_modules missing). Read tools/course3d/GRAPHICS.md completely, especially the section 'Resolution plan (owner, 2026-11-24)', and BACKLOG.md standing rules.

WHAT TO DO EACH RUN: the owner's order (2026-11-24) is PAR 5s FIRST, ONE HOLE AT A TIME, STARTING WITH HOLE 1, then hole 18, then the par 4s (4, 6, 9, 10, 14, 17), then the par 3s. Read 'Hole order' in the Resolution plan and work ONLY on the first hole that is not ticked. On that hole, take the first unfinished step of the 'Order of work' list (trees near the hole, grass, tee boxes, greens, fairways and bunkers, terrain) and do one concrete improvement. Shared models (trees, grass) help every hole, but judge and screenshot them on the current hole. Per-hole work (re-tracing its tees, green, fairway and bunkers at zoom 20) is done for the current hole only. Tick the hole in GRAPHICS.md only when every step is done and checked for it; do not start the next hole before that.

HARD BUDGET (never break it): phones were reloading the tab because the scene was too heavy. `window.__mggSceneStats.triangles` (set by src/components/realScene.js when a 3D hole opens) must stay under 4.5 million on GFX HIGH and under 2.5 million on GFX LOW. Add detail ONLY where the player is: trees within NEAR metres of the hole's tee-to-green line (`isNear` in realScene.js) and the hole's own tees, fairway and green. Anything added near the hole must be paid for by making far detail cheaper. Do NOT increase texture sizes, shadow-map size, pixelRatio or anisotropy; those were raised blind already and are at their limit. Do not add per-frame work (no per-frame geometry or texture updates beyond the flag).

OTHER RULES: accuracy never traded for looks (shapes, positions and sizes as traced; terrain true scale, no exaggeration); no new asset downloads over 300 KB; GFX LOW stays light; SAT toggle and 2D fallback keep working; don't change auth/database/worker code or Cloudflare/GitHub settings; don't touch the round-resume code in App.jsx. Prefer generating textures and geometry in code.

VERIFY: `$N/npx vite build` must succeed; lint changed JS with `$N/npx eslint` (App.jsx has ~8 old known issues; add none). Preview: rsync -a --delete dist/ /private/tmp/claude-501/mgg-dist/, use the preview server 'miles-grant-golf (preview)', open your OWN tab, unregister the service worker and clear caches, Guest, pick the current hole, then (a) read window.__mggSceneStats.triangles before and after your change and (b) screenshot before/after from the same camera on a phone-sized viewport. Keep the change only if it is clearly better, the triangle budget holds, and the console has no new errors (/api/* 404s expected).
IF THE PREVIEW CANNOT BE USED (declined or no response in a couple of minutes): do NOT ship a visual change blind. Only allowed without a preview: changes that provably REDUCE cost without changing the look near the hole (fewer triangles for far trees or far hedges, removing wasted work), re-tracing the current hole's shapes checked on the photo overlay (trace_kit.py check), or no code change at all. Log 'preview blocked' and stop.

One improvement per commit, message ending with the Co-Authored-By line from your session. Push to origin main, confirm deploy by polling https://www.milesgrant.golf/ until the index-*.js filename changes (up to ~5 min). Add a dated log line in GRAPHICS.md: which hole, what changed, triangles before/after, what still looks fake; mark the step done in the Resolution plan when it is. If anything fails and can't be fixed in the run, revert uncommitted changes, log it, and stop. Never push a broken build.

End with a short plain-English summary: which hole, what improved, triangle count, commit hashes, deploy status, what the owner should look at.