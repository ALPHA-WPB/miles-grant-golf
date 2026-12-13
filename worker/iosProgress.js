// /api/ios-progress: live numbers for the iOS + Apple Watch build dashboard (/build/).
//
// Everything comes from the public GitHub repo, so the page updates itself as the iOS work is pushed:
//   - git data (branch, commits touching ios/, files, Swift lines, Xcode targets, PRs, checks) via the GitHub API
//   - ios/STATUS.json, written by whoever is building the app: milestones, blockers, build and test results
// The result is cached for 5 minutes, and the last good copy is served if GitHub refuses (rate limit) or is down.
// An optional GITHUB_TOKEN Worker secret (read-only) raises GitHub's limit from 60 to 5,000 requests an hour.
import { json } from './util.js';

const OWNER = 'ALPHA-WPB';
const REPO = 'miles-grant-golf';
const DIR = 'ios/';
const FRESH_SECONDS = 300;
const MAX_RAW_FILES = 30;          // Swift files read in full per refresh; beyond this, lines are estimated from size
const CACHE_FRESH = 'https://cache.milesgrant.golf/ios-progress/v2/fresh';
const CACHE_LAST = 'https://cache.milesgrant.golf/ios-progress/v2/last-good';

const api = `https://api.github.com/repos/${OWNER}/${REPO}`;
const raw = (ref, path) => `https://raw.githubusercontent.com/${OWNER}/${REPO}/${ref}/${path.split('/').map(encodeURIComponent).join('/')}`;

function gh(env) {
  const headers = { 'user-agent': 'milesgrant-golf-dashboard', accept: 'application/vnd.github+json', 'x-github-api-version': '2022-11-28' };
  if (env.GITHUB_TOKEN) headers.authorization = `Bearer ${env.GITHUB_TOKEN}`;
  let calls = 0;
  const get = async (path, { allow404 = false } = {}) => {
    calls++;
    const r = await fetch(path.startsWith('http') ? path : api + path, { headers });
    if (allow404 && (r.status === 404 || r.status === 409 || r.status === 422)) return null;  // 409: empty repo, 422: bad ref
    if (!r.ok) {
      const left = r.headers.get('x-ratelimit-remaining');
      throw new Error(left === '0' ? 'GitHub rate limit reached' : `GitHub ${r.status} for ${path}`);
    }
    return r.json();
  };
  const text = async url => {
    const r = await fetch(url, { headers: { 'user-agent': headers['user-agent'] } });
    return r.ok ? r.text() : null;
  };
  return { get, text, calls: () => calls };
}

const IOS_NAME = /ios|watch|swift|xcode|iphone/i;

async function readStatus(g, ref) {
  const t = await g.text(raw(ref, `${DIR}STATUS.json`));
  if (!t) return null;
  try { return JSON.parse(t); } catch { return { _error: 'ios/STATUS.json is not valid JSON' }; }
}

// Which branch holds the iOS work: ?branch= wins, then the branch named in the newest STATUS.json,
// then a branch whose name looks like iOS work, then main.
async function pickBranch(g, branches, wanted) {
  const names = branches.map(b => b.name);
  if (wanted && names.includes(wanted)) return { name: wanted, status: await readStatus(g, wanted) };
  const candidates = ['main', ...names.filter(n => n !== 'main' && IOS_NAME.test(n))].slice(0, 6);
  const statuses = await Promise.all(candidates.map(async n => ({ name: n, status: await readStatus(g, n) })));
  const withStatus = statuses.filter(s => s.status && !s.status._error)
    .sort((a, b) => String(b.status.updated || '').localeCompare(String(a.status.updated || '')) || (a.name === 'main') - (b.name === 'main'));
  if (withStatus.length) {
    const named = withStatus[0].status.branch;
    if (named && names.includes(named) && named !== withStatus[0].name)
      return { name: named, status: await readStatus(g, named) || withStatus[0].status };
    return withStatus[0];
  }
  return statuses.find(s => s.name !== 'main') || statuses[0];
}

const ext = p => (p.match(/\.([a-z0-9]+)$/i)?.[1] || '').toLowerCase();
const isTest = p => /(^|\/)[^/]*Tests?(\/|\.swift$)/.test(p);
const countLines = s => (s.length ? s.split('\n').length - (s.endsWith('\n') ? 1 : 0) : 0);

function parseTargets(pbx) {
  const out = [];
  const re = /\/\* ([^*]+?) \*\/ = \{\s*isa = PBXNativeTarget;([\s\S]*?)\n\t\t\};/g;
  for (let m; (m = re.exec(pbx));) {
    const type = m[2].match(/productType = "?([^";]+)"?;/)?.[1] || '';
    out.push({ name: m[1].trim(), type: type.replace('com.apple.product-type.', '') });
  }
  return out;
}

const kind = t => /watchapp|watchkit/.test(t.type) || /watch/i.test(t.name) ? 'Watch'
  : /unit-test|ui-testing/.test(t.type) ? 'Tests'
  : /framework|library/.test(t.type) ? 'Library'
  : /app-extension|extensionkit/.test(t.type) ? 'Extension'
  : /application/.test(t.type) ? 'iPhone' : 'Other';

async function codeStats(g, sha, tree) {
  const files = (tree?.tree || []).filter(f => f.type === 'blob' && f.path.startsWith(DIR));
  const swift = files.filter(f => ext(f.path) === 'swift');
  const toRead = swift.slice(0, MAX_RAW_FILES);
  const lines = new Map();
  await Promise.all(toRead.map(async f => {
    const t = await g.text(raw(sha, f.path));
    if (t != null) lines.set(f.path, countLines(t));
  }));
  let readBytes = 0, readLines = 0;
  for (const f of toRead) if (lines.has(f.path)) { readBytes += f.size; readLines += lines.get(f.path); }
  const bytesPerLine = readLines ? readBytes / readLines : 32;
  const estimated = swift.some(f => !lines.has(f.path));
  for (const f of swift) if (!lines.has(f.path)) lines.set(f.path, Math.round(f.size / bytesPerLine));

  // Lines by folder: the first folder under ios/, or the second level when everything sits in one folder.
  const groupBy = depth => {
    const out = {};
    for (const f of swift) {
      const parts = f.path.slice(DIR.length).split('/');
      const name = parts.length > depth + 1 ? parts.slice(0, depth + 1).join('/') : parts.slice(0, -1).join('/') || '(top level)';
      const k = out[name] ||= { folder: name, files: 0, lines: 0 };
      k.files++; k.lines += lines.get(f.path);
    }
    return Object.values(out);
  };
  let folders = groupBy(0);
  if (folders.length === 1 && swift.length > 1) folders = groupBy(1);
  const types = {};
  for (const f of files) {
    const e = ext(f.path) || 'other';
    const k = types[e] ||= { ext: e, files: 0, bytes: 0 };
    k.files++; k.bytes += f.size;
  }
  const pbxFile = files.find(f => f.path.endsWith('.xcodeproj/project.pbxproj'));
  let targets = [];
  if (pbxFile) {
    const pbx = await g.text(raw(sha, pbxFile.path));
    if (pbx) targets = parseTargets(pbx).map(t => ({ ...t, kind: kind(t) }));
  }
  const swiftLines = swift.reduce((s, f) => s + lines.get(f.path), 0);
  const testFiles = swift.filter(f => isTest(f.path));
  return {
    files: files.length,
    swiftFiles: swift.length,
    swiftLines,
    linesEstimated: estimated,
    testFiles: testFiles.length,
    testLines: testFiles.reduce((s, f) => s + lines.get(f.path), 0),
    bytes: files.reduce((s, f) => s + f.size, 0),
    folders: folders.sort((a, b) => b.lines - a.lines),
    types: Object.values(types).sort((a, b) => b.files - a.files).slice(0, 10),
    largest: swift.map(f => ({ path: f.path.slice(DIR.length), lines: lines.get(f.path) }))
      .sort((a, b) => b.lines - a.lines).slice(0, 8),
    xcodeProject: pbxFile ? pbxFile.path.slice(DIR.length).replace(/\/project\.pbxproj$/, '') : null,
    swiftPackage: files.some(f => /(^|\/)Package\.swift$/.test(f.path)),
    targets,
    truncated: !!tree?.truncated,
  };
}

// ---- Graphics loop progress (docs/claude/graphics-loop.md), used when ios/STATUS.json has no "graphics" block ----

const GRAPHICS_DOC = 'docs/claude/graphics-loop.md';
const MARK = { x: 'done', '~': 'doing', ' ': 'todo' };

/**
 * Pure: reads the loop's backlog ("- [x] 1. (note) Title", "[~]" = partly done) and the
 * "Paused until the owner says recode" bullets. Partly done items count half.
 */
export function parseGraphicsLoop(md) {
  const items = [], waiting = [];
  let cur = null, section = '';
  for (const line of String(md || '').split('\n')) {
    if (/^##\s/.test(line)) { section = line.replace(/^##\s+/, '').toLowerCase(); cur = null; continue; }
    const m = line.match(/^- \[([ x~])\]\s*(\d+)\.\s*(.*)$/i);
    if (m && section.startsWith('backlog')) { cur = { n: Number(m[2]), state: MARK[m[1].toLowerCase()], text: m[3].trim() }; items.push(cur); continue; }
    if (cur && /^\s{2,}\S/.test(line)) { cur.text += ' ' + line.trim(); continue; }
    cur = null;
    const w = line.match(/^- (.+)$/);
    if (w && section.startsWith('paused')) waiting.push(w[1].trim());
  }
  const out = items.map(({ n, state, text }) => {
    const p = text.match(/^\((.*?)\)\s*(.*)$/);
    const note = p ? p[1] : '', rest = p ? p[2] : text;
    const title = rest.split(/:\s/)[0].replace(/\.$/, '');
    return { n, state, title, detail: rest.slice(title.length).replace(/^[:.]\s*/, ''), note, weight: 1, done: state === 'done' ? 1 : state === 'doing' ? 0.5 : 0 };
  });
  const total = out.reduce((t, i) => t + i.weight, 0);
  const percent = total ? Math.round(100 * out.reduce((t, i) => t + i.weight * i.done, 0) / total) : null;
  return { items: out, percent, waitingForRecode: waiting, source: GRAPHICS_DOC, basis: 'Backlog items in the graphics loop; partly done items count half.' };
}

const slimCommit = c => ({
  sha: c.sha.slice(0, 7),
  url: c.html_url,
  message: (c.commit.message || '').split('\n')[0].slice(0, 140),
  date: c.commit.committer?.date || c.commit.author?.date,
  author: c.commit.author?.name || c.author?.login || '',
});

async function build(env, wanted) {
  const g = gh(env);
  const [branches, pulls] = await Promise.all([
    g.get('/branches?per_page=100'),
    g.get('/pulls?state=all&per_page=30&sort=updated&direction=desc'),
  ]);
  const { name: branch, status } = await pickBranch(g, branches, wanted);
  const head = branches.find(b => b.name === branch)?.commit?.sha;

  const [commits, tree, compare, checks, loopDoc] = await Promise.all([
    g.get(`/commits?sha=${encodeURIComponent(branch)}&path=ios&per_page=100`, { allow404: true }),
    head ? g.get(`/git/trees/${head}?recursive=1`, { allow404: true }) : null,
    branch !== 'main' ? g.get(`/compare/main...${encodeURIComponent(branch)}`, { allow404: true }) : null,
    head ? g.get(`/commits/${head}/check-runs?per_page=30`, { allow404: true }) : null,
    g.text(raw('main', GRAPHICS_DOC)),
  ]);

  const iosCommits = (commits || []).map(slimCommit);
  const code = await codeStats(g, head, tree);
  const prs = (pulls || [])
    .filter(p => p.head?.ref === branch || IOS_NAME.test(p.title) || IOS_NAME.test(p.head?.ref || ''))
    .slice(0, 8)
    .map(p => ({
      number: p.number, title: p.title, url: p.html_url, branch: p.head?.ref, draft: p.draft,
      state: p.merged_at ? 'merged' : p.state, updated: p.updated_at, created: p.created_at, merged: p.merged_at,
    }));

  return {
    generated: new Date().toISOString(),
    repo: `${OWNER}/${REPO}`,
    branch,
    branchUrl: `https://github.com/${OWNER}/${REPO}/tree/${encodeURIComponent(branch)}/ios`,
    head: head ? head.slice(0, 7) : null,
    branches: branches.map(b => b.name).filter(n => n === 'main' || IOS_NAME.test(n)),
    aheadBy: compare?.ahead_by ?? null,
    behindBy: compare?.behind_by ?? null,
    commits: {
      total: iosCommits.length,
      capped: iosCommits.length >= 100,
      first: iosCommits.at(-1)?.date || null,
      last: iosCommits[0]?.date || null,
      dates: iosCommits.map(c => c.date),
      recent: iosCommits.slice(0, 12),
      authors: [...new Set(iosCommits.map(c => c.author))],
    },
    code,
    prs,
    checks: (checks?.check_runs || []).map(c => ({
      name: c.name, status: c.status, conclusion: c.conclusion, url: c.html_url, completed: c.completed_at,
    })),
    status: status || null,
    graphicsLoop: loopDoc ? parseGraphicsLoop(loopDoc) : null,
    githubCalls: g.calls(),
    authenticated: !!env.GITHUB_TOKEN,
  };
}

export async function iosProgress(request, env, ctx) {
  const url = new URL(request.url);
  const wanted = url.searchParams.get('branch');
  const force = url.searchParams.has('refresh');
  const cache = globalThis.caches?.default;
  const key = s => new Request(wanted ? `${s}?branch=${encodeURIComponent(wanted)}` : s);
  const headers = { 'cache-control': 'no-store', 'x-robots-tag': 'noindex' };

  if (cache && !force) {
    const hit = await cache.match(key(CACHE_FRESH));
    if (hit) return json({ ...(await hit.json()), cached: true }, 200, headers);
  }
  try {
    const data = await build(env, wanted);
    if (cache) {
      const body = JSON.stringify(data);
      ctx.waitUntil(Promise.all([
        cache.put(key(CACHE_FRESH), new Response(body, { headers: { 'cache-control': `max-age=${FRESH_SECONDS}` } })),
        cache.put(key(CACHE_LAST), new Response(body, { headers: { 'cache-control': 'max-age=2592000' } })),
      ]));
    }
    return json(data, 200, headers);
  } catch (e) {
    console.error(e);
    const last = cache && await cache.match(key(CACHE_LAST));
    if (last) return json({ ...(await last.json()), cached: true, stale: true, warning: e.message }, 200, headers);
    return json({ error: e.message }, 502, headers);
  }
}
