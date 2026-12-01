// Builds filecaddy.app into public/. Node 18+, no dependencies.
//   node build.mjs                      uses ./content
//   CONTENT_DIR=/path node build.mjs    uses another content folder (testing)
import { readFileSync, writeFileSync, mkdirSync, rmSync, cpSync, existsSync } from "node:fs";
import { createHash } from "node:crypto";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const contentDir = process.env.CONTENT_DIR || join(here, "content");
const out = join(here, "public");

const readJson = (name, fallback) => {
  const p = join(contentDir, name);
  if (!existsSync(p)) {
    const local = join(here, "content", name);
    if (name === "site.json" && existsSync(local)) return JSON.parse(readFileSync(local, "utf8"));
    console.warn(`  (no ${name}, using empty)`);
    return fallback;
  }
  return JSON.parse(readFileSync(p, "utf8"));
};

const site = readJson("site.json", {});
const tools = readJson("tools.json", []);
const categories = readJson("categories.json", []);
const glossary = readJson("glossary.json", []);
const guides = readJson("guides.json", []);
const compare = readJson("compare.json", {});
const roadmap = readJson("roadmap.json", {});
const webtools = readJson("webtools.json", []);
const aiPage = readJson("ai.json", null);
// Asset URLs carry a content hash (?v=…), so /assets/* can be cached for a year without visitors getting stale files.
const assetV = (...files) => { const h = createHash("sha256"); for (const f of files) h.update(readFileSync(join(here, "src", "assets", f))); return h.digest("hex").slice(0, 10); };
// A module that imports others is versioned by all of them (the import itself is stamped after the copy below).
const ASSET_DEPS = { "video-tool.js": ["video-tool.js", "fit-video.js"] };
const asset = (root, file) => `${root}assets/${file}?v=${assetV(...(ASSET_DEPS[file] || [file]))}`;

const URL_BASE = (site.url || "https://filecaddy.app").replace(/\/$/, "");
const CAT_ORDER = ["video", "audio", "images", "pdf", "files"];
const CAT_FALLBACK = {
  video: { slug: "video-tools-mac", name: "Video" }, audio: { slug: "audio-tools-mac", name: "Audio" },
  images: { slug: "image-tools-mac", name: "Images" }, pdf: { slug: "pdf-tools-mac", name: "PDF" },
  files: { slug: "file-tools-mac", name: "Files" },
};
const CAT_LABEL = { video: "Video tools", audio: "Audio tools", images: "Image tools", pdf: "PDF tools", files: "File tools" };
const catById = Object.fromEntries(CAT_ORDER.map((id) => [id, { id, ...CAT_FALLBACK[id], ...(categories.find((c) => c.id === id) || {}), label: CAT_LABEL[id] }]));
const arr = (x) => (Array.isArray(x) ? x : []);
const toolBySlug = Object.fromEntries(tools.map((t) => [t.slug, t]));
const toolsIn = (id) => tools.filter((t) => t.category === id);
// The pack: tools you can use today (every sidebar entry, HEIC to JPG included). Coming ones are counted apart.
const readyTools = tools.filter((t) => t.status !== "coming");
const TOOL_COUNT = readyTools.length;
const planned = arr(roadmap.planned);
const PLANNED_COUNT = planned.reduce((n, w) => n + arr(w.tools).length, 0);
const CADENCE = roadmap.cadence || "6–7 new tools every week";
const CADENCE_N = CADENCE.replace(/ new tools every week$/, "");

// ---------- helpers ----------
const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const abs = (path) => `${URL_BASE}/${path}`;
const ld = (obj) => `<script type="application/ld+json">${JSON.stringify(obj).replace(/</g, "\\u003c")}</script>`;
const plural = (n, w) => `${n} ${w}${n === 1 ? "" : "s"}`;
const sizeMB = (s) => {
  const m = String(s || "").trim().match(/^([\d.]+)\s*(KB|MB|GB)$/i);
  if (!m) return null;
  return parseFloat(m[1]) * ({ kb: 0.001, mb: 1, gb: 1000 }[m[2].toLowerCase()]);
};
const pct = (a, b) => {
  const x = sizeMB(a), y = sizeMB(b);
  if (!x || !y || y >= x) return "";
  return `−${Math.round((1 - y / x) * 100)}%`;
};
const badges = (t) => `${t.free ? '<span class="badge free">Free</span>' : ""}${t.status === "coming" ? '<span class="badge soon">Coming soon</span>' : ""}`;

// Page spec: review gate, byline/dates, sources, "how it was made", tracked download links.
const MAKER = "Inertia Projects";
const indexable = (item) => !!(item && item.review && item.review.reviewed && item.review.tested);
const fmtDate = (d) => {
  if (!d) return "";
  const t = new Date(`${d}T00:00:00Z`);
  return isNaN(t) ? String(d) : t.toLocaleDateString("en-GB", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" });
};
const go = (root, ct) => `${root}go/download?ct=${encodeURIComponent(ct)}`;
const byline = (root, item) => {
  const pub = item.published, upd = item.updated || item.published;
  return `<p class="byline">By <a href="${root}about/">${MAKER}</a>${pub ? ` · Published <time datetime="${esc(pub)}">${esc(fmtDate(pub))}</time>` : ""}${upd ? ` · Last updated <time datetime="${esc(upd)}">${esc(fmtDate(upd))}</time>` : ""}</p>`;
};
const testBox = (item) => item.test && item.test.result
  ? `<section class="band tight" aria-labelledby="test-h"><div class="wrap narrow"><div class="tested glass"><h2 id="test-h">We tested it</h2><p>${esc(item.test.result)}</p></div></div></section>` : "";
const sourcesHtml = (item) => arr(item.sources).length
  ? `<section class="band tight" aria-labelledby="src-h"><div class="wrap narrow"><h2 id="src-h" class="small2">Sources</h2><ol class="sources">${arr(item.sources).map((x) => `<li><a href="${esc(x.url)}" rel="noopener">${esc(x.title || x.url)}</a></li>`).join("")}</ol></div></section>` : "";
const madeLine = (item) => `<div class="wrap narrow band tight"><p class="made">${indexable(item) ? `Drafted with AI help, tested and checked by ${MAKER}.` : `Drafted with AI help. Testing and review by ${MAKER} in progress.`}</p></div>`;
const authorLd = () => ({ "@type": "Organization", name: MAKER, url: abs("about/") });
const pageLd = (item, path, name) => ({
  "@context": "https://schema.org", "@type": "WebPage", name, url: abs(path), author: authorLd(),
  ...(item.published ? { datePublished: item.published } : {}), ...(item.updated || item.published ? { dateModified: item.updated || item.published } : {}),
});
const ctaBand = (root, ct, heading, text) => `<section class="band tight" aria-labelledby="cta-${esc(ct)}"><div class="wrap cta glass">
 <h2 id="cta-${esc(ct)}">${esc(heading)}</h2><p class="lead" style="margin:0 0 20px">${esc(text)}</p>
 <a class="btn main" href="${go(root, ct)}">${site.downloadUrl ? "Download FileCaddy" : `Get it on ${esc(String(site.launchDate || "").replace(/ \d{4}$/, ""))}`}</a>
</div></section>`;
const tryText = () => `${site.trial}, then $${(arr(site.plans).find((p) => p.featured) || {}).price ?? 19} once for the whole pack, including every tool we add. Five tools are free forever.`;

const pages = []; // { path, title, summary, kind, keywords, text, index }
const write = (path, html) => {
  const file = path.endsWith(".html") || path.endsWith(".xml") || path.endsWith(".txt") || path.endsWith(".json") || path.startsWith("_")
    ? join(out, path) : join(out, path, "index.html");
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, html);
};

// ---------- shared pieces ----------
const icon = {
  search: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><circle cx="11" cy="11" r="6.5"/><path d="M20 20l-4.2-4.2"/></svg>',
  theme: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><circle cx="12" cy="12" r="8"/><path d="M12 4a8 8 0 0 0 0 16z" fill="currentColor"/></svg>',
};

const header = (root, current) => `<a class="skip" href="#main">Skip to content</a>
<header class="siteHead">
 <nav class="glass" aria-label="Main">
  <a class="mark" href="${root}"><i aria-hidden="true"><b></b></i>${esc(site.name)}</a>
  <div class="navLinks">
   <a href="${root}tools/"${current === "tools" ? ' aria-current="page"' : ""}>Tools</a>
   <a href="${root}new/"${current === "new" ? ' aria-current="page"' : ""}>What's new</a>
   <a href="${root}guides/"${current === "guides" ? ' aria-current="page"' : ""}>Guides</a>
   <a href="${root}pricing/"${current === "pricing" ? ' aria-current="page"' : ""}>Pricing</a>
   <a href="${root}privacy/"${current === "privacy" ? ' aria-current="page"' : ""}>Privacy</a>
  </div>
  <div class="navTools">
   <button type="button" class="iconBtn" data-open-search aria-label="Search the site">${icon.search}<span class="lbl">Search</span><kbd>⌘K</kbd></button>
   <button type="button" class="iconBtn" id="themeBtn" aria-label="Theme: system (change)">${icon.theme}<span class="lbl">System</span></button>
   <a class="btn main small" href="${go(root, "web_nav")}">${site.downloadUrl ? "Download" : "Get it"}</a>
  </div>
 </nav>
</header>`;

const footer = (root) => {
  const catCols = CAT_ORDER.map((id) => {
    const c = catById[id];
    const list = toolsIn(id);
    return `<div><h2><a href="${root}${esc(c.slug)}/">${esc(c.label)}</a></h2><ul>${list.map((t) => `<li><a href="${root}${esc(t.slug)}/">${esc(t.name)}</a></li>`).join("")}</ul></div>`;
  }).join("");
  return `<footer class="siteFoot band">
 <div class="wrap">
  <div class="footGrid">
   ${catCols}
   <div><h2>Learn</h2><ul>
    <li><a href="${root}guides/">Guides</a></li>${guides.slice(0, 6).map((g) => `<li><a href="${root}guides/${esc(g.slug)}/">${esc(g.h1)}</a></li>`).join("")}
    <li><a href="${root}glossary/">Glossary</a></li>
    <li><a href="${root}mcp/">Use with AI apps (MCP)</a></li>${webtools.map((w) => `<li><a href="${root}${esc(w.slug)}/">${esc(w.name)} (free, online)</a></li>`).join("")}
   </ul></div>
   <div><h2>${esc(site.name)}</h2><ul>
    <li><a href="${root}tools/">All tools</a></li>
    <li><a href="${root}new/">What's new</a></li>
    <li><a href="${root}pricing/">Pricing</a></li>
    <li><a href="${go(root, "web_footer")}">Download</a></li>
    <li><a href="${root}about/">About</a></li>
    <li><a href="${root}privacy/">Privacy</a></li>
    <li><a href="${root}security/">Security</a></li>
    <li><a href="mailto:${esc(site.supportEmail)}">${esc(site.supportEmail)}</a></li>
   </ul></div>
  </div>
  <div class="footBase"><span>© ${new Date().getFullYear()} ${MAKER} · ${esc(site.name)} · ${esc(site.domain)} · Made by ${MAKER}</span><span>${esc(site.requirements)}</span></div>
 </div>
</footer>`;
};

const searchDialog = `<dialog class="search" id="searchDialog" aria-label="Search">
 <div class="bar">${icon.search.replace('aria-hidden="true"', 'aria-hidden="true" width="18" height="18"')}
  <label class="sr" for="searchInput">Search tools, guides and terms</label>
  <input id="searchInput" type="search" placeholder="Search tools, guides and terms" autocomplete="off" role="combobox" aria-expanded="true" aria-controls="searchResults">
  <form method="dialog"><button class="iconBtn" aria-label="Close search">Esc</button></form>
 </div>
 <ul id="searchResults" role="listbox" aria-label="Results"></ul>
</dialog>`;

const layout = ({ path, title, description, body, jsonld = [], current = "", ogType = "website", noindex = false, ct = "web_page", head = () => "" }) => {
  const depth = path.split("/").filter(Boolean).length;
  const root = depth ? "../".repeat(depth) : "./";
  const canonical = abs(path);
  return `<!doctype html>
<html lang="en" data-root="${root}" data-ct="${esc(ct)}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>${esc(title)}</title>
<meta name="description" content="${esc(description)}">
<link rel="canonical" href="${esc(canonical)}">${noindex ? '\n<meta name="robots" content="noindex, follow">' : ""}
<meta property="og:type" content="${ogType}">
<meta property="og:site_name" content="${esc(site.name)}">
<meta property="og:title" content="${esc(title)}">
<meta property="og:description" content="${esc(description)}">
<meta property="og:url" content="${esc(canonical)}">
<meta property="og:image" content="${abs("assets/og.png")}">
<meta property="og:image:width" content="1200">
<meta property="og:image:height" content="630">
<meta property="og:image:alt" content="${esc(site.name)}: ${esc(site.tagline)}">
<meta name="twitter:card" content="summary_large_image">
<meta name="twitter:title" content="${esc(title)}">
<meta name="twitter:description" content="${esc(description)}">
<meta name="twitter:image" content="${abs("assets/og.png")}">
<meta name="color-scheme" content="light dark">
<link rel="preload" href="${root}assets/fonts/hanken-grotesk-latin-wght-normal.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="${asset(root, "site.css")}">
<script>try{var t=localStorage.getItem("fc-theme");if(t==="light"||t==="dark")document.documentElement.setAttribute("data-theme",t)}catch(e){}</script>
${jsonld.map(ld).join("\n")}${head(root)}
</head>
<body>
${header(root, current)}
<main id="main">
${body(root)}
</main>
${footer(root)}
${searchDialog}
<script src="${asset(root, "site.js")}" defer></script>
</body>
</html>
`;
};

const crumbsHtml = (root, items) => `<nav class="crumbs" aria-label="Breadcrumb"><a href="${root}">Home</a>${items.map(([name, href]) =>
  `<span aria-hidden="true">›</span>${href ? `<a href="${root}${href}">${esc(name)}</a>` : `<span aria-current="page">${esc(name)}</span>`}`).join("")}</nav>`;
const crumbsLd = (items) => ({
  "@context": "https://schema.org", "@type": "BreadcrumbList",
  itemListElement: [["Home", ""], ...items].map(([name, href], i) => ({ "@type": "ListItem", position: i + 1, name, item: abs(href || "") })),
});
const appLd = (extra = {}) => ({
  "@context": "https://schema.org", "@type": "SoftwareApplication", name: site.name, operatingSystem: "macOS 14 or later",
  applicationCategory: "UtilitiesApplication", url: URL_BASE + "/", author: authorLd(), creator: authorLd(), publisher: authorLd(),
  offers: { "@type": "Offer", price: String((arr(site.plans).find((p) => p.featured) || {}).price ?? 19), priceCurrency: "USD" },
  ...extra,
});
const faqLd = (faq) => ({
  "@context": "https://schema.org", "@type": "FAQPage",
  mainEntity: faq.map((f) => ({ "@type": "Question", name: f.q, acceptedAnswer: { "@type": "Answer", text: f.a } })),
});

/** An illustrated FileCaddy window (not a screenshot). */
const appWindow = ({ tool, preset, rows, big = false, sidebar }) => {
  const side = sidebar || ["Home", tool, "Convert Video", "Compress PDF", "Merge PDFs", "HEIC to JPG"].filter((v, i, a) => a.indexOf(v) === i).slice(0, 6);
  const rowsHtml = arr(rows).map((r) => {
    const p = r.after ? pct(r.before, r.after) : "";
    return `<li><span class="n">${esc(r.name)}</span><span class="s">${esc(r.before || "")}${r.after ? ` → ${esc(r.after)}` : ""}</span><span class="p">${esc(p || r.note || "")}</span></li>`;
  }).join("");
  const label = `Illustration of the ${site.name} ${tool} window${preset ? ` set to ${preset}` : ""}${arr(rows).length ? `, with ${plural(arr(rows).length, "file")}` : ""}`;
  return `<div class="appwin${big ? " big" : ""}" role="img" aria-label="${esc(label)}">
 <div class="side" aria-hidden="true"><div class="lights"><i></i><i></i><i></i></div>${side.map((s) => `<span${s === tool ? ' class="on"' : ""}>${esc(s)}</span>`).join("")}</div>
 <div class="main" aria-hidden="true">
  <div class="top"><b>${esc(tool)}</b>${preset ? `<span class="pchip">${esc(preset)}</span>` : ""}</div>
  <ul>${rowsHtml}</ul>
  <div class="foot"><span>Originals untouched · saved next to them</span><span class="run">Done</span></div>
 </div>
</div>`;
};
const toolWindow = (t, big = false) => appWindow({
  tool: t.name, preset: t.window?.preset, big,
  rows: arr(t.window?.rows).length ? t.window.rows : [{ name: "example file", note: "Ready" }],
});

/** "Part of the pack" box used on tool pages. */
const packBox = (root) => `<section class="band tight" aria-labelledby="pack-h"><div class="wrap"><div class="packBox glass">
 <div><p class="kicker">Part of the ${esc(site.name)} pack</p><h2 id="pack-h">${TOOL_COUNT} Mac tools in one app, ${esc(CADENCE)}</h2>
 <p>One download, one price, and every tool we add is included. Next up: ${esc(arr(planned[0] && planned[0].tools).slice(0, 3).map((x) => x.name).join(", "))}${arr(planned[0] && planned[0].tools).length > 3 ? " and more" : ""}.</p></div>
 <div class="ctas"><a class="btn ghost small" href="${root}tools/">See all ${TOOL_COUNT} tools</a><a class="btn ghost small" href="${root}new/">What's coming</a></div>
</div></div></section>`;

/** Compact tile for the pack grid; planned tiles have no page yet. */
const packTile = (root, t, when) => when
  ? `<li class="tile soon" data-cat="${esc(t.category)}" data-coming><b>${esc(t.name)}</b><span>${esc(t.summary)}</span><em>${esc(when)}</em></li>`
  : `<li class="tile" data-cat="${esc(t.category)}"><a href="${root}${esc(t.slug)}/"><b>${esc(t.name)}</b>${badges(t)}<span>${esc(t.summary)}</span></a></li>`;

const toolCard = (root, t) => `<a class="card glass" href="${root}${esc(t.slug)}/"><h3>${esc(t.name)}${badges(t)}</h3><p>${esc(t.summary || t.intro || "")}</p><span class="more">Open guide →</span></a>`;

const waitlist = (root, heading = `Out on ${site.launchDate}. New tools every week.`) => `<section class="band tight" id="waitlist" aria-labelledby="wl-h">
 <div class="wrap cta glass">
  <h2 id="wl-h">${esc(heading)}</h2>
  <p class="lead" style="margin:0">Leave your email for the download link and launch price on day one, then one short email per weekly drop with the new tools. Unsubscribe any time.</p>
  <form class="waitlist" name="waitlist" method="POST" data-netlify="true" netlify-honeypot="company">
   <input type="hidden" name="form-name" value="waitlist">
   <input type="hidden" name="source" value="">
   <p hidden><label>Company <input name="company"></label></p>
   <label class="sr" for="wl-email-${esc(root.length)}">Email address</label>
   <input type="email" id="wl-email-${esc(root.length)}" name="email" required placeholder="you@example.com" autocomplete="email">
   <button class="btn main" type="submit">Notify me</button>
   <p class="formMsg" role="status"></p>
  </form>
 </div>
</section>`;

const pricing = (root, withHeading = true) => `<section class="band${withHeading ? "" : " tight"}" id="pricing" aria-labelledby="price-h">
 <div class="wrap">
  ${withHeading ? `<h2 id="price-h">Pay once. Every new tool included.</h2>` : `<h2 id="price-h" class="sr">Plans</h2>`}
  <p class="lead" style="font-size:17px;margin:0">No subscription. The pack grows by ${esc(CADENCE_N)} tools a week, and every tool added in 1.x is yours at no extra cost. ${esc(site.refund)}.</p>
  <div class="prices">
   ${arr(site.plans).map((p) => `<div class="price glass${p.featured ? " pick" : ""}"><h3>${esc(p.name)}</h3><div class="amt">$${esc(p.price)}${p.price ? "<small>once</small>" : ""}</div><p>${esc(p.detail)}</p><a class="btn ${p.featured ? "main" : "ghost"} small" href="${go(root, "web_pricing")}">${p.price ? `Buy for $${esc(p.price)}` : "Download"}</a></div>`).join("")}
  </div>
  ${site.launchOffer ? `<p class="launch"><b>Launch week:</b> ${esc(site.launchOffer)}.</p>` : ""}
 </div>
</section>`;

const networkCalls = [
  ["Licence check", "When you activate, then about once a month. Sends your licence key and a random ID for this Mac. Works offline for 30 days."],
  ["Update check", "Once a day, and you can turn it off. Sends the app and macOS version."],
  ["Speech model", "The first time you use Transcribe in a language, macOS may need to download Apple's speech model for it. FileCaddy asks first. Your audio stays on your Mac."],
  ["Web Page to PDF", "Loads the page you give it, only when you run that tool, and nothing else."],
  ["Everything else", "Nothing. No file names, sizes or usage ever leave your Mac."],
];
const callsHtml = `<div class="calls glass">${networkCalls.map(([a, b]) => `<div><b>${esc(a)}</b><span>${esc(b)}</span></div>`).join("")}</div>`;

const promises = [
  ["Never bigger", "If a result isn't smaller, FileCaddy keeps your original and tells you. No more 58.2 MB turning into 58.1."],
  ["Never silent", "Every file ends done, skipped or failed, with the reason and what to try next."],
  ["Nothing to install", "No Homebrew, no Ghostscript, no Terminal. Every engine is inside the app."],
  ["Batches, in parallel", "Drop a folder of 500 photos. It keeps going past a bad file and shows one summary at the end."],
];

const homeFaq = [
  ["The pack", [
    { q: "How often do new tools arrive?", a: `About ${CADENCE_N} every week after launch. Each week's drop is listed on the What's new page.` },
    { q: "Do new tools cost extra?", a: "No. Every tool added during 1.x is included in the one-time price and arrives through the app's normal update." },
    { q: "Can I ask for a tool?", a: `Yes. Email ${site.supportEmail || "us"} with the job you want done. Requests decide what goes in the next drops.` },
  ]],
  ["Buying", [
    { q: "Is it a subscription?", a: "No. You pay once and keep the app. Every 1.x update is free; if there's ever a 2.0, owners get a discount." },
    { q: "What happens after the 7-day trial?", a: "The five free tools keep working forever. The rest ask you to buy, inline on the tool, never in a pop-up halfway through a job." },
    { q: "Can I move my licence to a new Mac?", a: "Yes, yourself: Settings › Licence › Deactivate this Mac, then enter the key on the new one." },
    { q: "Can I get a refund?", a: "Yes, within 30 days, no questions asked." },
  ]],
  ["The app", [
    { q: "Will it make my files worse?", a: "It never overwrites originals and never saves a result that's bigger than what you started with. Results are saved next to the original with a suffix like “-compressed”." },
    { q: "Which Macs does it run on?", a: "macOS 14 Sonoma or later, on Apple silicon and Intel. Video uses the Mac's hardware encoder, and the app tells you when it does." },
    { q: "Is it on the Mac App Store?", a: "No, it's sold on this site. The app is signed and notarized by Apple." },
  ]],
  ["Privacy", [
    { q: "Are my files uploaded?", a: "No. Every tool runs on your Mac. There's no account and no analytics." },
    { q: "When does the app go online?", a: "Only for the licence check, the update check (which you can turn off), loading the page you give Web Page to PDF, and, if your Mac doesn't have it yet, a one-time download of Apple's speech model for Transcribe." },
  ]],
];
const faqHtml = (groups) => `<div class="faqbox glass">${groups.map(([g, items]) => `<div class="faqGroup">${g ? `<h3>${esc(g)}</h3>` : ""}${items.map((f, i) => `<details${!g && i === 0 ? " open" : ""}><summary>${esc(f.q)}</summary><p>${esc(f.a)}</p></details>`).join("")}</div>`).join("")}</div>`;

// ---------- pages ----------
const addPage = (meta, html) => { pages.push({ index: true, ...meta }); write(meta.path, html); };

// Home
{
  const hero = toolBySlug["compress-video-mac"];
  const heroRows = arr(hero?.window?.rows).length ? hero.window.rows : [
    { name: "standup.mov", before: "412 MB", after: "9.6 MB" }, { name: "demo.mov", before: "58.2 MB", after: "9.4 MB" },
    { name: "bug.mp4", before: "31.5 MB", after: "8.9 MB" }, { name: "spinner.mp4", before: "6.1 MB", note: "Already fits" },
  ];
  const actionSlugs = ["compress-video-mac", "compress-pdf-mac", "heic-to-jpg-mac", "merge-pdf-mac"];
  const description = `${TOOL_COUNT} Mac tools in one app, ${CADENCE}. ${site.pitch}`;
  const body = (root) => `
<section class="band" aria-labelledby="hero-h" style="padding-top:clamp(28px,5vw,64px)">
 <div class="wrap packHero">
  <p class="kicker">One app · pay once · ${esc(CADENCE)}</p>
  <h1 id="hero-h">${TOOL_COUNT} Mac tools in one app.<br>More every week.</h1>
  <p class="lead">Compress, convert and fix videos, PDFs, images and audio, all on your Mac. The pack grows by ${esc(CADENCE_N)} tools every week, and every one is included when you pay once.</p>
  <div class="ctas"><a class="btn main" href="${go(root, "web_home")}">Get it on ${esc(String(site.launchDate || "").replace(/ \d{4}$/, ""))}</a><a class="btn ghost" href="${root}new/">See what's coming</a></div>
  <p class="note">${esc(site.trial)} · ${esc(site.requirements)} · Notarized by Apple</p>
 </div>
</section>

<section class="band tight" id="pack" aria-labelledby="pack-grid-h">
 <div class="wrap">
  <div class="packBar">
   <h2 id="pack-grid-h">What's in the pack</h2>
   <div class="packTabs" role="tablist" aria-label="Filter tools">
    <button type="button" role="tab" aria-selected="true" data-filter="all">All ${TOOL_COUNT}</button>
    ${CAT_ORDER.map((id) => `<button type="button" role="tab" aria-selected="false" data-filter="${id}">${esc(catById[id].name)} ${toolsIn(id).filter((t) => t.status !== "coming").length}</button>`).join("")}
    <button type="button" role="tab" aria-selected="false" data-filter="coming">Coming next ${PLANNED_COUNT + tools.filter((t) => t.status === "coming").length}</button>
   </div>
  </div>
  <ul class="packGrid" id="packGrid">
   ${readyTools.map((t) => packTile(root, t)).join("")}
   ${tools.filter((t) => t.status === "coming").map((t) => packTile(root, t, "Coming soon")).join("")}
   ${planned.flatMap((w) => arr(w.tools).map((t) => packTile(root, t, w.date))).join("")}
  </ul>
  <p class="note">Coming next is planned, not promised; the order changes with what people ask for. <a href="${root}new/">See the weekly drops</a>.</p>
 </div>
</section>

<section class="band tight" aria-labelledby="drops-h">
 <div class="wrap split">
  <div><h2 id="drops-h">A bigger pack every week</h2><p class="lead" style="font-size:17px">${TOOL_COUNT} tools at launch, then ${esc(CADENCE_N)} more each week through the app's normal update. Nothing to buy again.</p><a class="btn ghost small" href="${root}new/">All drops and requests</a></div>
  <ol class="drops">
   <li class="glass"><b>Launch</b><span>${esc(roadmap.launch && roadmap.launch.date || site.launchDate)}</span><p>${TOOL_COUNT} tools across video, audio, images, PDF and files.</p></li>
   ${planned.map((w) => `<li class="glass"><b>${esc(w.label)}</b><span>${esc(w.date)} · planned</span><p>${esc(arr(w.tools).map((x) => x.name).join(", "))}</p></li>`).join("")}
  </ol>
 </div>
</section>

<section class="band tight" aria-labelledby="gauge-h">
 <div class="wrap split even">
  <div>
   <p class="kicker">In the pack: Compress Video, Compress PDF, Compress Images</p><h2 id="gauge-h">Fit any file under any limit.</h2>
   <p class="lead" style="font-size:17px">Choose a destination and every file lands just under its limit, at the best quality that fits. Each attempt starts from the original, so quality never stacks up losses.</p>
   <a class="btn ghost small" href="${root}compress-video-mac/">How Compress Video works</a>
  </div>
  <div class="gauge glass">
   <div class="chips" role="group" aria-label="Where are the files going?" id="chips"></div>
   <div class="fig" id="fig" role="img" aria-label="Before and after sizes of example files, compressed to fit the chosen limit"></div>
   <div class="tally"><span>Example files, sizes rounded</span><span><strong id="saved">–</strong> saved</span></div>
  </div>
 </div>
</section>

<section class="band tight" aria-labelledby="action-h">
 <div class="wrap">
  <h2 id="action-h">See it in action</h2>
  <p class="lead" style="font-size:17px">Every tool in the pack opens on its own screen with only the settings it needs. Illustrations below; screenshots come with the release.</p>
  ${actionSlugs.map((s) => toolBySlug[s]).filter(Boolean).map((t) => `<div class="action">
   <div><p class="kicker">${esc(catById[t.category]?.name || "")}</p><h3 style="font-size:clamp(24px,2.6vw,32px);font-weight:400;letter-spacing:-.02em">${esc(t.h1)}</h3><p>${esc(t.intro || t.summary)}</p><a class="more" href="${root}${esc(t.slug)}/">${esc(t.name)} →</a></div>
   ${toolWindow(t)}
  </div>`).join("")}
 </div>
</section>

<section class="band tight" aria-labelledby="promise-h">
 <div class="wrap">
  <h2 id="promise-h">Every tool in the pack follows the same rules</h2>
  <div class="promises" style="margin-top:24px">${promises.map(([h, p]) => `<div class="glass"><h3>${esc(h)}</h3><p>${esc(p)}</p></div>`).join("")}</div>
 </div>
</section>

${arr(compare.builtIns).length ? `<section class="band tight" aria-labelledby="mac-h">
 <div class="wrap">
  <h2 id="mac-h">Already on your Mac, and what FileCaddy adds</h2>
  <p class="lead" style="font-size:17px">Preview, QuickTime and Finder are good at a lot. Here's where they stop.</p>
  <div class="scroll glass" style="padding:6px 8px"><table class="compare">
   <thead><tr><th scope="col">Job</th><th scope="col">Built into macOS</th><th scope="col">With ${esc(site.name)}</th></tr></thead>
   <tbody>${arr(compare.builtIns).map((r) => `<tr><td data-l="Job">${r.slug ? `<a href="${root}${esc(r.slug)}/">${esc(r.job)}</a>` : esc(r.job)}</td><td data-l="Built into macOS">${esc(r.macos)}</td><td data-l="With ${esc(site.name)}">${esc(r.fileCaddy)}</td></tr>`).join("")}</tbody>
  </table></div>
 </div>
</section>` : ""}

${arr(compare.instead).length ? `<section class="band tight" aria-labelledby="inst-h">
 <div class="wrap">
  <h2 id="inst-h">One app instead of several</h2>
  <p class="lead" style="font-size:17px">The single-purpose apps you'd otherwise buy, one job each.</p>
  <div class="instead">${arr(compare.instead).map((i) => `<div class="glass"><span>${esc(i.kind)}</span>${i.typical ? `<b>${esc(i.typical)}</b>` : ""}${i.note ? `<p class="soft" style="margin:6px 0 0;font-size:15px">${esc(i.note)}</p>` : ""}</div>`).join("")}<div class="glass total"><span>${esc(site.name)}, all of it</span><b>$${esc((arr(site.plans).find((p) => p.featured) || {}).price ?? 19)} once</b></div></div>
 </div>
</section>` : ""}



<section class="band tight" aria-labelledby="privacy-h">
 <div class="wrap split">
  <div><h2 id="privacy-h">Your files never leave your Mac.</h2><p class="lead" style="font-size:17px">No account, no analytics, no crash reports. This is the complete list of times the app goes online.</p><a class="btn ghost small" href="${root}privacy/">Privacy details</a></div>
  ${callsHtml}
 </div>
</section>

${pricing(root)}

<section class="band tight" aria-labelledby="faq-h">
 <div class="wrap split"><h2 id="faq-h">Questions</h2>${faqHtml(homeFaq)}</div>
</section>

${waitlist(root)}`;
  addPage({ path: "", title: `${site.name}: ${TOOL_COUNT} Mac tools in one app`, summary: site.pitch, kind: "Page", text: description },
    layout({ path: "", ct: "web_home", title: `${site.name}: ${TOOL_COUNT} Mac tools in one app, more every week`, description: `${TOOL_COUNT} Mac tools for video, PDFs, images and audio in one app, ${CADENCE}. All on-device. Pay once; new tools included.`.slice(0, 155), body,
      jsonld: [appLd({ description: site.pitch }), faqLd(homeFaq.flatMap(([, f]) => f))] }));
}

// All tools
addPage({ path: "tools/", title: "All tools", summary: "Every FileCaddy tool, by category.", kind: "Page" },
  layout({ path: "tools/", current: "tools", ct: "web_tools", title: `All ${site.name} tools for Mac`, description: `Every ${site.name} tool for video, audio, images, PDFs and files, all on-device.`,
    jsonld: [crumbsLd([["All tools", "tools/"]])],
    body: (root) => `<section class="band"><div class="wrap">${crumbsHtml(root, [["All tools"]])}
  <h1 class="page">All ${TOOL_COUNT} tools</h1><p class="lead">The whole ${esc(site.name)} pack today, ${esc(CADENCE)} after launch. Five are free forever. <a href="${root}new/">What's coming next</a>.</p>
  ${CAT_ORDER.map((id) => `<h2 style="margin-top:36px"><a href="${root}${esc(catById[id].slug)}/" style="text-decoration:none">${esc(catById[id].name)}</a></h2><div class="cards">${toolsIn(id).map((t) => toolCard(root, t)).join("")}</div>`).join("")}
 </div></section>${ctaBand(root, "web_tools", "Every tool, one app", tryText())}` }));

// What's new: weekly tool drops
addPage({ path: "new/", title: "What's new", summary: `${TOOL_COUNT} tools at launch, ${CADENCE}. Weekly drops and what's planned next.`, kind: "Page",
  text: planned.map((w) => `${w.label} (${w.date}): ${arr(w.tools).map((x) => x.name).join(", ")}`).join("\n") },
  layout({ path: "new/", current: "new", ct: "web_new", title: `What's new in ${site.name}: weekly tool drops`,
    description: `${site.name} adds ${CADENCE} to the pack. See what's in the launch and what's planned for the next weeks.`.slice(0, 155),
    jsonld: [crumbsLd([["What's new", "new/"]])],
    body: (root) => `<section class="band"><div class="wrap">${crumbsHtml(root, [["What's new"]])}
  <h1 class="page">New tools every week</h1>
  <p class="lead">${esc(site.name)} launches with ${TOOL_COUNT} tools on ${esc(site.launchDate)}, then adds ${esc(CADENCE_N)} more every week through the app's normal update. Every tool added in 1.x is included in the one-time price.</p>
  <div class="ctas"><a class="btn main" href="${go(root, "web_new")}">Get it on ${esc(String(site.launchDate || "").replace(/ \d{4}$/, ""))}</a><a class="btn ghost" href="mailto:${esc(site.supportEmail)}?subject=Tool%20request">Request a tool</a></div>
 </div></section>
<section class="band tight" aria-labelledby="launch-h"><div class="wrap">
  <h2 id="launch-h">Launch · ${esc(roadmap.launch && roadmap.launch.date || site.launchDate)}</h2>
  <p class="lead" style="font-size:17px">${TOOL_COUNT} tools across video, audio, images, PDF and files.</p>
  <ul class="packGrid">${readyTools.map((t) => packTile(root, t)).join("")}${tools.filter((t) => t.status === "coming").map((t) => packTile(root, t, "Coming soon")).join("")}</ul>
 </div></section>
${planned.map((w, i) => `<section class="band tight" aria-labelledby="wk-${i}"><div class="wrap">
  <h2 id="wk-${i}">${esc(w.label)} · ${esc(w.date)} <span class="badge soon">Planned</span></h2>
  <ul class="packGrid">${arr(w.tools).map((t) => packTile(root, t, esc(catById[t.category] ? catById[t.category].name : ""))).join("")}</ul>
 </div></section>`).join("")}
<section class="band tight"><div class="wrap narrow"><div class="limits"><h2 style="font-size:20px;font-weight:700;margin:0">How the drops work</h2><ul>
  <li>${esc(roadmap.note || "Planned, not promised.")}</li>
  <li>New tools arrive through the app's update (Sparkle), so there's nothing to download from this site again.</li>
  <li>Want a tool? Email ${esc(site.supportEmail)} with the job you need done; requests decide the next drops.</li>
 </ul></div></div></section>
${waitlist(root)}` }));

// Tool pages
for (const t of tools) {
  const cat = catById[t.category] || { name: "", slug: "tools" };
  const related = arr(t.related).map((s) => toolBySlug[s]).filter(Boolean);
  const faq = arr(t.faq);
  const crumbs = [[cat.label || `${cat.name} tools`, `${cat.slug}/`], [t.name]];
  const body = (root) => `<section class="band" style="padding-top:clamp(24px,4vw,48px)">
 <div class="wrap">
  ${crumbsHtml(root, crumbs)}
  <div class="heroGrid">
   <div>
    <h1 class="page">${esc(t.h1)}${badges(t)}</h1>
    ${byline(root, t)}
    <p class="lead">${esc(t.intro)}</p>
    <div class="ctas"><a class="btn main" href="${go(root, `web_t_${t.slug}`)}">${t.status === "coming" ? "Get notified" : t.free ? "Get it free" : "Try it free for 7 days"}</a><a class="btn ghost" href="${root}${esc(cat.slug)}/">More ${esc(cat.name === "PDF" ? "PDF" : cat.name.toLowerCase())} tools</a></div>
    <p class="note">${t.free ? "Free forever, full batches, no watermark." : `${esc(site.trial)}, then $${esc((arr(site.plans).find((p) => p.featured) || {}).price ?? 19)} once.`} Runs on your Mac; nothing is uploaded.</p>
   </div>
   ${toolWindow(t, true)}
  </div>
 </div>
</section>
${arr(t.presets).length ? `<section class="band tight" aria-labelledby="pre-h"><div class="wrap"><h2 id="pre-h">Presets</h2><p class="lead" style="font-size:17px">Named by where the file is going, not by codec. Advanced settings are there when you want them.</p><ul class="presets">${arr(t.presets).map((p) => `<li class="glass"><b>${esc(p.name)}</b><span>${esc(p.detail)}</span></li>`).join("")}</ul></div></section>` : ""}
${arr(t.steps).length ? `<section class="band tight" aria-labelledby="how-h"><div class="wrap"><h2 id="how-h">How it works</h2><ol class="steps">${arr(t.steps).map((s) => `<li class="glass"><p>${esc(s)}</p></li>`).join("")}</ol></div></section>` : ""}
${arr(t.features).length ? `<section class="band tight" aria-labelledby="feat-h"><div class="wrap"><h2 id="feat-h">What you get</h2><div class="cards">${arr(t.features).map((f) => `<div class="feature glass"><h3>${esc(f.title)}</h3><p>${esc(f.body)}</p></div>`).join("")}</div></div></section>` : ""}
${t.builtIn ? `<section class="band tight" aria-labelledby="mac-h"><div class="wrap"><h2 id="mac-h">Built into macOS vs ${esc(site.name)}</h2><div class="versus glass"><div><h3>${esc(t.builtIn.app)}</h3><p>${esc(t.builtIn.does)}</p></div><div><h3>${esc(site.name)}</h3><p>${esc(t.builtIn.fileCaddyAdds)}</p></div></div></div></section>` : ""}
${arr(t.limits).length ? `<section class="band tight" aria-labelledby="lim-h"><div class="wrap narrow"><div class="limits"><h2 id="lim-h" style="font-size:20px;font-weight:700;margin:0">Good to know</h2><ul>${arr(t.limits).map((l) => `<li>${esc(l)}</li>`).join("")}</ul></div></div></section>` : ""}
${faq.length ? `<section class="band tight" aria-labelledby="faq-h"><div class="wrap split"><h2 id="faq-h">Questions</h2>${faqHtml([["", faq]])}</div></section>` : ""}
${testBox(t)}
${packBox(root)}
${related.length ? `<section class="band tight" aria-labelledby="rel-h"><div class="wrap"><h2 id="rel-h">Related tools</h2><div class="cards">${related.map((r) => toolCard(root, r)).join("")}</div></div></section>` : ""}
${sourcesHtml(t)}
${ctaBand(root, `web_t_${t.slug}`, `${t.name}, on your Mac`, t.free ? "Free forever, full batches, no watermark." : tryText())}
${madeLine(t)}`;
  const jsonld = [appLd({ name: `${site.name}: ${t.name}`, description: t.metaDescription || t.summary, applicationSubCategory: t.name, isAccessibleForFree: !!t.free }), crumbsLd(crumbs.map(([n, h]) => [n, h || `${t.slug}/`])), pageLd(t, `${t.slug}/`, t.h1)];
  if (faq.length) jsonld.push(faqLd(faq));
  const text = [t.h1, t.intro, ...arr(t.presets).map((p) => `${p.name}: ${p.detail}`), ...arr(t.steps), ...arr(t.features).map((f) => `${f.title}: ${f.body}`),
    t.builtIn ? `${t.builtIn.app}: ${t.builtIn.does} ${site.name}: ${t.builtIn.fileCaddyAdds}` : "", ...arr(t.limits), ...faq.map((f) => `Q: ${f.q} A: ${f.a}`)].filter(Boolean).join("\n");
  addPage({ path: `${t.slug}/`, title: t.name, summary: t.summary, kind: "Tool", keywords: arr(t.searchTerms).join(" "), text, index: indexable(t) },
    layout({ path: `${t.slug}/`, current: "tools", noindex: !indexable(t), ct: `web_t_${t.slug}`, title: t.metaTitle || `${t.h1} · ${site.name}`, description: t.metaDescription || t.summary || "", body, jsonld }));
}

// Category hubs
for (const id of CAT_ORDER) {
  const c = catById[id];
  const list = toolsIn(id);
  const slugs = new Set(list.map((t) => t.slug));
  const relGuides = guides.filter((g) => arr(g.tools).some((s) => slugs.has(s)));
  const crumbs = [[c.label]];
  const body = (root) => `<section class="band"><div class="wrap">
  ${crumbsHtml(root, crumbs)}
  <h1 class="page">${esc(c.h1 || `${c.name} tools for Mac`)}</h1>
  ${c.intro ? `<p class="lead">${esc(c.intro)}</p>` : ""}
  ${arr(c.highlights).length ? `<ul class="presets" style="margin-bottom:28px">${arr(c.highlights).map((h) => `<li class="glass"><span style="color:var(--ink)">${esc(h)}</span></li>`).join("")}</ul>` : ""}
  <div class="cards">${list.map((t) => toolCard(root, t)).join("")}</div>
  ${relGuides.length ? `<h2 style="margin-top:44px">Guides</h2><div class="cards">${relGuides.map((g) => `<a class="card glass" href="${root}guides/${esc(g.slug)}/"><h3>${esc(g.h1)}</h3><p>${esc(g.metaDescription || g.intro || "")}</p><span class="more">Read →</span></a>`).join("")}</div>` : ""}
 </div></section>${ctaBand(root, `web_c_${c.slug}`, `${c.label}, one app`, tryText())}`;
  addPage({ path: `${c.slug}/`, title: c.label, summary: c.intro || `${list.length} ${c.name === "PDF" ? "PDF" : c.name.toLowerCase()} tools`, kind: "Category", text: [c.h1, c.intro, ...arr(c.highlights)].filter(Boolean).join("\n") },
    layout({ path: `${c.slug}/`, current: "tools", ct: `web_c_${c.slug}`, title: c.metaTitle || `${c.name} tools for Mac · ${site.name}`, description: c.metaDescription || c.intro || "", body, jsonld: [crumbsLd([[c.label, `${c.slug}/`]])] }));
}

// Glossary
const glossaryIndexable = glossary.some(indexable);
addPage({ path: "glossary/", title: "Glossary", summary: "File formats and terms, explained plainly.", kind: "Page", index: glossaryIndexable },
  layout({ path: "glossary/", noindex: !glossaryIndexable, ct: "web_glossary", title: `Mac file glossary: formats and terms explained · ${site.name}`, description: "Plain explanations of bitrate, codecs, HEIC, DPI, OCR, EXIF and other terms you meet when compressing and converting files.",
    jsonld: [crumbsLd([["Glossary", "glossary/"]])],
    body: (root) => `<section class="band"><div class="wrap">${crumbsHtml(root, [["Glossary"]])}<h1 class="page">Glossary</h1><p class="lead">The terms you meet when compressing and converting files, in plain words.</p>
  <div class="termList">${[...glossary].sort((a, b) => a.term.localeCompare(b.term)).map((g) => `<a class="card glass" href="${root}glossary/${esc(g.slug)}/"><h3>${esc(g.term)}</h3><p>${esc(g.short)}</p></a>`).join("")}</div></div></section>` }));
for (const g of glossary) {
  const crumbs = [["Glossary", "glossary/"], [g.term]];
  const rel = arr(g.tools).map((s) => toolBySlug[s]).filter(Boolean);
  addPage({ path: `glossary/${g.slug}/`, title: g.term, summary: g.short, kind: "Term", text: [g.term, g.short, ...arr(g.body)].join("\n"), index: indexable(g) },
    layout({ path: `glossary/${g.slug}/`, ogType: "article", noindex: !indexable(g), ct: `web_glossary_${g.slug}`, title: `What is ${g.term}? · ${site.name} glossary`, description: g.short,
      jsonld: [crumbsLd([["Glossary", "glossary/"], [g.term, `glossary/${g.slug}/`]]), { "@context": "https://schema.org", "@type": "DefinedTerm", name: g.term, description: g.short, inDefinedTermSet: abs("glossary/") }, pageLd(g, `glossary/${g.slug}/`, `What is ${g.term}?`)],
      body: (root) => `<section class="band"><div class="wrap narrow">${crumbsHtml(root, crumbs)}<article class="prose"><h1 class="page">${esc(g.term)}</h1>${byline(root, g)}<p class="lead">${esc(g.short)}</p>${arr(g.body).map((p) => `<p>${esc(p)}</p>`).join("")}</article>
  ${rel.length ? `<h2 style="margin-top:36px;font-size:26px">Tools that use this</h2><div class="cards">${rel.map((t) => toolCard(root, t)).join("")}</div>` : ""}</div></section>
${testBox(g)}${sourcesHtml(g)}${ctaBand(root, `web_glossary_${g.slug}`, "Do it on your Mac", tryText())}${madeLine(g)}` }));
}

// Guides
const guidesIndexable = guides.some(indexable);
addPage({ path: "guides/", title: "Guides", summary: "How to get files under upload limits and more.", kind: "Page", index: guidesIndexable },
  layout({ path: "guides/", current: "guides", noindex: !guidesIndexable, ct: "web_guides", title: `Mac guides: compress, convert and send files · ${site.name}`, description: "Step-by-step guides for getting videos and PDFs under upload limits, converting iPhone photos and more, on your Mac.",
    jsonld: [crumbsLd([["Guides", "guides/"]])],
    body: (root) => `<section class="band"><div class="wrap">${crumbsHtml(root, [["Guides"]])}<h1 class="page">Guides</h1><p class="lead">Short, practical how-tos for the file jobs that come up every week.</p>
  <div class="cards">${guides.map((g) => `<a class="card glass" href="${root}guides/${esc(g.slug)}/"><h3>${esc(g.h1)}</h3><p>${esc(g.metaDescription || g.intro || "")}</p><span class="more">Read →</span></a>`).join("")}</div></div></section>` }));
for (const g of guides) {
  const crumbs = [["Guides", "guides/"], [g.h1]];
  const rel = arr(g.tools).map((s) => toolBySlug[s]).filter(Boolean);
  const text = [g.h1, g.intro, ...arr(g.sections).flatMap((s) => [s.h2, ...arr(s.body), ...arr(s.steps)])].filter(Boolean).join("\n");
  addPage({ path: `guides/${g.slug}/`, title: g.h1, summary: g.metaDescription || g.intro, kind: "Guide", text, index: indexable(g) },
    layout({ path: `guides/${g.slug}/`, current: "guides", ogType: "article", noindex: !indexable(g), ct: `web_g_${g.slug}`, title: g.metaTitle || `${g.h1} · ${site.name}`, description: g.metaDescription || g.intro || "",
      jsonld: [crumbsLd([["Guides", "guides/"], [g.h1, `guides/${g.slug}/`]]), { "@context": "https://schema.org", "@type": "Article", headline: g.h1, description: g.metaDescription || g.intro, author: authorLd(), publisher: authorLd(), ...(g.published ? { datePublished: g.published } : {}), ...(g.updated || g.published ? { dateModified: g.updated || g.published } : {}) }, ...(arr(g.faq).length ? [faqLd(arr(g.faq))] : [])],
      body: (root) => `<section class="band"><div class="wrap narrow">${crumbsHtml(root, crumbs)}<article class="prose"><h1 class="page">${esc(g.h1)}</h1>${byline(root, g)}<p class="lead">${esc(g.intro)}</p>
  <p><a class="btn main small" href="${go(root, `web_g_${g.slug}`)}">${site.downloadUrl ? "Download FileCaddy" : "Get FileCaddy"}</a></p>
  ${arr(g.sections).map((s) => `<h2>${esc(s.h2)}</h2>${arr(s.body).map((p) => `<p>${esc(p)}</p>`).join("")}${arr(s.steps).length ? `<ol class="guideSteps">${arr(s.steps).map((st) => `<li>${esc(st)}</li>`).join("")}</ol>` : ""}`).join("")}</article>
  ${arr(g.faq).length ? `<h2>Questions</h2>${arr(g.faq).map((f) => `<details><summary>${esc(f.q)}</summary><p>${esc(f.a)}</p></details>`).join("")}` : ""}
  ${rel.length ? `<h2 style="margin-top:36px;font-size:26px">Tools for this</h2><div class="cards">${rel.map((t) => toolCard(root, t)).join("")}</div>` : ""}</div></section>
${testBox(g)}${sourcesHtml(g)}${ctaBand(root, `web_g_${g.slug}`, "Do it in one drop", tryText())}${madeLine(g)}` }));
}

// Free browser tools: the job runs on the visitor's device (WebCodecs), nothing is uploaded. See TOOLS.md.
for (const w of webtools) {
  const path = `${w.slug}/`, ct = `web_w_${w.slug}`;
  const relTools = arr(w.tools).map((s) => toolBySlug[s]).filter(Boolean);
  const relGuides = arr(w.guides).map((s) => guides.find((g) => g.slug === s)).filter(Boolean);
  const targets = arr(w.targets);
  const def = targets.find((t) => t.default) || targets[0];
  const text = [w.h1, w.intro, ...arr(w.steps).flat(), ...arr(w.faq).flatMap((f) => [f.q, f.a])].filter(Boolean).join("\n");
  const tool = (root) => `<section id="tool" class="webtool glass" data-state="idle" data-suffix="${esc(w.suffix || "small")}" aria-label="${esc(w.name)}">
  <input id="file" type="file" accept="video/*,.mkv,.mov,.webm" hidden>
  <div data-show="idle"><div id="drop" class="drop" role="button" tabindex="0" aria-describedby="drop-sub">
   <svg class="dropIcon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 16V4m0 0-4 4m4-4 4 4"/><path d="M4 16v2a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-2"/></svg>
   <strong>Drop a video here or choose one</strong><span id="drop-sub" class="sub">MP4, MOV, WebM or MKV · stays on your device</span></div></div>
  <div data-show="ready"><div id="picked" class="picked" aria-live="polite"></div></div>
  <div data-show="idle ready"><fieldset><legend>Fit it under</legend><div id="targets" class="targets">
   ${targets.map((t) => `<div class="target"><input type="radio" name="target" id="t-${esc(t.id)}" value="${Number(t.bytes)}"${t === def ? " checked" : ""}><label for="t-${esc(t.id)}"><b>${esc(t.label)}</b><small>${esc(t.detail)}</small></label></div>`).join("")}
   <div class="target"><input type="radio" name="target" id="t-custom" value="custom"><label for="t-custom"><b>Custom</b><span class="customRow"><input id="custom-size" type="number" min="1" max="2000" step="1" value="25" inputmode="decimal" aria-label="Custom size in MB" disabled><small>MB</small></span></label></div>
  </div></fieldset></div>
  <div data-show="ready"><div class="ctas toolActions"><button id="start" class="btn main" type="button">Compress video</button><button id="choose-another" class="btn ghost" type="button">Choose another</button></div></div>
  <div data-show="working" aria-live="polite"><progress id="progress-bar" max="1" value="0" aria-label="Compression progress"></progress><p id="progress-text" class="progressText">Reading video…</p>
   <div class="ctas toolActions"><button id="cancel" class="btn ghost" type="button">Cancel</button></div><p class="note">Compressing on your device. Keep this tab open; nothing is being uploaded.</p></div>
  <div data-show="done" class="result"><video id="result-video" controls playsinline preload="metadata"></video><p id="result-summary" class="resultSummary" aria-live="polite"></p>
   <div class="ctas toolActions"><a id="download" class="btn main" href="#" download>Download MP4</a><button id="again" class="btn ghost" type="button">Compress another</button></div>
   <div class="pitch macOnly"><b>Got a whole folder of clips?</b><p>${esc(site.name)} for Mac compresses dozens at once, handles any length and format, and has ${TOOL_COUNT} file tools in one app. Pay once.</p><a href="${go(root, ct)}">See ${esc(site.name)} for Mac →</a></div></div>
  <div data-show="error"><div class="errorBox" role="alert"><strong id="error-title">Something went wrong.</strong><p id="error-hint"></p></div><div class="ctas toolActions"><button id="error-reset" class="btn ghost" type="button">Try another video</button></div></div>
 </section>`;
  addPage({ path, title: w.h1, summary: w.metaDescription || w.intro, kind: "Free tool", keywords: arr(w.searchTerms).join(", "), text, index: indexable(w) },
    layout({ path, current: "tools", noindex: !indexable(w), ct, title: w.metaTitle || `${w.h1} · ${site.name}`, description: w.metaDescription || w.intro || "",
      head: (root) => `\n<link rel="stylesheet" href="${asset(root, "tool.css")}">`,
      jsonld: [crumbsLd([["All tools", "tools/"], [w.h1, path]]),
        { "@context": "https://schema.org", "@type": "WebApplication", name: `${w.name} by ${site.name}`, url: abs(path), applicationCategory: "MultimediaApplication",
          operatingSystem: "Any (runs in the browser)", browserRequirements: "A browser with WebCodecs: recent Chrome, Edge, Safari or Firefox",
          offers: { "@type": "Offer", price: "0", priceCurrency: "USD" }, author: authorLd(), publisher: authorLd(),
          ...(w.published ? { datePublished: w.published } : {}), ...(w.updated || w.published ? { dateModified: w.updated || w.published } : {}) },
        ...(arr(w.faq).length ? [faqLd(w.faq)] : [])],
      body: (root) => `<section class="band"><div class="wrap narrow">${crumbsHtml(root, [["All tools", "tools/"], [w.h1]])}
  <h1 class="page">${esc(w.h1)}</h1>${byline(root, w)}<p class="lead">${esc(w.intro)}</p>
  ${arr(w.badges).length ? `<p class="toolBadges">${arr(w.badges).map((b) => `<span>${esc(b)}</span>`).join("")}</p>` : ""}
  ${tool(root)}
  <div class="prose">
   <h2>How to use it</h2><ol class="guideSteps">${arr(w.steps).map(([a, b]) => `<li><b>${esc(a)}</b> ${esc(b)}</li>`).join("")}</ol>
   ${w.table ? `<h2>${esc(w.table.h2)}</h2><div class="tableScroll"><table class="dataTable"><thead><tr>${arr(w.table.head).map((h) => `<th>${esc(h)}</th>`).join("")}</tr></thead><tbody>${arr(w.table.rows).map((r) => `<tr>${r.map((c) => `<td>${esc(c)}</td>`).join("")}</tr>`).join("")}</tbody></table></div>${w.table.note ? `<p class="note">${esc(w.table.note)}</p>` : ""}` : ""}
  </div>
  ${arr(w.faq).length ? `<h2>Questions</h2>${arr(w.faq).map((f) => `<details><summary>${esc(f.q)}</summary><p>${esc(f.a)}</p></details>`).join("")}` : ""}
  ${relGuides.length ? `<h2 style="margin-top:36px;font-size:26px">Guides</h2><ul>${relGuides.map((g) => `<li><a href="${root}guides/${esc(g.slug)}/">${esc(g.h1)}</a></li>`).join("")}</ul>` : ""}
  ${relTools.length ? `<h2 style="margin-top:36px;font-size:26px">In the Mac app</h2><div class="cards">${relTools.map((t) => toolCard(root, t)).join("")}</div>` : ""}</div></section>
${testBox(w)}${sourcesHtml(w)}${ctaBand(root, ct, `Every file tool your Mac needs`, tryText())}${madeLine(w)}
<script type="module" src="${asset(root, "video-tool.js")}"></script>` }));
}

// AI apps (MCP server and CLI): /mcp/. The app's Settings › AI apps links here.
if (aiPage) {
  const a = aiPage, path = `${a.slug}/`, ct = "web_ai";
  const text = [a.h1, a.intro, ...arr(a.prompts), ...arr(a.faq).flatMap((f) => [f.q, f.a])].join("\n");
  addPage({ path, title: a.h1, summary: a.metaDescription, kind: "Page", keywords: "mcp, claude, chatgpt, codex, cursor, vs code, ai", text, index: indexable(a) },
    layout({ path, noindex: !indexable(a), ct, title: a.metaTitle, description: a.metaDescription,
      jsonld: [crumbsLd([[a.h1, path]]), pageLd(a, path, a.h1), ...(arr(a.faq).length ? [faqLd(a.faq)] : [])],
      body: (root) => `<section class="band"><div class="wrap narrow">${crumbsHtml(root, [[a.h1]])}
  <article class="prose"><h1 class="page">${esc(a.h1)}</h1>${byline(root, a)}<p class="lead">${esc(a.intro)}</p>
  ${a.quickAnswer ? `<div class="tested glass" style="margin:0 0 22px"><h2 style="font-size:20px;margin:0 0 6px">Quick answer</h2><p style="margin:0">${esc(a.quickAnswer)}</p></div>` : ""}
  <p><a class="btn main small" href="${go(root, ct)}">${site.downloadUrl ? "Download FileCaddy" : "Get FileCaddy"}</a></p>
  <h2>Ask for things like</h2><ul>${arr(a.prompts).map((p) => `<li>${esc(p)}</li>`).join("")}</ul>
  <h2>Set it up in a minute</h2><ol class="guideSteps">${arr(a.setup).map(([x, y]) => `<li><b>${esc(x)}</b> ${esc(y)}</li>`).join("")}</ol>
  ${a.control ? `<h2>You stay in control</h2><p>${esc(a.control)}</p>` : ""}
  <h2>Works with</h2>${arr(a.groups).map((g) => `<h3>${esc(g.name)}</h3><ul>${arr(g.apps).map(([n, w]) => `<li><b>${esc(n)}</b>: ${esc(w)}</li>`).join("")}</ul>`).join("")}
  <h2>Any other MCP app</h2><p>${esc(a.manual)}</p><pre class="codeBlock"><code>${esc(a.snippet)}</code></pre>
  <h2>The tools AI apps get</h2><p>Each one runs the same engine as the tool in the FileCaddy window, so results match the app.</p>
  <div class="tableScroll"><table class="compare"><tbody>${[...readyTools.map((t) => [t.name, ({ "heic-to-jpg-mac": "heic_to_jpg", "batch-rename-files-mac": "rename_files" })[t.slug]
      || String(t.toolId || t.slug).replace(/-mac$/, "").replace(/-/g, "_"), t.summary || ""]),
    ["Suggest tools", "suggest_tools", "Which tools fit a set of files, with each file's kind and size."],
    ["Status", "filecaddy_status", "Version, licence, AI access and where results are saved. AI apps check this when something is missing."]]
    .map(([n, id, d]) => `<tr><td data-l="Tool"><b>${esc(n)}</b><br><code>${esc(id)}</code></td><td data-l="What it does">${esc(d)}</td></tr>`).join("")}</tbody></table></div>
  <h2>Scripts and the command line</h2><p>${esc(a.cli)}</p><pre class="codeBlock"><code>${esc(a.cliExample)}</code></pre>
  </article>
  ${arr(a.faq).length ? `<h2>Questions</h2>${arr(a.faq).map((f) => `<details><summary>${esc(f.q)}</summary><p>${esc(f.a)}</p></details>`).join("")}` : ""}
 </div></section>
${testBox(a)}${sourcesHtml(a)}${ctaBand(root, ct, "Every file tool your Mac needs, for you and your AI", tryText())}${madeLine(a)}` }));
}

// Pricing
const pricingFaq = [
  { q: "Is there a subscription?", a: "No. One payment, and the app is yours. Every 1.x update is free." },
  { q: "What's free?", a: "Compress, Convert and Resize Images, HEIC to JPG, Convert Audio and Merge PDFs work forever without paying: unlimited, full batches, no watermark." },
  { q: "How does the trial work?", a: "For 7 days every tool is unlocked, with no card and no account. After that the free tools keep working and the rest ask you to buy." },
  { q: "Can I move my licence?", a: "Yes. Settings › Licence › Deactivate this Mac, then enter your key on the new Mac." },
  { q: "Refunds?", a: "Within 30 days, no questions asked. Email " + site.supportEmail + "." },
  { q: "Who handles payment?", a: "Dodo Payments, which charges the right tax for your country and sends the receipt and licence key." },
];
addPage({ path: "pricing/", title: "Pricing", summary: "Pay once: $19 for 1 Mac, $29 for 3, $39 for 5.", kind: "Page" },
  layout({ path: "pricing/", current: "pricing", ct: "web_pricing", title: `Pricing · ${site.name}`, description: "FileCaddy is a one-time purchase: $19 for one Mac, $29 for three, $39 for five. Five tools are free forever. 7-day trial, 30-day refund.",
    jsonld: [crumbsLd([["Pricing", "pricing/"]]), faqLd(pricingFaq), appLd()],
    body: (root) => `<section class="band" style="padding-bottom:0"><div class="wrap">${crumbsHtml(root, [["Pricing"]])}<h1 class="page">Pay once. Keep it.</h1><p class="lead">${esc(site.trial)}. Five tools stay free forever.</p></div></section>
${pricing(root, false)}
<section class="band tight"><div class="wrap split"><h2>Questions</h2>${faqHtml([["", pricingFaq]])}</div></section>${ctaBand(root, "web_pricing", "Try every tool for 7 days", tryText())}` }));

// Download
addPage({ path: "download/", title: "Download", summary: `Out on ${site.launchDate}. Requirements and install steps.`, kind: "Page" },
  layout({ path: "download/", ct: "web_download", title: `Download ${site.name} for Mac`, description: `${site.name} for macOS 14 or later. Out on ${site.launchDate}; join the launch list for the download link.`,
    jsonld: [crumbsLd([["Download", "download/"]]), appLd()],
    body: (root) => `<section class="band"><div class="wrap narrow">${crumbsHtml(root, [["Download"]])}
  <h1 class="page">${site.downloadUrl ? `Download ${esc(site.name)}` : `${esc(site.name)} is out on ${esc(site.launchDate)}`}</h1>
  <p class="lead">${site.downloadUrl ? "Free to try for 7 days, no card." : "The download link goes to everyone on the launch list on day one."}</p>
  ${site.downloadUrl ? `<p><a class="btn main" href="${esc(site.downloadUrl)}">Download for Mac</a></p>` : ""}
  <div class="prose">
   <h2>Requirements</h2><p>${esc(site.requirements)}. About the size of a typical Mac utility; no extra downloads, except Apple's speech model, which macOS may need the first time you use Transcribe.</p>
   <h2>Installing</h2>
   <ol class="guideSteps"><li>Open the downloaded FileCaddy.dmg.</li><li>Drag FileCaddy into Applications.</li><li>Open it from Applications. The app is signed with an Apple Developer ID and notarized by Apple, so macOS opens it normally.</li><li>If macOS asks whether to open an app downloaded from the internet, choose Open.</li></ol>
   <h2>Updating</h2><p>FileCaddy checks for updates once a day and asks before installing. You can turn this off in Settings.</p>
   <h2>Uninstalling</h2><p>Drag FileCaddy from Applications to the Trash. Your files were never changed, so there's nothing to undo.</p>
  </div>
 </div></section>${waitlist(root, "Get the download link on launch day")}` }));

// Privacy
addPage({ path: "privacy/", title: "Privacy", summary: "Every network call the app makes, and what this site collects.", kind: "Page" },
  layout({ path: "privacy/", current: "privacy", title: `Privacy · ${site.name}`, description: "FileCaddy processes every file on your Mac. No account, no analytics. Here is every network call the app makes.",
    jsonld: [crumbsLd([["Privacy", "privacy/"]])],
    body: (root) => `<section class="band"><div class="wrap">${crumbsHtml(root, [["Privacy"]])}
  <div class="split"><div><h1 class="page">Your files never leave your Mac.</h1><p class="lead">Every tool runs on your Mac. There's no account, no analytics and no crash reporting in the app.</p></div>
  <div><h2 style="font-size:26px">Every time the app goes online</h2>${callsHtml}<p class="note">Settings › Privacy in the app shows the same list. A network monitor such as LuLu or Little Snitch will show only these connections.</p></div></div>
  <div class="prose" style="margin-top:36px">
   <h2>This website</h2>
   <p>This site uses no analytics and no cookies, and loads nothing from other companies: even the font is served from filecaddy.app. It's hosted on Cloudflare, which keeps standard server logs to run the service.</p>
   <p>If you join the launch list, your email address is stored with our host's form service and used once, to send the launch email. Ask ${esc(site.supportEmail)} to delete it at any time.</p>
   <h2>Buying</h2>
   <p>Payments go through Dodo Payments, the merchant of record, which handles your card details, tax and receipt. We receive your email and licence details, never your card.</p>
   <h2>Questions</h2><p>Email <a href="mailto:${esc(site.supportEmail)}">${esc(site.supportEmail)}</a>.</p>
  </div></div></section>` }));

// Security
addPage({ path: "security/", title: "Security", summary: "On-device processing, notarization, hardened runtime, no account.", kind: "Page" },
  layout({ path: "security/", title: `Security · ${site.name}`, description: "How FileCaddy keeps your files safe: on-device processing, Apple notarization, hardened runtime, no account, originals never overwritten.",
    jsonld: [crumbsLd([["Security", "security/"]])],
    body: (root) => `<section class="band"><div class="wrap">${crumbsHtml(root, [["Security"]])}<h1 class="page">Security</h1><p class="lead">What FileCaddy does, and doesn't do, with your files and your Mac.</p>
  <div class="cards">${[
    ["Processed on this Mac", "Every tool uses Apple's frameworks or engines bundled inside the app. Files are never uploaded, and the app works offline, apart from Web Page to PDF loading a link you give it."],
    ["Signed and notarized", "Each release is signed with an Apple Developer ID and notarized by Apple, which scans it for known malware before it can run."],
    ["Hardened runtime", "The app runs with macOS's hardened runtime, which blocks code injection and other tampering."],
    ["No account", "There's nothing to sign up for. A licence key unlocks the paid tools; it's stored in your Mac's Keychain."],
    ["Originals untouched", "Results are new files saved next to the originals or in a folder you choose. Nothing is overwritten, and a result that isn't smaller is never saved. Only Batch Rename, Organize Files into Folders and Fix File & Photo Dates change files where they are: their names, folders or dates."],
    ["Permissions, explained first", "FileCaddy asks for notifications when your first long job runs, and for speech recognition the first time you use Transcribe. It reads only the files you drop or choose."],
    ["Updates you can check", "Updates come through Sparkle with a signed feed, so the app only installs builds signed by us."],
    ["No surprises", "No default-app takeovers, no background agents, no settings you can't turn off."],
  ].map(([h, p]) => `<div class="feature glass"><h3>${esc(h)}</h3><p>${esc(p)}</p></div>`).join("")}</div>
  <p class="note" style="margin-top:24px">Found a security issue? Email <a href="mailto:${esc(site.supportEmail)}">${esc(site.supportEmail)}</a>.</p></div></section>` }));

// About
addPage({ path: "about/", title: "About", summary: `Who builds ${site.name}.`, kind: "Page" },
  layout({ path: "about/", ct: "web_about", title: `About ${site.name} · ${MAKER}`, description: `${site.name} is built by ${MAKER}, an independent studio making one Mac app for everyday file jobs, all on-device.`,
    jsonld: [crumbsLd([["About", "about/"]]), { "@context": "https://schema.org", "@type": "AboutPage", url: abs("about/"), mainEntity: { "@context": "https://schema.org", ...authorLd(), email: site.supportEmail } }],
    body: (root) => `<section class="band"><div class="wrap narrow">${crumbsHtml(root, [["About"]])}
  <article class="prose">
   <h1 class="page">Who builds ${esc(site.name)}</h1>
   <p class="lead">${esc(site.name)} is made by ${MAKER}, an independent studio. It's one app, built to do everyday file jobs well, on your Mac.</p>
   <h2>Why it exists</h2>
   <p>Getting a video under Discord's limit, a PDF under an upload limit or a folder of iPhone photos into JPGs shouldn't mean uploading private files to a website or learning codec settings. ${esc(site.name)} does those jobs on your Mac, with presets named by where the file is going.</p>
   <h2>How it's built</h2>
   <p>It's a native Mac app. Every tool runs on-device using Apple's frameworks or engines bundled in the app, so nothing needs installing and nothing is uploaded. Originals are never overwritten, and a result that isn't smaller is never saved.</p>
   <h2>How these pages are made</h2>
   <p>Pages on this site are drafted with AI help. ${MAKER} reads each one, checks the facts against the linked sources and runs the test described on the page on a Mac before it's listed in search engines. Each page shows when it was published and last updated.</p>
   <h2>Contact</h2>
   <p>Questions, bugs or a tool you'd like to see: <a href="mailto:${esc(site.supportEmail)}">${esc(site.supportEmail)}</a>.</p>
  </article></div></section>${ctaBand(root, "web_about", `Try ${site.name}`, tryText())}` }));

// 404
write("404.html", layout({ path: "404.html", noindex: true, title: `Page not found · ${site.name}`, description: "This page doesn't exist.",
  body: (root) => `<section class="band"><div class="wrap narrow"><h1 class="page">That page isn't here.</h1><p class="lead">Try the search (⌘K), or start from all tools.</p><div class="ctas"><a class="btn main" href="/tools/">All tools</a><a class="btn ghost" href="/">Home</a></div></div></section>` })
  .replace(/data-root="[^"]*"/, 'data-root="/"').replace(/href="\.\.\/assets\//g, 'href="/assets/').replace(/src="\.\.\/assets\//g, 'src="/assets/'));

// ---------- static assets, SEO files ----------
cpSync(join(here, "src"), out, { recursive: true });
{ // stamp the engine import so a new fit-video.js is never served from a year-long cache
  const f = join(out, "assets", "video-tool.js");
  if (existsSync(f)) writeFileSync(f, readFileSync(f, "utf8").replace("from './fit-video.js'", `from './fit-video.js?v=${assetV("fit-video.js")}'`));
}

const today = new Date().toISOString().slice(0, 10);
write("sitemap.xml", `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${pages.filter((p) => p.index).map((p) => `  <url><loc>${esc(abs(p.path))}</loc><lastmod>${today}</lastmod></url>`).join("\n")}
</urlset>
`);
write("robots.txt", `User-agent: *\nAllow: /\nDisallow: /go/\n\nSitemap: ${URL_BASE}/sitemap.xml\n`);
// Tracked download links: /go/download?ct=<token> → the download page (pre-launch: the waitlist). Netlify keeps the query string.
write("_redirects", `/go/download  /download/  302\n`);
write("search-index.json", JSON.stringify(pages.map((p) => ({ title: p.title, url: "/" + p.path, summary: p.summary || "", kind: p.kind, keywords: p.keywords || "" }))));
const listed = (slug) => pages.some((p) => p.path === `${slug}/` && p.index);
const toolLines = tools.filter((t) => listed(t.slug)).map((t) => `- [${t.name}](${abs(t.slug + "/")}): ${t.summary || ""}${t.free ? " (free)" : ""}${t.status === "coming" ? " (coming soon)" : ""}`).join("\n");
write("llms.txt", `# ${site.name}

> ${site.tagline} ${site.pitch} ${site.requirements}. ${site.trial}; $19 once for one Mac. No account, no uploads.

## Tools
${toolLines || "- [All tools](" + abs("tools/") + ")"}

## More
- [Pricing](${abs("pricing/")})
- [Privacy](${abs("privacy/")}): every network call the app makes
- [Security](${abs("security/")})
${guidesIndexable ? `- [Guides](${abs("guides/")})\n` : ""}${glossaryIndexable ? `- [Glossary](${abs("glossary/")})\n` : ""}- [About](${abs("about/")})
- [Full text for AI tools](${abs("llms-full.txt")})
`);
write("llms-full.txt", `# ${site.name} (${URL_BASE})

${site.tagline} ${site.pitch}
Requirements: ${site.requirements}. Trial: ${site.trial}. Pricing: ${arr(site.plans).map((p) => `${p.name} $${p.price}`).join(", ")}. ${site.refund}. ${site.updates}.

${pages.filter((p) => p.index && (p.kind === "Tool" || p.kind === "Guide")).map((p) => `## ${p.title}\nURL: ${abs(p.path)}\n${p.text || p.summary || ""}\n`).join("\n")}`);

console.log(`Built ${pages.length} pages into public/ (${tools.length} tools, ${glossary.length} terms, ${guides.length} guides).`);
