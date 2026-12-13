// Pages for search engines: a course guide and one page per hole, plus sitemap.xml and robots.txt.
//
// The app itself is one screen drawn by JavaScript, with nothing on it for Google to read. These are plain HTML pages
// built from the app's own hole data (par, yardages by tee, handicap) every time the site is built, so they can never
// disagree with the app. Only facts the app holds are stated: no bunker counts, green sizes or playing tips, which the
// data cannot vouch for. Every page says the site is unofficial.
//
//   /course/           scorecard, totals, questions people search for
//   /holes/<n>/        that hole: par, yards from each tee, handicap, a 3D picture (public/holes/hole-<n>.jpg), link into the app
//   /sitemap.xml, /robots.txt
import { readFileSync } from "node:fs";

export const ORIGIN = "https://www.milesgrant.golf";
const TEES = [["champ", "Blue"], ["mens", "White"], ["womens", "Red"]];
const esc = s => String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
const ordinal = n => n + (n % 100 >= 11 && n % 100 <= 13 ? "th" : ["th", "st", "nd", "rd"][n % 10] || "th");
const compass = (a, b) => {
  const brg = (Math.atan2((b.lng - a.lng) * Math.cos(a.lat * Math.PI / 180), b.lat - a.lat) * 180 / Math.PI + 360) % 360;
  return ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"][Math.round(brg / 45) % 8];
};

export function readHoles() {
  const src = readFileSync(new URL("../../src/App.jsx", import.meta.url), "utf8");
  const m = src.match(/const HOLES = (\[[\s\S]*?\n\]);/);
  if (!m) throw new Error("HOLES not found in src/App.jsx");
  return new Function(`return ${m[1]}`)();
}

const CSS = `
*{box-sizing:border-box}body{margin:0;background:#0a1c12;color:#f0ead6;font:18px/1.55 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Helvetica,Arial,sans-serif}
a{color:#e6c45c}main{max-width:760px;margin:0 auto;padding:18px 16px 40px}
header{display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap;max-width:760px;margin:0 auto;padding:14px 16px 0}
.brand{font:700 22px Georgia,"Times New Roman",serif;color:#d4af37;text-decoration:none}.tag{font-size:13px;letter-spacing:.08em;text-transform:uppercase;color:#9fb8a6}
h1{font:700 34px/1.15 Georgia,"Times New Roman",serif;color:#f0ead6;margin:18px 0 6px}h2{font:700 24px Georgia,"Times New Roman",serif;color:#d4af37;margin:30px 0 8px}
.sub{font-size:20px;font-weight:700;color:#d4af37;margin:0 0 14px}
.cta{display:block;text-align:center;background:#d4af37;color:#0b1a10;font-weight:800;font-size:20px;text-decoration:none;padding:16px;border-radius:14px;margin:20px 0}
table{width:100%;border-collapse:collapse;font-size:17px;margin:10px 0}th,td{padding:8px 6px;text-align:center;border-bottom:1px solid #2d5a3d}
th{color:#9fb8a6;font-size:13px;letter-spacing:.06em;text-transform:uppercase}td:first-child,th:first-child{text-align:left}tr.tot td{font-weight:800;color:#d4af37}
img{display:block;width:100%;height:auto;border-radius:14px;border:1px solid #2d5a3d;margin:14px 0;background:#0f2818}
.holes{display:grid;grid-template-columns:repeat(auto-fill,minmax(96px,1fr));gap:8px;margin:10px 0}.holes a{display:block;text-align:center;padding:12px 4px;border:1px solid #2d5a3d;border-radius:12px;text-decoration:none;background:#0f2818}
.nav{display:flex;justify-content:space-between;gap:10px;margin:22px 0}.nav a{flex:1;text-align:center;padding:12px;border:1px solid #2d5a3d;border-radius:12px;text-decoration:none;background:#0f2818}
footer{max-width:760px;margin:0 auto;padding:0 16px 40px;font-size:14px;color:#9fb8a6}dt{font-weight:800;color:#f0ead6;margin-top:14px}dd{margin:4px 0 0}`;

function page({ path, title, description, image, body, ld }) {
  const url = ORIGIN + path;
  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${esc(title)}</title>
<meta name="description" content="${esc(description)}">
<link rel="canonical" href="${url}">
<link rel="icon" type="image/svg+xml" href="/favicon.svg">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<meta name="theme-color" content="#0f2818">
<meta property="og:type" content="website">
<meta property="og:site_name" content="Miles Grant Golf">
<meta property="og:title" content="${esc(title)}">
<meta property="og:description" content="${esc(description)}">
<meta property="og:url" content="${url}">
<meta property="og:image" content="${ORIGIN}${image}">
<meta name="twitter:card" content="summary_large_image">
${ld.map(o => `<script type="application/ld+json">${JSON.stringify(o).replace(/</g, "\\u003c")}</script>`).join("\n")}
<style>${CSS}</style>
</head>
<body>
<header><a class="brand" href="/">Miles Grant Golf</a><span class="tag">Unofficial golf companion</span></header>
<main>
${body}
</main>
<footer>
<p>Miles Grant Golf was created by a Miles Grant member's son, free for all members and guests. It is unofficial: it is not made by, endorsed by or affiliated with Miles Grant Country Club. Yardages come from the scorecard.</p>
<p><a href="/">Open the app</a> · <a href="/course/">Course guide</a></p>
</footer>
</body>
</html>
`;
}
const crumbs = list => ({ "@context": "https://schema.org", "@type": "BreadcrumbList", itemListElement: list.map(([name, path], i) => ({ "@type": "ListItem", position: i + 1, name, item: ORIGIN + path })) });

export function buildSeo(today = new Date().toISOString().slice(0, 10)) {
  const H = readHoles(), out = [];
  const sum = (hs, f) => hs.reduce((a, h) => a + f(h), 0), yd = k => h => h.tees[k].yards, front = H.slice(0, 9), back = H.slice(9);
  const total = Object.fromEntries(TEES.map(([k]) => [k, sum(H, yd(k))])), par = sum(H, h => h.par);
  const count = p => H.filter(h => h.par === p).length, num = n => n.toLocaleString("en-US");
  const hardest = H.find(h => h.handicap === 1), easiest = H.find(h => h.handicap === 18);
  const longest = [...H].sort((a, b) => b.tees.champ.yards - a.tees.champ.yards)[0], shortest = [...H].sort((a, b) => a.tees.champ.yards - b.tees.champ.yards)[0];
  const row = h => `<tr><td><a href="/holes/${h.number}/">Hole ${h.number}</a></td><td>${h.par}</td><td>${h.handicap}</td>${TEES.map(([k]) => `<td>${h.tees[k].yards}</td>`).join("")}</tr>`;
  const totRow = (name, hs) => `<tr class="tot"><td>${name}</td><td>${sum(hs, h => h.par)}</td><td></td>${TEES.map(([k]) => `<td>${num(sum(hs, yd(k)))}</td>`).join("")}</tr>`;
  const holeGrid = `<div class="holes">${H.map(h => `<a href="/holes/${h.number}/">Hole ${h.number}<br><small>Par ${h.par} · ${h.tees.champ.yards}</small></a>`).join("")}</div>`;

  // ── Course guide ──
  const faq = [
    ["Is there a free GPS app for Miles Grant Country Club?", `Yes. Miles Grant Golf is a free golf GPS made only for Miles Grant. It shows the yards to the pin on every hole, a 3D map of the course, how far each shot went, and a scorecard. It opens in your phone's web browser at milesgrant.golf: there is nothing to download and nothing to pay.`],
    ["How long is the Miles Grant golf course?", `${num(total.champ)} yards from the Blue tees, ${num(total.mens)} yards from the White tees and ${num(total.womens)} yards from the Red tees.`],
    ["What is par at Miles Grant?", `Par is ${par}: ${count(3)} par 3s, ${count(4)} par 4s and ${count(5)} par 5s.`],
    ["Which is the hardest hole at Miles Grant?", `By handicap, hole ${hardest.number}: a par ${hardest.par} of ${hardest.tees.champ.yards} yards from the Blue tees. The easiest by handicap is hole ${easiest.number}, a par ${easiest.par} of ${easiest.tees.champ.yards} yards.`],
    ["Which are the longest and shortest holes?", `The longest is hole ${longest.number} (par ${longest.par}, ${longest.tees.champ.yards} yards from the Blue tees). The shortest is hole ${shortest.number} (par ${shortest.par}, ${shortest.tees.champ.yards} yards).`],
    ["Is this the official Miles Grant Country Club app?", `No. It is an unofficial app created by a member's son, free for all members and guests. It is not made by or affiliated with the club.`],
    ["Do I need an account?", `No. You can play as a guest. A free account saves your rounds and puts you on the leaderboard.`],
  ];
  out.push({
    fileName: "course/index.html",
    source: page({
      path: "/course/", image: "/og.jpg",
      title: "Miles Grant Country Club scorecard and course guide | Miles Grant Golf",
      description: `Miles Grant Country Club, Stuart, Florida: 18 holes, par ${par}, ${num(total.champ)} yards. Scorecard with yardages for every hole from the Blue, White and Red tees, and a free GPS app.`,
      ld: [crumbs([["Miles Grant Golf", "/"], ["Course guide", "/course/"]]),
        { "@context": "https://schema.org", "@type": "FAQPage", mainEntity: faq.map(([q, a]) => ({ "@type": "Question", name: q, acceptedAnswer: { "@type": "Answer", text: a } })) }],
      body: `<h1>Miles Grant Country Club: scorecard and course guide</h1>
<p class="sub">18 holes · Par ${par} · ${num(total.champ)} yards · Stuart, Florida</p>
<p>Miles Grant is an 18-hole, par-${par} golf course on SE Miles Grant Road in Stuart, Florida, opened in 1972 and designed by Mark Mahannah. It has ${count(3)} par 3s, ${count(4)} par 4s and ${count(5)} par 5s, and plays ${num(total.champ)} yards from the Blue tees, ${num(total.mens)} from the White and ${num(total.womens)} from the Red.</p>
<a class="cta" href="/">Open the free GPS app</a>
<img src="/og.jpg" width="1200" height="630" alt="3D view of a green at Miles Grant Country Club in the Miles Grant Golf app">
<h2>Scorecard</h2>
<table>
<thead><tr><th>Hole</th><th>Par</th><th>Hcp</th>${TEES.map(([, n]) => `<th>${n}</th>`).join("")}</tr></thead>
<tbody>
${front.map(row).join("\n")}
${totRow("Out", front)}
${back.map(row).join("\n")}
${totRow("In", back)}
${totRow("Total", H)}
</tbody>
</table>
<h2>Hole by hole</h2>
${holeGrid}
<h2>Questions</h2>
<dl>${faq.map(([q, a]) => `<dt>${esc(q)}</dt><dd>${esc(a)}</dd>`).join("")}</dl>`,
    }),
  });

  // ── One page per hole ──
  for (const h of H) {
    const n = h.number, y = h.tees, nine = n <= 9 ? "front" : "back", inNine = n <= 9 ? n : n - 9;
    const notes = [];
    if (h.handicap === 1) notes.push("It is the number 1 handicap hole: the hardest on the card.");
    else if (h.handicap === 18) notes.push("It is the number 18 handicap hole: the easiest on the card.");
    else notes.push(`It is the number ${h.handicap} handicap hole of 18.`);
    if (h === longest) notes.push("It is the longest hole on the course.");
    if (h === shortest) notes.push("It is the shortest hole on the course.");
    const prev = H[(n + 16) % 18], next = H[n % 18];
    out.push({
      fileName: `holes/${n}/index.html`,
      source: page({
        path: `/holes/${n}/`, image: `/holes/hole-${n}.jpg`,
        title: `Hole ${n} at Miles Grant Country Club: par ${h.par}, ${y.champ.yards} yards | Miles Grant Golf`,
        description: `Hole ${n} at Miles Grant Country Club in Stuart, Florida: par ${h.par}, ${y.champ.yards} / ${y.mens.yards} / ${y.womens.yards} yards from the Blue / White / Red tees, handicap ${h.handicap}. 3D view and free GPS yardages.`,
        ld: [crumbs([["Miles Grant Golf", "/"], ["Course guide", "/course/"], [`Hole ${n}`, `/holes/${n}/`]])],
        body: `<h1>Hole ${n} at Miles Grant Country Club</h1>
<p class="sub">Par ${h.par} · ${y.champ.yards} yards · Handicap ${h.handicap}</p>
<img src="/holes/hole-${n}.jpg" width="800" height="1157" alt="3D view of hole ${n} at Miles Grant Country Club, from behind the tee looking to the green">
<p>Hole ${n} is a par ${h.par}, the ${ordinal(inNine)} hole of the ${nine} nine. It plays ${y.champ.yards} yards from the Blue tees, ${y.mens.yards} from the White and ${y.womens.yards} from the Red, toward the ${compass(y.mens, h.green)}. ${notes.join(" ")}</p>
<table>
<thead><tr><th>Tee</th><th>Yards</th><th>Par</th></tr></thead>
<tbody>${TEES.map(([k, name]) => `<tr><td>${name}</td><td>${y[k].yards}</td><td>${h.par}</td></tr>`).join("")}</tbody>
</table>
<a class="cta" href="/?hole=${n}">See your yards to the pin on hole ${n}: open the free app</a>
<p>The app uses your phone's GPS to show how far you are from the pin as you play hole ${n}, flies you over the hole in 3D before you tee off, and measures each shot.</p>
<div class="nav"><a href="/holes/${prev.number}/">‹ Hole ${prev.number}</a><a href="/course/">Scorecard</a><a href="/holes/${next.number}/">Hole ${next.number} ›</a></div>
<h2>All 18 holes</h2>
${holeGrid}`,
      }),
    });
  }

  // ── Sitemap and robots ──
  const urls = ["/", "/course/", ...H.map(h => `/holes/${h.number}/`)];
  out.push({ fileName: "sitemap.xml", source: `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${urls.map(u => `  <url><loc>${ORIGIN}${u}</loc><lastmod>${today}</lastmod></url>`).join("\n")}\n</urlset>\n` });
  out.push({ fileName: "robots.txt", source: `User-agent: *\nAllow: /\nDisallow: /api/\n\nSitemap: ${ORIGIN}/sitemap.xml\n` });
  return out;
}
