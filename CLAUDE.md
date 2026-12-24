# Miles Grant Golf: notes for Claude

Read this first in any session, on any computer. The owner's standing rules are below; follow them exactly.

## What this is
- Golf PWA for the Miles Grant course (unofficial, not affiliated with the club; keep that disclaimer).
- Live at https://www.milesgrant.golf. **A push to `main` deploys automatically** (Cloudflare Workers Builds).
- React 19 + Vite; MapLibre GL + three.js 3D course (`src/components/HoleMap3D.jsx`, `src/components/realScene.js`);
  Cloudflare Worker API in `worker/` with D1 database (`migrations/`); Google + Apple sign-in handled by the Worker.
- 3D course data: `tools/course3d/build.py` → `public/course3d/course.json`, hand traces in `tools/course3d/traced.json`.
  Read `tools/course3d/BACKLOG.md` (environment, rules, history) and `tools/course3d/GRAPHICS.md` (graphics plan, hole order,
  phone memory rules) before touching the 3D code.

## Owner's standing rules
- **Logo (owner, 2026-12-24):** the only valid logo is the MG GOLF "ball on the grass" logo made the week of 2026-12-21
  (`public/get/icon.jpg`). Anything older (the plain white golf ball, the green-and-gold MGG badge) is NOT valid. App icons
  and the launch screen must use it; `ios/tools/testflight.sh` blocks a build that still has the white ball.
- **Signature holes (owner, 2026-12-14):** holes 1 and 18 are the signature holes; iPhone 3D work starts on them first.
- **Never stop and wait (owner, 2026-12-13):** keep working nonstop. When a task list is finished, go straight on to the
  next improvement (the iPhone 3D graphics loop in `docs/claude/graphics-loop.md`) instead of waiting for new instructions.
- **"Recode" batches (owner, 2026-12-13):** app changes are collected into a list and coded only after the owner says
  "recode". Anything he sends AFTER a "recode" goes on the NEXT list and waits until he says "recode" again (unless he
  says to add it to the current one). The graphics loop (`docs/claude/graphics-loop.md`) is separate and keeps running.
- **Put it live without asking:** merge finished work to `main` yourself (owner, 2026-12-12).
- **TestFlight:** upload every new iPhone build automatically; no typed "upload" needed (owner, 2026-12-13).
- **Website 3D graphics are STOPPED (owner, 2026-12-13):** no more graphics enhancement on the web app and no
  scheduled web-graphics jobs (`docs/claude/tasks/mgg-*` are disabled). Graphics keep improving ONLY in the iOS app.
- **Mac mini:** builds may run at any hour (the old no-builds-before-8:30-AM rule is lifted, 2026-12-12).
- **Questions:** one at a time, clickable multiple choice, recommended option first. Short, brief answers.
- **Automation first:** if a credential would let you script something, ask for it; don't hand over manual dashboard steps.
- **Repo lives in the cloud:** GitHub is the only copy. Work in a temporary clone; never clone into Desktop, Documents or Downloads.
- **Accuracy over looks:** shapes, positions and sizes as traced; terrain at true scale. **Never exaggerate terrain.**
- **Phones:** never raise texture/pattern sizes, shadow size or pixel ratio without measuring memory
  (`performance.memory.usedJSHeapSize`) before and after; never add anything to GFX LOW; never remove the crash guard.
- **Database:** remote D1 schema changes need the owner's explicit OK.
- **Never** push to the `MG-Golf-Free-APP` fork, force-push, or put tokens in URLs or in this repo.
- **Never** `git add -A`; stage files by name.
- Scheduled runs must never delete data, change auth/database/worker code, touch Cloudflare/GitHub settings, or push a broken build.
- This repo is **public**: no secrets, emails or personal details in commits.

## Secrets (values are NOT in this repo)
Kept outside git, on the machine that deploys/builds (`~/.config/cloudflare/`, chmod 600) and in the owner's password manager:
- `api_token`: Cloudflare API token
- `mgg_google_client_secret`: Google sign-in client secret (also a Worker secret)
- `mgg_webhook_secret`: signup webhook secret (also a Worker secret)
- `mgg_worker_tag`: Workers Builds tag
- `AuthKey_*.p8`: Apple key (Sign in with Apple; candidate for App Store Connect use)
Worker secrets (GOOGLE_CLIENT_SECRET, APPLE_*, WEBHOOK_SECRET, ADMIN_EMAIL) are already set in Cloudflare.
Production build var VITE_TOMORROW_API_KEY lives in the Workers Builds trigger.

## Large data not in git
- `tools/course3d/lidar/terrain_utm17_meters.tif` (16 MB) **is committed** so terrain rebuilds work from any clone.
- Full LiDAR package (1.2 GB: point cloud for `lidar_extract.py`, source DEMs, NOAA tiles) is in the owner's
  Google Drive: `My Drive/Miles Grant Golf/LiDAR/`. Only needed to re-extract buildings/water.
- `tools/course3d/.cache/` (OSM + aerial tiles) re-downloads itself; see BACKLOG.md "Environment".

## Fresh machine setup (e.g. the always-on Mac Mini)
1. Install Node 22+ (Homebrew `node`), Python 3.11+, git; `npm ci` in a clone.
2. Python venv for the course tools: `numpy opencv-python-headless shapely tifffile pyproj imagecodecs`.
3. Copy the secrets above into `~/.config/cloudflare/` (chmod 600).
4. Recreate the scheduled jobs from `docs/claude/tasks/*.md` (their prompts; paths inside refer to the old laptop and the
   Codex.app Node, so update them to the new machine).

## Plans in progress
- Native iOS + Apple Watch app in `ios/`, built on the Mac mini; its 3D graphics loop is `docs/claude/graphics-loop.md`.
