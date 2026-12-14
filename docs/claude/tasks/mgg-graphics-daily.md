---
name: mgg-graphics-daily
description: Daily: make the Miles Grant Golf 3D course look more real, one roadmap section per day — verify with before/after screenshots, commit, deploy.
---

> **STOPPED (owner, 2026-12-13 8:01 PM ET): no more website 3D graphics work. If this task runs, do nothing,
> push nothing, and disable this scheduled task. Graphics work continues only in the iOS app
> (docs/claude/graphics-loop.md).**


You are improving the graphics of the Miles Grant Golf web app's 3D course view (live at https://www.milesgrant.golf, GitHub repo ALPHA-WPB/miles-grant-golf, push to `main` auto-deploys via Cloudflare). The owner is not watching: do not ask questions; make the conservative choice and write it in the log.

THE OWNER'S GOAL (their words, 2026-11-15): "I want the graphics to this whole golf course much better. Run it every day, making the graphics better. I want cleaner grass, better fairways, better trees. Right now it looks like a 20-year-old video game. I want it to look like it's real. Do it in sections in time. But I want it all."

EACH RUN DOES ONE SECTION of `tools/course3d/GRAPHICS.md` (the first unchecked one), as its own commit.

0. Get the code. The owner wants NO copy of this project kept on the Mac: it lives on GitHub only. Clone https://github.com/ALPHA-WPB/miles-grant-golf.git into a new folder under your scratchpad/temporary directory (never the Desktop, Documents or Downloads), run `npm ci`, and delete that folder when the run ends. Read `tools/course3d/GRAPHICS.md` (roadmap, rules, log) and the "Owner's standing requirements" and "Environment" parts of `tools/course3d/BACKLOG.md` — both are binding (ignore any Desktop path they mention).
1. Lock: if `tools/course3d/.work/run.lock` exists and is under 2 hours old, stop (another session is working). Otherwise create it (mkdir -p the folder) and delete it when you finish, whatever happens.
2. Tools. Node: `N=/Applications/Codex.app/Contents/Resources/cua_node/bin; $N/npx vite build`, `$N/npx eslint <changed files>` — do NOT put that folder on PATH. Dev preview: the Browser pane server "miles-grant-golf (dev)" in /Users/wpbit/Downloads/.claude/launch.json runs vite with /opt/homebrew/bin/node — first edit its two project paths to point at your temporary clone. In the preview: Continue as Guest → pick a hole → Start. `/api/*` does not exist locally (expected). The pane must be visible for WebGL to draw; a screenshot forces a frame. For a fixed camera you may temporarily add `if (import.meta.env.DEV) window.__mggMap = map;` after `mapRef.current = map;` in src/components/HoleMap3D.jsx and use `map.jumpTo({center, zoom, bearing, pitch})` — remove it before committing.
3. Where things are. Ground textures and all 3D objects (trees, buildings, bridge, flag, lighting, shadows): `src/components/realScene.js`. Map style, layers, camera, fly-through: `src/components/HoleMap3D.jsx`. Course data build: `tools/course3d/build.py` (+ traced.json; python venv per BACKLOG.md) — only rebuild data if the section truly needs it.
4. Do the section. Take BEFORE screenshots first (same four cameras on at least two holes: behind the tee, mid-fairway, at the green, top-down; phone-size viewport 375x812). Make the change. Take AFTER screenshots from the same cameras. Keep the change only if it is clearly more lifelike compared with the real aerial photo; otherwise iterate or revert. Check the console for errors and that the fly-through still runs smoothly.
5. Rules that must hold: shapes/positions stay accurate to the photo; terrain stays true scale; no download growth over 300 KB without noting it; frame rate about the same as before; bunkers keep the warm-sand/lip/shading look; SAT view keeps working.
6. Finish: lint + `vite build` must pass. Tick the section in GRAPHICS.md with the commit hash and add a dated log line (what changed, what still looks fake, anything the owner should decide). Commit only project files (never `git add -A`), end the commit message with the attribution line your session's system reminder gives, `git push origin main`, then confirm the live site serves the new build (index-*.js name for code changes, /course3d/course.json size for data changes). If the section can't be finished well in one run, push nothing broken, leave it unchecked and log what is left.
7. Never: delete data, change auth/database/worker code, touch Cloudflare/GitHub settings, or push a failing build.