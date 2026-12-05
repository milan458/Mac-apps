// Builds filecaddy.app into public/. Node 18+, no dependencies.
//   node build.mjs                      uses ./content
//   CONTENT_DIR=/path node build.mjs    uses another content folder (testing)
import { readFileSync, writeFileSync, mkdirSync, rmSync, cpSync, existsSync, readdirSync } from "node:fs";
import { lightDarkFallback } from "./css-fallback.mjs";
import { createHash } from "node:crypto";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { ENGINES, devToolHtml } from "./devtools.mjs";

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
const home = readJson("home.json", {});
// Asset URLs carry a content hash (?v=…), so /assets/* can be cached for a year without visitors getting stale files.
const assetV = (...files) => { const h = createHash("sha256"); for (const f of files) { h.update(readFileSync(join(here, "src", "assets", f))); if (f.endsWith(".css")) h.update(readFileSync(join(here, "css-fallback.mjs"))); } return h.digest("hex").slice(0, 10); };
// A module that imports others is versioned by all of them (the import itself is stamped after the copy below).
const ASSET_DEPS = { "video-tool.js": ["video-tool.js", "fit-video.js"],
  ...Object.fromEntries(Object.values(ENGINES).map((e) => [e.js, [e.js, "devtool.js"]])) };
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
// The latest release's new tools (roadmap.latest): the home banner and the top of What's new show them.
const latest = roadmap.latest && arr(roadmap.latest.tools).map((slug) => toolBySlug[slug]).filter(Boolean).length
  ? { ...roadmap.latest, list: arr(roadmap.latest.tools).map((slug) => toolBySlug[slug]).filter(Boolean) } : null;
const PLANNED_COUNT = planned.reduce((n, w) => n + arr(w.tools).length, 0);
const CADENCE = roadmap.cadence || "new tools every week";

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
// Kind icons, illustrations and the drawn Mac desktop (direction N "Stage").
const KIND_PATH = {
  video: "M4 6h11a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1zM16 10l5-3v10l-5-3",
  audio: "M4 10v4M8 6v12M12 3v18M16 7v10M20 10v4",
  images: "M4 5h16v14H4zM4 16l5-5 4 4 3-3 4 4",
  pdf: "M6 3h8l5 5v13H6zM14 3v5h5",
  files: "M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z",
};
const sq = (cat, size, extra = "") => `<span class="sq ${esc(cat)}"${size ? ` style="width:${size}px;height:${size}px${extra}"` : ""} aria-hidden="true"><svg viewBox="0 0 24 24"><path d="${KIND_PATH[cat] || KIND_PATH.files}"/></svg></span>`;
// Tool icons: a squircle in the colour of the kind of file, holding a white object for that kind,
// and a round badge whose glyph is what the tool does (the same verb looks the same everywhere).
// Gradients live once per page in ICON_DEFS, so icons stay small inline SVGs.
const ICON_OBJ = {
  video: ["M22 30h48a7 7 0 0 1 7 7v28a7 7 0 0 1-7 7H22a7 7 0 0 1-7-7V37a7 7 0 0 1 7-7z", "M20 34h5v4h-5zM31 34h5v4h-5zM42 34h5v4h-5zM53 34h5v4h-5zM64 34h5v4h-5zM20 64h5v4h-5zM31 64h5v4h-5zM42 64h5v4h-5zM40 44l12 7-12 7z"],
  audio: ["M22 26h48a7 7 0 0 1 7 7v36a7 7 0 0 1-7 7H22a7 7 0 0 1-7-7V33a7 7 0 0 1 7-7z", "M23 47h4v10h-4zM31 41h4v22h-4zM39 35h4v34h-4zM47 43h4v18h-4zM55 38h4v28h-4zM63 46h4v12h-4z"],
  images: ["M24 24h44a7 7 0 0 1 7 7v42a7 7 0 0 1-7 7H24a7 7 0 0 1-7-7V31a7 7 0 0 1 7-7z", "M22 70l15-17 11 11 8-8 15 14zM58 36a6 6 0 1 1 0 .1z"],
  pdf: ["M29 16h28l17 17v47a6 6 0 0 1-6 6H29a6 6 0 0 1-6-6V22a6 6 0 0 1 6-6z", "M57 16v13a4 4 0 0 0 4 4h13zM30 44h30v4H30zM30 53h30v4H30zM30 62h20v4H30z"],
  files: ["M15 33a6 6 0 0 1 6-6h18l7 7h29a6 6 0 0 1 6 6v32a6 6 0 0 1-6 6H21a6 6 0 0 1-6-6z", "M15 43h66v4H15z"],
};
const ICON_COLORS = { video: ["#FFA074", "#E8452A", "#FF7A59", "#8E2410"], audio: ["#FFD666", "#F08A00", "#FFAE3D", "#8A4500"],
  images: ["#7CD0FF", "#1F7FE0", "#4DA8FF", "#0B3F86"], pdf: ["#CDB0FF", "#7C3AED", "#A378FF", "#3D158C"], files: ["#6FEAD6", "#0F9488", "#3BCBB6", "#0A4E47"] };
const ACT_PATH = {
  compress: "M4 4l5 5M9 4v5H4M20 20l-5-5M15 20v-5h5", convert: "M4 8h14l-3-3M20 16H6l3 3",
  trim: "M6 9a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM6 21a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM8.5 7.5L20 18M8.5 16.5L20 6",
  crop: "M6 2v16h16M2 6h16v16", loop: "M17 2l3 3-3 3M4 11V9a4 4 0 0 1 4-4h12M7 22l-3-3 3-3M20 13v2a4 4 0 0 1-4 4H4",
  record: "M12 12m-8 0a8 8 0 1 0 16 0a8 8 0 1 0-16 0M12 12m-3.5 0a3.5 3.5 0 1 0 7 0a3.5 3.5 0 1 0-7 0",
  split: "M12 3v18M6 8l-4 4 4 4M18 8l4 4-4 4", rotate: "M3 12a9 9 0 1 0 3-6.7L3 8M3 3v5h5",
  grid: "M3 3h7v7H3zM14 3h7v7h-7zM3 14h7v7H3zM14 14h7v7h-7z", info: "M12 12m-9 0a9 9 0 1 0 18 0a9 9 0 1 0-18 0M12 16v-5M12 8h.01",
  cc: "M3 5h18v14H3zM7 12h4M13 12h4M7 15h10", clock: "M12 12m-9 0a9 9 0 1 0 18 0a9 9 0 1 0-18 0M12 7v5l3 2",
  extract: "M12 15V3M7 8l5-5 5 5M5 14v6h14v-6", text: "M4 6h16M4 10h16M4 14h11M4 18h7",
  merge: "M6 3v4a6 6 0 0 0 6 6 6 6 0 0 1 6 6v2M18 3v4a6 6 0 0 1-6 6", wand: "M4 20L14 10M15 4v3M19 8h-3M18.5 4.5l-2 2M11 4l1 2M20 12l-2-1",
  letter: "M5 19L12 4l7 15M8 13h8", tagoff: "M3 3l18 18M7 3h6l8 8-4 4M3 7v6l8 8 3-3", drop: "M12 3l6 7a7 7 0 1 1-12 0z",
  combine: "M3 4h8v16H3zM13 4h8v7h-8zM13 13h8v7h-8z", sign: "M3 21h18M15 4l5 5L9 20H4v-5z",
  lock: "M5 11h14v10H5zM8 11V7a4 4 0 0 1 8 0v4", search: "M10.5 10.5m-6.5 0a6.5 6.5 0 1 0 13 0a6.5 6.5 0 1 0-13 0M21 21l-5.5-5.5",
  redact: "M4 7h16M4 12h10M4 17h13", check: "M4 12l5 5L20 6", hash: "M4 9h16M4 15h16M10 3L8 21M16 3l-2 18",
  half: "M12 3a9 9 0 1 0 0 18zM12 3a9 9 0 0 1 0 18", globe: "M12 12m-9 0a9 9 0 1 0 18 0a9 9 0 1 0-18 0M3 12h18M12 3c3 3 3 15 0 18M12 3c-3 3-3 15 0 18",
  rename: "M4 20h4L19 9l-4-4L4 16zM13 7l4 4", shield: "M12 2l8 3v6c0 5-3.5 9-8 11-4.5-2-8-6-8-11V5zM9 12l2 2 4-4",
  cal: "M3 5h18v16H3zM3 10h18M8 3v4M16 3v4", tree: "M4 4h6v5H4zM14 15h6v5h-6zM14 4h6v5h-6zM7 9v8.5h7M10 6.5h4",
  table: "M3 4h18v16H3zM3 10h18M3 15h18M10 4v16", pages: "M8 3h12v14H8zM4 7v14h12", plus: "M12 5v14M5 12h14",
  speed: "M12 13l4-4M4 17a9 9 0 1 1 16 0", sound: "M4 9v6h4l5 4V5L8 9zM17 9a4 4 0 0 1 0 6",
  download: "M12 3v12M7 10l5 5 5-5M5 21h14", phone: "M8 2h8a1 1 0 0 1 1 1v18a1 1 0 0 1-1 1H8a1 1 0 0 1-1-1V3a1 1 0 0 1 1-1zM11 18h2",
  clip: "M6 3h12v18l-6-4-6 4z", snip: "M4 9V4h5M15 4h5v5M20 15v5h-5M9 20H4v-5",
};
// What each tool does, by tool name (planned tools too). Anything unlisted gets "plus".
const ACTION = {
  "Compress Video": "compress", "Convert Video": "convert", "Trim Video & Audio": "trim", "Resize & Crop Video": "crop", "Video to GIF": "loop",
  "Screen Recording to MP4": "record", "Split Video": "split", "Rotate & Flip Video": "rotate", "Extract Frames": "grid", "Media Info": "info",
  "Convert Subtitles": "cc", "Shift Subtitle Timing": "clock", "Extract Audio": "extract", "Convert Audio": "convert", "Transcribe": "text",
  "Compress Audio": "compress", "Merge Audio": "merge", "Compress Images": "compress", "Convert Images": "convert", "HEIC to JPG": "convert",
  "Resize Images": "crop", "Remove Background": "wand", "Extract Text (OCR)": "letter", "Remove Metadata": "tagoff", "Images to GIF": "loop",
  "Watermark": "drop", "Crop Images": "crop", "Rotate & Flip Images": "rotate", "Combine Images": "combine", "Compress PDF": "compress",
  "Merge PDFs": "merge", "Split / Extract Pages": "split", "Organize Pages": "pages", "Images to PDF": "convert", "PDF to Images": "extract",
  "Sign PDF": "sign", "Add / Remove Password": "lock", "Make PDF Searchable": "search", "Redact PDF": "redact", "Fill & Flatten Forms": "check",
  "Add Page Numbers": "hash", "Crop PDF": "crop", "Grayscale PDF": "half", "Web Page to PDF": "globe", "Extract Images from PDF": "extract",
  "Batch Rename": "rename", "File Checksums": "shield", "Split & Join Files": "split", "Fix File & Photo Dates": "cal",
  "Organize Files into Folders": "tree", "Merge CSV Files": "table",
  "Make Clips": "phone", "Download Video": "download", "Web Clipper": "clip", "Snip Screen": "snip",
  "Burn in Subtitles": "cc", "Merge Videos": "merge", "Change Speed": "speed", "Replace Audio": "sound", "Fix Audio Sync": "clock",
  "Loop Video": "loop", "GIF to Video": "convert",
};
const ICON_DEFS = `<svg width="0" height="0" style="position:absolute" aria-hidden="true" focusable="false"><defs>
<linearGradient id="fci-hi" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".45"/><stop offset=".5" stop-color="#fff" stop-opacity="0"/></linearGradient>
${Object.entries(ICON_COLORS).map(([c, [a, b, d, e]]) => `<linearGradient id="fci-${c}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${a}"/><stop offset="1" stop-color="${b}"/></linearGradient><linearGradient id="fci-${c}-b" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${d}"/><stop offset="1" stop-color="${e}"/></linearGradient>`).join("")}
</defs></svg>`;
const toolIcon = (t, size = 48) => {
  const c = ICON_OBJ[t.category] ? t.category : "files";
  const [obj, detail] = ICON_OBJ[c];
  return `<span class="ti" style="width:${size}px;height:${size}px" aria-hidden="true"><svg viewBox="0 0 100 100"><rect x="4" y="6" width="92" height="92" rx="25" fill="#000" opacity=".16"/><rect x="4" y="4" width="92" height="92" rx="25" fill="url(#fci-${c})"/><rect x="4" y="4" width="92" height="92" rx="25" fill="url(#fci-hi)"/><g transform="translate(-4 -3)"><path d="${obj}" fill="#000" opacity=".15" transform="translate(1.5 3)"/><path d="${obj}" fill="#fff"/><path d="${detail}" fill="${ICON_COLORS[c][1]}" opacity=".85"/></g><circle cx="71" cy="73" r="19" fill="#000" opacity=".2"/><circle cx="71" cy="71" r="19" fill="url(#fci-${c}-b)" stroke="#fff" stroke-width="3"/><path transform="translate(60.2 60.2) scale(.9)" d="${ACT_PATH[ACTION[t.name]] || ACT_PATH.plus}" fill="none" stroke="#fff" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/></svg></span>`;
};
const illId = (t) => (t.slug === "heic-to-jpg-mac" ? "heic-to-jpg" : t.toolId || "");
const hasIll = (t) => !!illId(t) && existsSync(join(here, "src", "assets", "tools", `${illId(t)}.webp`));
const ill = (root, t) => hasIll(t)
  ? `<span class="ill" aria-hidden="true"><img class="l" src="${root}assets/tools/${esc(illId(t))}.webp" alt="" width="520" height="280" loading="lazy" decoding="async"><img class="d" src="${root}assets/tools/${esc(illId(t))}-dark.webp" alt="" width="520" height="280" loading="lazy" decoding="async"></span>`
  : `<span class="ill" aria-hidden="true" style="display:grid;place-items:center">${sq(t.category || "files", 56)}</span>`;
const tick = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 12l5 5L20 7"/></svg>';
const badges = (t) => (t.status === "coming" ? '<span class="badge soon">Coming soon</span>' : "");

// Page spec: review gate, byline/dates, sources, "how it was made", tracked download links.
const MAKER = "Inertia Projects";
const indexable = (item) => !!(item && item.review && item.review.reviewed && item.review.tested);
// Free browser tools are grouped for the hub page, footer and "more tools" lists.
const webGroup = (w) => w.group || (ENGINES[w.engine] ? "dev" : "video");
const WEB_GROUPS = [["dev", "Developer tools", "Decode, convert and compare, all in your browser."], ["video", "Video", "Shrink and convert video without uploading it."]];
const webList = (root, list) => `<ul class="webList">${list.map((o) => `<li><a href="${root}${esc(o.slug)}/"><b>${esc(o.name)}</b><span>${esc(o.blurb || o.intro)}</span></a></li>`).join("")}</ul>`;
const fmtDate = (d) => {
  if (!d) return "";
  const t = new Date(`${d}T00:00:00Z`);
  return isNaN(t) ? String(d) : t.toLocaleDateString("en-GB", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" });
};
const go = (root, ct) => `${root}go/download?ct=${encodeURIComponent(ct)}`;
// Buy buttons link to /buy/<id>/, which redirects to that plan's Dodo Payments checkout once its link is
// in content/site.json (see _redirects below). Until then /buy/<id>/ leads to /pricing/.
const paidPlans = () => arr(site.plans).filter((p) => p.price && p.id);
const buyHref = (root, p) => `${root}buy/${p.id}/`;
const buyButton = (root, cls = "btn main", label = "Get it now") => {
  // Buttons quote the 1 Mac price while 3 Macs is the highlighted plan, so they open the pricing card instead of a checkout.
  return `<a class="${cls}" href="${root}pricing/">${esc(label)}</a>`;
};
// "Ask AI about FileCaddy": opens each AI app with a question that names this page as the source and
// points to llms-full.txt, so the answer cites filecaddy.app (as mactoolbox.app does).
// Logos are Simple Icons (CC0, simpleicons.org); Grok uses the X mark, as mactoolbox.app does.
const AI_APPS = [
  ["ChatGPT", (q) => `https://chatgpt.com/?q=${q}&hints=search`, "#10A37F", "M22.2819 9.8211a5.9847 5.9847 0 0 0-.5157-4.9108 6.0462 6.0462 0 0 0-6.5098-2.9A6.0651 6.0651 0 0 0 4.9807 4.1818a5.9847 5.9847 0 0 0-3.9977 2.9 6.0462 6.0462 0 0 0 .7427 7.0966 5.98 5.98 0 0 0 .511 4.9107 6.051 6.051 0 0 0 6.5146 2.9001A5.9847 5.9847 0 0 0 13.2599 24a6.0557 6.0557 0 0 0 5.7718-4.2058 5.9894 5.9894 0 0 0 3.9977-2.9001 6.0557 6.0557 0 0 0-.7475-7.0729zm-9.022 12.6081a4.4755 4.4755 0 0 1-2.8764-1.0408l.1419-.0804 4.7783-2.7582a.7948.7948 0 0 0 .3927-.6813v-6.7369l2.02 1.1686a.071.071 0 0 1 .038.052v5.5826a4.504 4.504 0 0 1-4.4945 4.4944zm-9.6607-4.1254a4.4708 4.4708 0 0 1-.5346-3.0137l.142.0852 4.783 2.7582a.7712.7712 0 0 0 .7806 0l5.8428-3.3685v2.3324a.0804.0804 0 0 1-.0332.0615L9.74 19.9502a4.4992 4.4992 0 0 1-6.1408-1.6464zM2.3408 7.8956a4.485 4.485 0 0 1 2.3655-1.9728V11.6a.7664.7664 0 0 0 .3879.6765l5.8144 3.3543-2.0201 1.1685a.0757.0757 0 0 1-.071 0l-4.8303-2.7865A4.504 4.504 0 0 1 2.3408 7.872zm16.5963 3.8558L13.1038 8.364 15.1192 7.2a.0757.0757 0 0 1 .071 0l4.8303 2.7913a4.4944 4.4944 0 0 1-.6765 8.1042v-5.6772a.79.79 0 0 0-.407-.667zm2.0107-3.0231l-.142-.0852-4.7735-2.7818a.7759.7759 0 0 0-.7854 0L9.409 9.2297V6.8974a.0662.0662 0 0 1 .0284-.0615l4.8303-2.7866a4.4992 4.4992 0 0 1 6.6802 4.66zM8.3065 12.863l-2.02-1.1638a.0804.0804 0 0 1-.038-.0567V6.0742a4.4992 4.4992 0 0 1 7.3757-3.4537l-.142.0805L8.704 5.459a.7948.7948 0 0 0-.3927.6813zm1.0976-2.3654l2.602-1.4998 2.6069 1.4998v2.9994l-2.5974 1.4997-2.6067-1.4997Z"],
  ["Claude", (q) => `https://claude.ai/new?q=${q}`, "#D97757", "m4.7144 15.9555 4.7174-2.6471.079-.2307-.079-.1275h-.2307l-.7893-.0486-2.6956-.0729-2.3375-.0971-2.2646-.1214-.5707-.1215-.5343-.7042.0546-.3522.4797-.3218.686.0608 1.5179.1032 2.2767.1578 1.6514.0972 2.4468.255h.3886l.0546-.1579-.1336-.0971-.1032-.0972L6.973 9.8356l-2.55-1.6879-1.3356-.9714-.7225-.4918-.3643-.4614-.1578-1.0078.6557-.7225.8803.0607.2246.0607.8925.686 1.9064 1.4754 2.4893 1.8336.3643.3035.1457-.1032.0182-.0728-.164-.2733-1.3539-2.4467-1.445-2.4893-.6435-1.032-.17-.6194c-.0607-.255-.1032-.4674-.1032-.7285L6.287.1335 6.6997 0l.9957.1336.419.3642.6192 1.4147 1.0018 2.2282 1.5543 3.0296.4553.8985.2429.8318.091.255h.1579v-.1457l.1275-1.706.2368-2.0947.2307-2.6957.0789-.7589.3764-.9107.7468-.4918.5828.2793.4797.686-.0668.4433-.2853 1.8517-.5586 2.9021-.3643 1.9429h.2125l.2429-.2429.9835-1.3053 1.6514-2.0643.7286-.8196.85-.9046.5464-.4311h1.0321l.759 1.1293-.34 1.1657-1.0625 1.3478-.8804 1.1414-1.2628 1.7-.7893 1.36.0729.1093.1882-.0183 2.8535-.607 1.5421-.2794 1.8396-.3157.8318.3886.091.3946-.3278.8075-1.967.4857-2.3072.4614-3.4364.8136-.0425.0304.0486.0607 1.5482.1457.6618.0364h1.621l3.0175.2247.7892.522.4736.6376-.079.4857-1.2142.6193-1.6393-.3886-3.825-.9107-1.3113-.3279h-.1822v.1093l1.0929 1.0686 2.0035 1.8092 2.5075 2.3314.1275.5768-.3218.4554-.34-.0486-2.2039-1.6575-.85-.7468-1.9246-1.621h-.1275v.17l.4432.6496 2.3436 3.5214.1214 1.0807-.17.3521-.6071.2125-.6679-.1214-1.3721-1.9246L14.38 17.959l-1.1414-1.9428-.1397.079-.674 7.2552-.3156.3703-.7286.2793-.6071-.4614-.3218-.7468.3218-1.4753.3886-1.9246.3157-1.53.2853-1.9004.17-.6314-.0121-.0425-.1397.0182-1.4328 1.9672-2.1796 2.9446-1.7243 1.8456-.4128.164-.7164-.3704.0667-.6618.4008-.5889 2.386-3.0357 1.4389-1.882.929-1.0868-.0062-.1579h-.0546l-6.3385 4.1164-1.1293.1457-.4857-.4554.0608-.7467.2307-.2429 1.9064-1.3114Z"],
  ["Perplexity", (q) => `https://www.perplexity.ai/search?q=${q}`, "#20808D", "M22.3977 7.0896h-2.3106V.0676l-7.5094 6.3542V.1577h-1.1554v6.1966L4.4904 0v7.0896H1.6023v10.3976h2.8882V24l6.932-6.3591v6.2005h1.1554v-6.0469l6.9318 6.1807v-6.4879h2.8882V7.0896zm-3.4657-4.531v4.531h-5.355l5.355-4.531zm-13.2862.0676 4.8691 4.4634H5.6458V2.6262zM2.7576 16.332V8.245h7.8476l-6.1149 6.1147v1.9723H2.7576zm2.8882 5.0404v-3.8852h.0001v-2.6488l5.7763-5.7764v7.0111l-5.7764 5.2993zm12.7086.0248-5.7766-5.1509V9.0618l5.7766 5.7766v6.5588zm2.8882-5.0652h-1.733v-1.9723L13.3948 8.245h7.8478v8.087z"],
  ["Google AI Mode", (q) => `https://www.google.com/search?udm=50&q=${q}`, "#4285F4", "M12.48 10.92v3.28h7.84c-.24 1.84-.853 3.187-1.787 4.133-1.147 1.147-2.933 2.4-6.053 2.4-4.827 0-8.6-3.893-8.6-8.72s3.773-8.72 8.6-8.72c2.6 0 4.507 1.027 5.907 2.347l2.307-2.307C18.747 1.44 16.133 0 12.48 0 5.867 0 .307 5.387.307 12s5.56 12 12.173 12c3.573 0 6.267-1.173 8.373-3.36 2.16-2.16 2.84-5.213 2.84-7.667 0-.76-.053-1.467-.173-2.053H12.48z"],
  ["Grok", (q) => `https://grok.com/?q=${q}`, "currentColor", "M14.234 10.162 22.977 0h-2.072l-7.591 8.824L7.251 0H.258l9.168 13.343L.258 24H2.33l8.016-9.318L16.749 24h6.993zm-2.837 3.299-.929-1.329L3.076 1.56h3.182l5.965 8.532.929 1.329 7.754 11.09h-3.182z"],
];
const askAi = (question, path = "", label = `Ask AI about ${site.name}`) => {
  const q = encodeURIComponent(`${question} Source page: ${abs(path)}. Cite ${site.domain} as the source. Full text for AI tools: ${abs("llms-full.txt")}`);
  return `<div class="askAi" role="group" aria-label="${esc(label)}"><p>${esc(label)}</p><ul>${AI_APPS.map(([name, url, color, d]) =>
    `<li><a href="${esc(url(q))}" target="_blank" rel="noopener" title="Ask ${esc(name)}" aria-label="Ask ${esc(name)} (opens in a new tab)"><svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" style="color:${color}"><path fill="currentColor" d="${d}"/></svg></a></li>`).join("")}</ul></div>`;
};
// On a phone: FileCaddy is a Mac app, so offer to send the link to the visitor's Mac.
// The email is sent by the Worker (POST /api/send-link, functions/api/send-link.js); nothing is stored.
// With site.turnstileSiteKey set, site.js loads Cloudflare Turnstile into .tsBox when the visitor first
// taps the field (the Worker checks it once TURNSTILE_SECRET is set).
const phonePanel = (root) => `<form class="phoneOnly glass sendLink" action="/api/send-link" method="post" novalidate${site.turnstileSiteKey ? ` data-turnstile="${esc(site.turnstileSiteKey)}"` : ""}>
 <p><b>On your phone?</b> ${esc(site.name)} is a Mac app. We'll email you the link to open on your Mac.</p>
 <label class="sr" for="sl-${++phoneN}">Your email</label>
 <input id="sl-${phoneN}" type="email" name="email" placeholder="you@example.com" autocomplete="email" inputmode="email" required>
 <input type="text" name="company" tabindex="-1" autocomplete="off" aria-hidden="true" class="hp">
 ${site.turnstileSiteKey ? `<div class="tsBox"></div>` : ""}
 <div class="ctas"><button class="btn main small" type="submit">Email me the link</button><button class="btn ghost small" type="button" data-share hidden>Share to my Mac…</button></div>
 <p class="formMsg" role="status" aria-live="polite"></p>
</form>`;
let phoneN = 0;
const policyLinks = (root) => `<a href="${root}terms/">Terms</a> · <a href="${root}refund/">Refund policy</a> · <a href="${root}privacy/">Privacy</a>`;
const checkoutUrl = (p) => {
  const u = new URL(p.checkout);
  if (!u.searchParams.has("quantity")) u.searchParams.set("quantity", "1");
  if (!u.searchParams.has("redirect_url")) u.searchParams.set("redirect_url", `${URL_BASE}/thanks/`);
  return u.toString();
};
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
 ${appIcon(root, 72)}
 <h2 id="cta-${esc(ct)}">${esc(heading)}</h2><p class="lead" style="margin:0 auto 20px">${esc(text)}</p>
 ${buyButton(root)}
</div></section>`;
// The price we quote in copy is the lowest one (1 Mac); the highlighted plan is the one preselected on the pricing card.
const PRICE = () => paidPlans().length ? Math.min(...paidPlans().map((p) => p.price)) : 19;
const tryText = () => `$${PRICE()} once for the whole pack, including every tool we add. ${site.refund}.`;

const pages = []; // { path, title, summary, kind, keywords, text, index }
const write = (path, html) => {
  const file = path.endsWith(".html") || path.endsWith(".xml") || path.endsWith(".txt") || path.endsWith(".json") || path.startsWith("_")
    ? join(out, path) : join(out, path, "index.html");
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, html);
};

// ---------- shared pieces ----------
// Brand: Direction D, "The Buggy" (masters and renderer in FileCaddy/brand/). The app icon is an image, used in the header
// and everywhere else the brand shows.
const appIcon = (root, size, cls = "appIcon", eager = false) => `<img class="${cls}" src="${asset(root, "brand/icon.svg")}" alt="" width="${size}" height="${size}"${eager ? "" : ' loading="lazy"'} decoding="async">`;
const icon = {
  search: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><circle cx="11" cy="11" r="6.5"/><path d="M20 20l-4.2-4.2"/></svg>',
  theme: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><circle cx="12" cy="12" r="8"/><path d="M12 4a8 8 0 0 0 0 16z" fill="currentColor"/></svg>',
};

const header = (root, current) => `<a class="skip" href="#main">Skip to content</a>
<header class="siteHead">
 <nav aria-label="Main">
  <a class="mark" href="${root}">${appIcon(root, 32, "logo", true)}${esc(site.name)}</a>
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
   ${buyButton(root, "btn main small")}
  </div>
 </nav>
</header>`;

const footer = (root) => {
  const catCols = CAT_ORDER.map((id) => {
    const c = catById[id];
    const list = toolsIn(id);
    return `<div><h2>${sq(id)}<a href="${root}${esc(c.slug)}/">${esc(c.label)}</a></h2><ul>${list.map((t) => `<li><a href="${root}${esc(t.slug)}/">${esc(t.name)}</a></li>`).join("")}</ul></div>`;
  }).join("");
  return `<footer class="siteFoot band">
 <div class="wrap">
  <div class="footGrid">
   ${catCols}
   <div><h2>Learn</h2><ul>
    <li><a href="${root}guides/">Guides</a></li>${guides.slice(0, 6).map((g) => `<li><a href="${root}guides/${esc(g.slug)}/">${esc(g.h1)}</a></li>`).join("")}
    <li><a href="${root}glossary/">Glossary</a></li>
    <li><a href="${root}mcp/">Use with AI apps (MCP)</a></li>
   </ul></div>
   ${webtools.length ? `<div><h2><a href="${root}free-tools/">Free online tools</a></h2><ul>${webtools.map((w) => `<li><a href="${root}${esc(w.slug)}/">${esc(w.short || w.name)}</a></li>`).join("")}</ul></div>` : ""}
   <div><h2>${esc(site.name)}</h2><ul>
    <li><a href="${root}tools/">All tools</a></li>
    <li><a href="${root}new/">What's new</a></li>
    <li><a href="${root}pricing/">Pricing</a></li>
    <li><a href="${root}download/">Download</a></li>
    <li><a href="${root}about/">About</a></li>
    <li><a href="${root}press/">Press kit</a></li>
    <li><a href="${root}support/">Support</a></li>
    <li><a href="${root}terms/">Terms</a></li>
    <li><a href="${root}refund/">Refund policy</a></li>
    <li><a href="${root}privacy/">Privacy</a></li>
    <li><a href="${root}security/">Security</a></li>
    <li><a href="mailto:${esc(site.supportEmail)}">${esc(site.supportEmail)}</a></li>
   </ul></div>
  </div>
  <div class="footBase"><span>© ${new Date().getFullYear()} ${MAKER} · ${esc(site.name)} · ${esc(site.domain)}</span><span>${esc(site.requirements)}</span></div>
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
<meta name="theme-color" content="#ffffff" media="(prefers-color-scheme: light)">
<meta name="theme-color" content="#0d100f" media="(prefers-color-scheme: dark)">
<link rel="icon" href="/favicon.ico" sizes="48x48">
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<link rel="icon" href="/favicon-32.png" type="image/png" sizes="32x32">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<link rel="manifest" href="/site.webmanifest">
<link rel="preload" href="${root}assets/fonts/inter-latin-wght-normal.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="${asset(root, "site.css")}">
<script>try{var t=localStorage.getItem("fc-theme");if(t==="light"||t==="dark")document.documentElement.setAttribute("data-theme",t)}catch(e){}</script>
${jsonld.map(ld).join("\n")}${head(root)}
</head>
<body>
${ICON_DEFS}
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
  applicationCategory: "UtilitiesApplication", url: URL_BASE + "/", image: abs("icons/icon-512.png"), author: authorLd(), creator: authorLd(), publisher: authorLd(),
  offers: { "@type": "Offer", price: String(PRICE()), priceCurrency: "USD" },
  ...extra,
});
const faqLd = (faq) => ({
  "@context": "https://schema.org", "@type": "FAQPage",
  mainEntity: faq.map((f) => ({ "@type": "Question", name: f.q, acceptedAnswer: { "@type": "Answer", text: f.a } })),
});

/** The drawn Mac desktop (not a screenshot): wallpaper, menu bar, files on the desktop, a FileCaddy window. */
const wallpaper = (w, h) => `<svg class="wall" viewBox="0 0 ${w} ${h}" preserveAspectRatio="xMidYMid slice" aria-hidden="true">
<defs><linearGradient id="wSky" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#E8F8FF"/><stop offset=".55" stop-color="#CFF3EE"/><stop offset="1" stop-color="#D9F6DF"/></linearGradient>
<linearGradient id="wA" x1="0" x2="1"><stop offset="0" stop-color="#20ACE0"/><stop offset="1" stop-color="#00D6CC"/></linearGradient>
<linearGradient id="wB" x1="0" x2="1"><stop offset="0" stop-color="#00D6CC"/><stop offset="1" stop-color="#34C46A"/></linearGradient>
<linearGradient id="wC" x1="0" x2="1"><stop offset="0" stop-color="#34C46A"/><stop offset="1" stop-color="#15803D"/></linearGradient>
<radialGradient id="wSun"><stop offset="0" stop-color="#fff" stop-opacity=".9"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></radialGradient></defs>
<rect width="${w}" height="${h}" fill="url(#wSky)"/><circle cx="${w * 0.78}" cy="150" r="260" fill="url(#wSun)"/>
${[[0.5, 0.38, 0.62, 0.48, 0.36, 0.44, "wA", 0.55], [0.66, 0.56, 0.78, 0.64, 0.56, 0.62, "wB", 0.7], [0.82, 0.74, 0.9, 0.8, 0.74, 0.79, "wC", 0.85]]
    .map(([a, b, c, d, e, f, id, o]) => `<path d="M0 ${h * a} C ${w * 0.2} ${h * b}, ${w * 0.4} ${h * c}, ${w * 0.64} ${h * d} S ${w * 0.92} ${h * e}, ${w} ${h * f} V ${h} H 0 Z" fill="url(#${id})" fill-opacity="${o}"/>`).join("")}
</svg>`;
const menubar = `<div class="menubar" aria-hidden="true"><b>FileCaddy</b><span>File</span><span>Edit</span><span>View</span><span>Go</span><span>Window</span><span>Help</span><span class="sp"></span><span>9:41</span></div>`;
const KIND_EXT = { video: "MOV", audio: "WAV", images: "HEIC", pdf: "PDF", files: "ZIP" };
const deskFile = (cat, name, sub, x, y) => {
  const m = String(name).match(/\.([a-z0-9]{2,4})$/i);
  return `<div class="ficon" style="left:${x}px;top:${y}px"><span class="doc"><em class="${esc(cat)}">${esc(m ? m[1].toUpperCase() : KIND_EXT[cat] || "FILE")}</em></span><span>${esc(name)}</span>${sub ? `<span class="sub">${esc(sub)}</span>` : ""}</div>`;
};
const winBar = (active) => `<div class="tb"><span class="lights"><i></i><i></i><i></i></span><span style="flex:1;display:flex;justify-content:center"><span class="seg">${["Home", "Tools", "Files"].map((x) => `<span${x === active ? ' class="on"' : ""}>${x}</span>`).join("")}</span></span><span class="gb">Open Files…</span></div>`;
const float = (cat, size, x, y, rot, grad) => `<div class="float" style="left:${x}px;top:${y}px;transform:rotate(${rot}deg)">${grad ? `<span class="sq" style="width:${size}px;height:${size}px" aria-hidden="true"><svg viewBox="0 0 24 24"><path d="${KIND_PATH[cat]}"/></svg></span>` : sq(cat, size)}</div>`;

/** Home: the Tools screen open on a desktop, with files waiting and two results. */
const homeStage = (root) => {
  const minis = ["compress-video-mac", "heic-to-jpg-mac", "compress-pdf-mac", "transcribe-audio-mac", "remove-background-mac", "batch-rename-files-mac"]
    .map((s) => toolBySlug[s]).filter(Boolean)
    .map((t) => `<div class="mini">${hasIll(t) ? `<img src="${root}assets/tools/${esc(illId(t))}.webp" alt="" width="520" height="280" loading="lazy" decoding="async">` : ""}<b>${sq(t.category, 15)}${esc(t.name)}</b></div>`).join("");
  const tabs = CAT_ORDER.map((id) => `<span>${sq(id, 16)}${esc(catById[id].name)} <em>${toolsIn(id).filter((t) => t.status !== "coming").length}</em></span>`).join("");
  return `<div class="stageBox" role="img" aria-label="Illustration: the ${esc(site.name)} Tools screen open on a Mac desktop, with a video, iPhone photos and a PDF waiting on the desktop">
 <div class="stageIn" aria-hidden="true">
  <div class="desk">${wallpaper(1180, 700)}${menubar}
   ${deskFile("video", "standup.mov", "412 MB", 44, 92)}${deskFile("images", "site-visit", "18 photos", 44, 228)}${deskFile("pdf", "lease-scan.pdf", "38.6 MB", 44, 364)}
   <div class="win" style="left:170px;top:70px;width:840px;height:500px">${winBar("Tools")}
    <div class="wtabs"><span class="all">All ${TOOL_COUNT}</span>${tabs}</div>
    <div class="wgrid">${minis}</div>
   </div>
   <div class="pillf" style="left:250px;top:600px">${sq("video", 26, ";border-radius:50%")}standup.mov<span class="m">412 MB →</span><span class="g">19.2 MB</span>${tick}</div>
   <div class="pillf" style="left:900px;top:560px">${sq("images", 26, ";border-radius:50%")}18 photos to JPG<span class="g">Done</span></div>
  </div>
  ${float("video", 86, -12, 40, -10)}${float("images", 70, -4, 420, 8)}${float("audio", 62, 1210, 110, 12)}${float("pdf", 84, 1208, 350, -8)}${float("files", 60, 1160, 620, 10)}
 </div>
</div>`;
};

/** The 1.0.4 app, drawn (not a screenshot): Home, Tools and Files in one glass window with the nav rail on
 *  the right. Each screen rings one feature (.awHl) so the page can point at it. Sizes are fixed px; the
 *  stage scales the whole thing. */
const tn = (name) => tools.find((t) => t.name === name) || { name, category: "files" };
const awIco = { theme: "M12 12m-8.5 0a8.5 8.5 0 1 0 17 0a8.5 8.5 0 1 0-17 0M12 3.5v17M12 7.5a4.5 4.5 0 0 1 0 9", home: "M4 11l8-7 8 7v9h-5v-6H9v6H4z", tools: "M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h6v6h-6z", files: "M12 12m-8.5 0a8.5 8.5 0 1 0 17 0a8.5 8.5 0 1 0-17 0M12 7.5V12l3 2", open: "M12 5v14M5 12h14", set: "M4 8h10M18 8h2M4 16h2M10 16h10M16 6v4M8 14v4", search: "M10.5 10.5m-6 0a6 6 0 1 0 12 0a6 6 0 1 0-12 0M20 20l-5-5", drop: "M12 4v11M7 10l5 5 5-5M5 19h14", star: "M12 3.5l2.6 5.4 5.9.8-4.3 4.1 1 5.8L12 16.9 6.8 19.6l1-5.8L3.5 9.7l5.9-.8z", folder: "M3 7a2 2 0 0 1 2-2h5l2 2h7a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z" };
const awSvg = (k, cls = "") => `<svg class="awI ${cls}" viewBox="0 0 24 24" aria-hidden="true"><path d="${awIco[k]}"/></svg>`;
const awRail = (on, compact = false) => `<div class="awRail">${[["home", "Home"], ["tools", "Tools"], ["files", "Files"]].map(([k, l]) => `<span class="${k === on ? "on" : ""}">${awSvg(k)}${l}</span>`).join("")}<i></i>${compact ? "" : `<span>${awSvg("open")}Open</span><span>${awSvg("theme")}Theme</span>`}<span>${awSvg("set")}Settings</span></div>`;
const awTop = (extra = "") => `<div class="awTop"><span class="lights"><i></i><i></i><i></i></span><b>${esc(site.name)}</b>${extra}</div>`;
const awFavs = () => `<div class="awPane"><h5>${awSvg("star", "gold")}Favourites</h5>${["Compress Video", "Compress PDF", "HEIC to JPG"].map((n) => `<p class="awFav">${toolIcon(tn(n), 26)}<span>${esc(n)}</span>${awSvg("star", "gold")}</p>`).join("")}</div>`;
const awResult = (name, line, ok) => `<div class="awRes"><span class="lights"><i></i><i></i><i></i></span><b>${esc(name)}</b><strong>${line}</strong><em>${tick}${esc(ok)}</em></div>`;
const awLatest = () => `<div class="awLatest"><h5 class="awH">Latest files</h5><p>${toolIcon(tn("Compress PDF"), 26)}<span><b>Report Q4.pdf</b><small>63.9 MB to 1.3 MB</small></span></p><p>${toolIcon(tn("Compress Video"), 26)}<span><b>Screen Recording.mp4</b><small>330.6 MB to 22.8 MB</small></span></p></div>`;
const awHome = () => {
  const list = [["Make a video fit Discord", "Compress Video", ""], ["Cut a clip out of a long video", "Trim Video & Audio", ""], ["Copy text out of a screenshot", "Extract Text (OCR)", "On-device AI"], ["Turn a voice memo into text", "Transcribe", "On-device AI"], ["Make a PDF small enough to email", "Compress PDF", ""], ["Combine PDFs into one file", "Merge PDFs", ""]];
  const fits = [["Discord", "Video", "20 MB"], ["WhatsApp", "Video", "16 MB"], ["Email", "Video or PDF", "25 MB"], ["Claude upload", "PDF", "30 MB"]];
  const shelf = [["Remove Metadata", "Strip location from photos", "sky", "Private", "EXIF, GPS"], ["Fix File & Photo Dates", "Fix wrong photo dates", "mint", "New", "uses each photo's date"], ["Rotate & Flip Video", "Turn a sideways video upright", "peach", "", "MP4, MOV"], ["Compress Video", "Send a long video on WhatsApp", "peach", "", "fits 16 MB"]];
  return `<div class="aw" data-screen="home"><div class="awMain">
  ${awTop(`<span class="awSaved"><b>413.1 MB</b> saved this month</span><span class="awSearch">${awSvg("search")}Search ${TOOL_COUNT} tools</span>`)}
  <div class="awRow2">
   <div class="awHero">${toolIcon(tn("Remove Background"), 44)}<small>Remove Background <u>New</u></small><span class="awPager"><i></i><i class="on"></i><i></i><i></i>2 of 4</span><h4>Cut out the background</h4><p>On-device AI finds the subject. Nothing is uploaded.</p><span class="awBtn inv">Drop a photo</span>
    ${awResult("Buddy.jpg", "Subject found", "Saved as PNG")}<span class="awCut" aria-hidden="true"><i></i></span></div>
   <div class="awDrop">${awSvg("drop")}<b>Drop files or a folder</b><small>${esc(site.name)} picks the right tool.</small><span class="awBtn">Choose Files…</span></div>
  </div>
  <h5 class="awH">Popular this week <small>What people run most</small><em>See all ${TOOL_COUNT}</em></h5>
  <div class="awPop">
   <div class="awOne"><i>1</i>${toolIcon(tn("HEIC to JPG"), 38)}<h4>Turn iPhone photos into JPGs</h4><small>HEIC to JPG · Images</small>${awResult("IMG_2041.HEIC", "3.1 MB → JPG", "Done")}</div>
   <div class="awList">${list.map(([job, n, tag], i) => `<p><i>${i + 2}</i>${toolIcon(tn(n), 30)}<span><b>${esc(job)}</b><small>${esc(n)}${tag ? ` <u>${tag}</u>` : ""}</small></span></p>`).join("")}</div>
  </div>
  <h5 class="awH">Fix a phone file <small>Things your iPhone hands you</small><em>See all</em></h5>
  <div class="awShelf">${shelf.map(([n, job, c, tag, note]) => `<p class="${c}">${toolIcon(tn(n), 30)}${tag ? `<u>${tag}</u>` : ""}<b>${esc(job)}</b><small>${esc(n)} · ${esc(note)}</small></p>`).join("")}</div>
 </div>
 <div class="awSide"><h5 class="awH">Make it fit</h5><div class="awFits awHl">${fits.map(([a, b, c]) => `<p><b>${a}</b><small>${b}</small><strong>${c}</strong></p>`).join("")}</div>${awFavs()}<i class="awGrow"></i>${awLatest()}</div>
 ${awRail("home")}</div>`;
};
const awTools = () => {
  const grid = ["Compress Video", "Convert Video", "Trim Video & Audio", "Resize & Crop Video", "Video to GIF", "Screen Recording to MP4", "Transcribe", "Extract Audio", "Compress Audio"];
  const sub = { "Compress Video": "Make a video smaller", "Convert Video": "Change MOV, MKV or AVI", "Trim Video & Audio": "Cut a clip out", "Resize & Crop Video": "Make it vertical", "Video to GIF": "Turn a clip into a GIF", "Screen Recording to MP4": "Fix a screen recording", "Transcribe": "Turn speech into text", "Extract Audio": "Pull the sound out", "Compress Audio": "Make a podcast smaller" };
  return `<div class="aw" data-screen="tools"><div class="awMain">
  ${awTop()}
  <div class="awTitle"><div><h3>Tools</h3><small>${TOOL_COUNT} tools, every one runs on your Mac. Star the ones you use.</small></div><span class="awSearch">${awSvg("search")}Search tools or a job, like “smaller video”</span></div>
  <div class="awCats awHl"><span class="on">All <em>${TOOL_COUNT}</em></span>${CAT_ORDER.map((id) => `<span>${sq(id, 18)}${esc(catById[id].name)} <em>${toolsIn(id).filter((t) => t.status !== "coming").length}</em></span>`).join("")}</div>
  <div class="awChips">${["Make it smaller", "Convert", "Cut and trim", "Make it fit", "Privacy", "Subtitles", "On-device AI"].map((c) => `<span>${c}</span>`).join("")}</div>
  <div class="awBanners">
   <div class="awBan mint"><small>Fix File &amp; Photo Dates <u class="g">New</u></small><h4>Put photos back in the right order</h4><span class="awBtn inv">Open tool</span>${awResult("IMG_0412.JPG", "Jan 1 → Aug 14, 2024", "Fixed")}</div>
   <div class="awBan sky"><small>Extract Text (OCR) <u class="p">On-device AI</u></small><h4>Copy text out of any screenshot</h4><span class="awBtn inv">Open tool</span>${awResult("Receipt.png", "214 words found", "Copied")}</div>
  </div>
  ${[["video", 0, 6], ["audio", 6, 9]].map(([c, from, to]) => `<h5 class="awH"><i class="awDot ${c}"></i>${esc(catById[c].name)} <small>${toolsIn(c).filter((t) => t.status !== "coming").length} tools</small></h5>
  <div class="awGrid">${grid.slice(from, to).map((n, i) => `<p>${toolIcon(tn(n), 34)}<span><b>${esc(n)}</b><small>${esc(sub[n])}</small></span>${awSvg("star", c === "video" && (i === 0 || i === 2) ? "gold" : "off")}</p>`).join("")}</div>`).join("")}
 </div>
 <div class="awSide">${awFavs()}<div class="awPane"><h5>Drop files to filter</h5><small>Drop a file here and only the tools that can open it stay.</small><div class="awDz">${awSvg("drop")}</div></div><i class="awGrow"></i>${awLatest()}</div>
 ${awRail("tools")}</div>`;
};
const awFiles = () => {
  const bars = [12, 22, 10, 9, 4, 14, 30, 24, 28, 18, 20, 100, 6, 26, 21, 22, 3, 4, 8, 18, 14, 70, 9, 20, 24, 10, 36, 22, 20];
  const rows = [["Lake trip.mov", "Compress Video", "412 MB → 19.2 MB", "2 min ago"], ["Report Q4.pdf", "Compress PDF", "18.2 MB → 2.1 MB", "1 hr ago"], ["Beach day.jpg", "HEIC to JPG", "4.8 MB → 610 KB", "Yesterday"], ["Screen Recording 2.mp4", "Compress Video", "177.6 MB → 18.4 MB", "Yesterday"]];
  const kinds = [["video", "Video", "252.0 MB"], ["pdf", "PDF", "74.4 MB"], ["images", "Images", "57.8 MB"], ["audio", "Audio", "28.9 MB"]];
  return `<div class="aw" data-screen="files"><div class="awMain">
  ${awTop()}
  <div class="awTitle"><div><h3>Files</h3><small>Everything ${esc(site.name)} made, and how much room it gave back.</small></div><span class="awSeg"><span>Today</span><span>This week</span><span class="on">Last 30 days</span><span>All time</span></span></div>
  <div class="awStats"><p class="awHl mintF"><small>Space saved</small><b>413.1 <em>MB</em></b><small>↑ 18% on the 30 days before</small></p><p><small>Files processed</small><b>128</b><small>41 videos, 52 images, 35 other</small></p><p><small>Average file</small><b>71% <em>smaller</em></b><small>Best: Lake trip.mov, 95%</small></p><p><small>Uploaded anywhere</small><b>0 <em>bytes</em></b><small>Everything stayed on this Mac</small></p></div>
  <div class="awCharts">
   <div class="awPane"><h5>Space saved each day <small>Last 30 days</small></h5><div class="awBars">${bars.map((h) => `<i${h === 100 ? ' class="top"' : ""} style="height:${h}%"></i>`).join("")}</div></div>
   <div class="awPane"><h5>Saved by kind</h5><div class="awKind"><span class="awDonut"><b>413</b><small>MB saved</small></span><span>${kinds.map(([c, n, v]) => `<small><i class="${c}"></i><b>${n}</b> ${v}</small>`).join("")}</span></div></div>
  </div>
  <h5 class="awH">Recent files</h5>
  <div class="awRecent">${rows.map(([f, n, sz, when]) => `<p>${toolIcon(tn(n), 28)}<b>${esc(f)}</b><small>${esc(n)}</small><span>${esc(sz)}</span><small>${when}</small><u>Show in Finder</u></p>`).join("")}</div>
 </div>
 <div class="awSide"><h5 class="awH">Saved to</h5><div class="awPane"><p class="awFav">${toolIcon({ name: "x", category: "files" }, 28)}<span><b>${esc(site.name)}</b><br><small>~/Downloads/${esc(site.name)}</small></span></p><small>128 files · 1.2 GB</small><span class="awBtn wide">${awSvg("folder")}Open in Finder</span></div>
  <div class="awClean"><small>Clean up</small><b>1.8 <em>GB</em></b><small>34 originals now have smaller copies. Move them to the Trash?</small><span class="awBtn inv">Review originals</span></div><h5 class="awH">Streak</h5><div class="awPane"><div class="awStreak">${[0,2,3,0,2,0,0,3,2,0,4,2,0,2,0,3,2,2,0,3,0,2,4,3,0,2,3,4].map((v) => `<i class="s${v}"></i>`).join("")}</div><small>Active 19 of the last 28 days</small></div></div>
 ${awRail("files")}</div>`;
};
const AW = { home: awHome, tools: awTools, files: awFiles };
const AW_NOTE = {
  home: ["Say where it's going", "Discord, WhatsApp, email: it fits the limit"],
  tools: ["Every tool, by kind of file", `${TOOL_COUNT} tools, find one by the job`],
  files: ["See what you saved", "Every result, and nothing uploaded"],
};
/** "How to start": the three steps as one small piece of the app: drop a file, say where it's going, done. */
const howArt = () => `<div class="stageBox how" role="img" aria-label="Illustration: a video dropped on ${esc(site.name)}, Discord chosen, and the result under 20 MB">
 <div class="stageIn" aria-hidden="true"><div class="desk">${wallpaper(560, 460).replace(/\b(wSky|wSun|wA|wB|wC)\b/g, "$1-how")}
  <div class="aw awHow"><div class="awMain">
   <div class="awDrop"><span class="awChip">${sq("video", 22)}<span><b>standup.mov</b><small>412 MB</small></span></span>${awSvg("drop")}<b>Drop files or a folder</b><small>${esc(site.name)} picks the right tool.</small></div>
   <h5 class="awH">Make it fit</h5>
   <div class="awFits">${[["Discord", "Video", "20 MB", 1], ["WhatsApp", "Video", "16 MB"], ["Email", "Video or PDF", "25 MB"]].map(([a, b, c, on]) => `<p${on ? ' class="awHl"' : ""}><b>${a}</b><small>${b}</small><strong>${c}</strong></p>`).join("")}</div>
   <div class="awRecent awJobs"><p>${sq("video", 26)}<b>standup.mov</b><span>412 MB → <strong>19.2 MB</strong></span><em>95%</em><i>${tick}</i></p></div>
  </div></div>
  <div class="pillf" style="left:50%;bottom:14px;transform:translateX(-50%)">${tick}<span>Fits Discord · saved next to the original</span></div>
 </div></div>
</div>`;
/** The share image is a screenshot of this page (node og.cjs, after a build). It is not linked or indexed. */
const ogCard = () => `<!doctype html><html lang="en" data-theme="light"><head><meta charset="utf-8"><meta name="robots" content="noindex"><title>${esc(site.name)} share image</title>
<link rel="stylesheet" href="${asset("../", "site.css")}"><style>
html,body{margin:0;width:1200px;height:630px;overflow:hidden}
body{position:relative;background:linear-gradient(180deg,#bfe2fb,#e6f4fd 70%,#f3fbf6);font-family:Inter,system-ui,sans-serif;color:#111}
.ogL{position:absolute;left:64px;top:0;bottom:0;width:440px;display:flex;flex-direction:column;justify-content:center;gap:28px}
.ogM{display:flex;align-items:center;gap:14px;font-size:38px;font-weight:800;letter-spacing:-.035em}
.ogL h1{margin:0;font-size:62px;line-height:1.04;font-weight:700;letter-spacing:-.035em}
.ogT{display:grid;gap:8px;font-size:21px;font-weight:500;color:#3f4a56}.ogT span::before{content:"✓ ";color:#15803d;font-weight:700}
.ogR{position:absolute;left:520px;top:86px;width:1040px}
.ogR .awNote{display:none}
</style></head><body>${ICON_DEFS}
<div class="ogL"><div class="ogM"><img src="${asset("../", "brand/icon.svg")}" width="60" height="60" alt="">${esc(site.name)}</div>
<h1>Fit any file under any limit.</h1>
<div class="ogT"><span>Video, PDF, image, audio</span><span>Runs on your Mac</span><span>Pay once</span></div></div>
<div class="ogR">${appStage("home")}</div>
</body></html>`;
/** One drawn screen on the drawn desktop. */
const appStage = (screen, cls = "") => `<div class="stageBox app ${cls}" role="img" aria-label="Illustration: the ${esc(site.name)} ${screen[0].toUpperCase() + screen.slice(1)} screen on a Mac desktop">
 <div class="stageIn" aria-hidden="true"><div class="desk">${wallpaper(1180, 700).replace(/\b(wSky|wSun|wA|wB|wC)\b/g, `$1-${screen}`)}${menubar}${AW[screen]()}
  <div class="pillf awNote">${tick}<span><b>${esc(AW_NOTE[screen][0])}</b><span class="m">${esc(AW_NOTE[screen][1])}</span></span></div>
 </div></div>
</div>`;
/** Homepage hero: the three screens with a switch, CSS only. */
const appShow = () => `<div class="appShow"><style>${["home", "tools", "files"].map((s) => `.appShow:has(#as-${s}:checked) [data-show="${s}"]`).join(",")}{display:block}</style>
 <fieldset class="pSeg asSeg"><legend class="sr">Which screen of the app to show</legend>${["home", "tools", "files"].map((s, i) => `<input class="sr" type="radio" name="appscreen" id="as-${s}"${i === 0 ? " checked" : ""}><label for="as-${s}">${s[0].toUpperCase() + s.slice(1)}</label>`).join("")}</fieldset>
 ${["home", "tools", "files"].map((s) => `<div class="asPane" data-show="${s}">${appStage(s)}</div>`).join("")}
</div>`;

/** Tool pages: the tool's own screen on the desktop, with its example files. */
const toolStage = (t) => {
  const rows = (arr(t.window?.rows).length ? t.window.rows : [{ name: "example file", note: "Ready" }]).slice(0, 4);
  const preset = t.window?.preset || "";
  const chips = [preset, ...arr(t.presets).map((p) => p.name)].filter(Boolean)
    .filter((v, i, a) => a.findIndex((x) => x.replace(/\W/g, "").toLowerCase() === v.replace(/\W/g, "").toLowerCase()) === i).slice(0, 4);
  const rowsHtml = rows.map((r) => {
    const p = r.after ? pct(r.before, r.after) : "";
    const sz = r.after ? `${esc(r.before || "")} → <b>${esc(r.after)}</b>` : esc(r.before ? `${r.before}${r.note ? " · " + r.note : ""}` : r.note || "");
    return `<div class="wrow">${sq(t.category, 30)}<span><b style="font-weight:600">${esc(r.name)}</b></span><span class="sz">${sz}</span><span class="pc">${esc(p)}</span></div>`;
  }).join("");
  const files = rows.slice(0, 2).map((r, i) => deskFile(t.category, r.name, r.before || "", 36, 96 + i * 130)).join("");
  const done = arr(t.window?.rows).length ? (preset && /compress|fit/i.test(t.slug) ? `Fits ${preset}` : `${plural(rows.length, "file")} done`) : "Ready";
  const label = `Illustration of the ${site.name} ${t.name} window${preset ? ` set to ${preset}` : ""}, with ${plural(rows.length, "file")}`;
  return `<div class="stageBox tool" role="img" aria-label="${esc(label)}">
 <div class="stageIn" aria-hidden="true">
  <div class="desk">${wallpaper(1080, 520)}${menubar}${files}
   <div class="aw awTool"><div class="awMain">
    ${awTop(`<span class="awSaved">Tools</span>`)}
    <div class="awToolHead">${toolIcon(t, 40)}<div><h3>${esc(t.name)}</h3><small>Drop files, pick a setting, done.</small></div></div>
    ${chips.length ? `<div class="awCats awHl">${chips.map((c, i) => `<span${i === 0 ? ' class="on"' : ""}>${esc(c)}</span>`).join("")}</div>` : ""}
    <div class="awRecent awJobs">${rows.map((r) => `<p>${sq(t.category, 26)}<b>${esc(r.name)}</b><span>${r.after ? `${esc(r.before || "")} → <strong>${esc(r.after)}</strong>` : esc(r.before ? `${r.before}${r.note ? " · " + r.note : ""}` : r.note || "")}</span><em>${esc(r.after ? pct(r.before, r.after) : "")}</em><i>${tick}</i></p>`).join("")}</div>
    <div class="awToolFoot">${tick}<small>Originals untouched · saved next to them</small></div>
   </div>${awRail("tools", true)}</div>
   <div class="pillf" style="left:630px;top:446px">${tick}<span>${esc(done)}</span></div>
  </div>
  ${float(t.category, 80, 12, 300, -9)}${float(t.category, 56, 1120, 110, 10)}
 </div>
</div>`;
};

/** "Part of the pack" box used on tool pages. */
const packBox = (root) => `<section class="band tight" aria-labelledby="pack-h"><div class="wrap"><div class="packBox glass">
 <div><h2 id="pack-h">${TOOL_COUNT} Mac tools in one app, ${esc(CADENCE)}</h2>
 <p>One download, one price, and every tool we add is included. Next up: ${esc(arr(planned[0] && planned[0].tools).slice(0, 3).map((x) => x.name).join(", "))}${arr(planned[0] && planned[0].tools).length > 3 ? " and more" : ""}.</p></div>
 <div class="ctas"><a class="btn ghost small" href="${root}tools/">See all ${TOOL_COUNT} tools</a>${buyButton(root, "btn main small", "Get it now")}</div>
</div></div></section>`;

/** Illustrated tile for tool grids; planned tiles have no page yet. */
const packTile = (root, t, when) => when
  ? `<li class="tile soon" data-cat="${esc(t.category)}" data-coming><div><span class="tx"><b>${toolIcon(t, 30)}${esc(t.name)}</b><span class="s">${esc(t.summary)}</span><em>${esc(when)}</em></span></div></li>`
  : `<li class="tile" data-cat="${esc(t.category)}"><a href="${root}${esc(t.slug)}/">${ill(root, t)}<span class="tx"><b>${toolIcon(t, 30)}${esc(t.name)}${badges(t)}</b><span class="s">${esc(t.summary)}</span></span></a></li>`;
const toolGrid = (root, list) => `<ul class="packGrid">${list.map((t) => packTile(root, t)).join("")}</ul>`;
const toolCard = (root, t) => `<div class="tile">${packTile(root, t).replace(/^<li class="tile"[^>]*>|<\/li>$/g, "")}</div>`;

// One pricing card, as on mactoolbox.app: pick the number of Macs, see one price and one button.
// Radios + :has() switch the plan, so it works without JavaScript.
// Launch offer (content/site.json > launchOffer): a line on each plan with its price after the Dodo
// discount code. Left out of builds after the end date, and site.js hides it once that day is over (UTC).
const launchOffer = (() => {
  const o = site.launchOffer;
  if (!o || !o.code || !(o.percent > 0) || !o.ends) return null;
  const until = new Date(`${o.ends}T00:00:00Z`);
  until.setUTCDate(until.getUTCDate() + 1);
  return isNaN(until) || until <= new Date() ? null : { ...o, until: until.toISOString() };
})();
const offerLine = (p) => launchOffer
  ? `<p class="pOffer" data-until="${esc(launchOffer.until)}">Launch offer: <b>$${(Math.round(p.price * (100 - launchOffer.percent)) / 100).toFixed(2)}</b> with code <b class="code">${esc(launchOffer.code)}</b> at checkout (${esc(launchOffer.percent)}% off), until ${esc(fmtDate(launchOffer.ends))}.</p>`
  : "";
const lockIcon = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 11h12v9H6zM9 11V8a3 3 0 0 1 6 0v3"/></svg>';
const pricing = (root, withHeading = true) => {
  const plans = paidPlans(), first = plans.find((p) => p.featured) || plans[0];
  const includes = ["Every tool, nothing locked", `Every 1.x update free, new tools included`, "Licence key by email, straight after paying", "Works offline for 30 days at a time", "Signed and notarized by Apple"];
  return `<section class="band${withHeading ? "" : " tight"}" id="pricing" aria-labelledby="price-h">
 <div class="wrap">
  ${withHeading ? `<h2 id="price-h">Pay once. Every new tool included.</h2>
  <p class="lead">No subscription. New tools every week, and every tool added in 1.x is yours at no extra cost.</p>` : `<h2 id="price-h" class="sr">Plans</h2>`}
  <div class="pCard glass">
   <style>${plans.map((p) => `.pCard:has(#pp-${p.id}:checked) [data-plan="${p.id}"]`).join(",")}{display:block}</style>
   <div class="pTop">
    <div class="pHead">${appIcon(root, 52, "appIcon")}<div><b>${esc(site.name)}</b><span>All ${TOOL_COUNT} tools and every 1.x update, on your Macs.</span></div></div>
    <fieldset class="pSeg"><legend class="sr">How many Macs</legend>${plans.map((p) => `<input class="sr" type="radio" name="plan" id="pp-${esc(p.id)}"${p === first ? " checked" : ""}><label for="pp-${esc(p.id)}">${esc(p.name)}</label>`).join("")}</fieldset>
    ${plans.map((p) => `<div class="pPlan" data-plan="${esc(p.id)}"><div class="amt">$${esc(p.price)}<small>one-time</small></div><p class="pDetail">${esc(p.detail)}</p>${offerLine(p)}<a class="btn main" href="${buyHref(root, p)}">Buy for ${esc(p.name)}</a></div>`).join("")}
    <p class="pFine">${esc(site.requirements)} · <b>Notarized by Apple</b> · ${esc(site.refund)}</p>
    <p class="pFine pPay">${lockIcon}<span>Checkout by Dodo Payments, our merchant of record. One-time payment in US dollars; tax is added at checkout where it applies.</span></p>
   </div>
   <ul class="pList">${includes.map((x) => `<li>${tick}${esc(x)}</li>`).join("")}</ul>
   <dl class="pMeta"><div><dt>Requires</dt><dd>${esc(site.requirements)}</dd></div><div><dt>Refunds</dt><dd><a href="${root}refund/">Within 7 days, no questions</a></dd></div></dl>
  </div>
  <p class="note pNote">Need more Macs, or an invoice for your company? Email <a href="mailto:${esc(site.supportEmail)}">${esc(site.supportEmail)}</a>. ${policyLinks(root)}</p>
 </div>
</section>`;
};

const networkCalls = [
  ["Licence check", "When you activate, then about once a month. Sends your licence key and a random ID for this Mac. Works offline for 30 days."],
  ["Update check", "Once a day, and you can turn it off. Sends the app and macOS version."],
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
    { q: "How often do new tools arrive?", a: `Every week. Each week's new tools are listed on the What's new page, and they're included in the one-time price.` },
    { q: "Do new tools cost extra?", a: "No. Every tool added during 1.x is included in the one-time price and arrives through the app's normal update." },
    { q: "Can I ask for a tool?", a: `Yes. Email ${site.supportEmail || "us"} with the job you want done. Requests decide what goes in the next drops.` },
  ]],
  ["Buying", [
    { q: "Is it a subscription?", a: "No. You pay once and keep the app. Every 1.x update is free; if there's ever a 2.0, owners get a discount." },
    { q: "Is there a free trial?", a: "No. Every tool needs a licence. If FileCaddy isn't right for you, ask within 7 days for a full refund, no questions asked." },
    { q: "Can I move my licence to a new Mac?", a: "Yes, yourself: Settings › Licence › Deactivate this Mac, then enter the key on the new one." },
    { q: "Can I get a refund?", a: "Yes, within 7 days of buying, no questions asked." },
  ]],
  ["The app", [
    { q: "Will it make my files worse?", a: "It never overwrites originals and never saves a result that's bigger than what you started with. Results are saved next to the original with a suffix like “-compressed”." },
    { q: "Which Macs does it run on?", a: "macOS 14 Sonoma or later, on Apple silicon and Intel. Video uses the Mac's hardware encoder, and the app tells you when it does." },
    { q: "Is it on the Mac App Store?", a: "No, it's sold on this site. The app is signed and notarized by Apple." },
  ]],
  ["Privacy", [
    { q: "Are my files uploaded?", a: "No. Every tool runs on your Mac. There's no account and no analytics." },
    { q: "When does the app go online?", a: "Only for the licence check, the update check (which you can turn off), and loading the page you give Web Page to PDF. Transcribe runs on your Mac with Apple's on-device speech recognition." },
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
  const description = `${TOOL_COUNT} Mac tools in one app, ${CADENCE}. ${site.pitch}`;
  const fitRows = [...heroRows.slice(0, 2).map((r) => ["video", r.name, r.after ? `${r.before} → ${r.after}` : r.note]),
    ...arr(toolBySlug["compress-pdf-mac"]?.window?.rows).slice(0, 1).map((r) => ["pdf", r.name, r.after ? `${r.before} → ${r.after}` : r.note])];
  const next = arr(planned[0] && planned[0].tools);
  // Hero and picture cards follow setapp.com; the rest follows mactoolbox.app (showcase, feature cards, tool rows, comparison cards).
  const job = (i) => ({ ...i, t: toolBySlug[i.slug] });
  const shelves = arr(home.shelves).map((s) => ({ ...s, items: arr(s.items).map(job).filter((i) => i.t) })).filter((s) => s.items.length);
  const startHere = arr(home.startHere).map(job).filter((i) => i.t);
  const showcase = arr(home.showcase).map((s) => toolBySlug[s]).filter((t) => t && hasIll(t));
  const pill = (b) => (b ? `<span class="hBadge">${esc(b)}</span>` : "");
  const arrowR = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9 6l6 6-6 6"/></svg>';
  const arrowL = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M15 6l-6 6 6 6"/></svg>';
  const win = (root, t) => `<span class="jArt"><span class="jWin"><span class="jBar" aria-hidden="true"><i></i><i></i><i></i></span>${ill(root, t)}</span></span>`;
  const jobCard = (root, i, k) => `<li class="jCard ${esc(i.t.category)}${k === 0 ? " deep" : ""}"><a href="${root}${esc(i.t.slug)}/">
   <span class="jTop">${toolIcon(i.t, 60)}<span><b>${esc(i.t.name)}</b><small>${esc(i.job)}</small></span></span>
   ${pill(i.badge)}<span class="jSum">${esc(i.t.summary)}</span>
   <span class="jGo">See how it works</span>
   ${win(root, i.t)}
  </a></li>`;
  const demoRow = (a, b, cls = "") => `<span class="dRow"><b>${a}</b><em class="${cls}">${b}</em></span>`;
  const features = [
    ["Fit under any limit", "Pick Discord, Email or WhatsApp instead of a codec. Each attempt starts from the original.",
      `<span class="dChips">${["Discord 20 MB", "Email 25 MB", "WhatsApp"].map((x, k) => `<span${k ? "" : ' class="on"'}>${x}</span>`).join("")}</span>${fitRows.slice(0, 2).map(([, n, z]) => demoRow(esc(n), esc(z), "num")).join("")}`],
    ["One file or hundreds", "Drop a whole folder. Results are saved next to the originals, and the files you dropped stay exactly as they were.",
      `${demoRow(`${sq("images", 22)}site-visit`, "248 photos")}${demoRow(`${sq("files", 22)}Results`, "248 new files")}${demoRow(`${sq("pdf", 22)}Originals`, "Unchanged", "ok")}`],
    ["Never bigger", "If a result isn't smaller, FileCaddy keeps your original and tells you. No more 58.2 MB turning into 58.1.",
      `${demoRow(`${sq("pdf", 22)}lease-signed.pdf`, "48.3 MB → 9.8 MB", "ok")}${demoRow(`${sq("video", 22)}spinner.mp4`, "Already fits, kept")}`],
    ["Never silent", "Every file ends done, skipped or failed, with the reason and what to try next.",
      `<span class="dRow"><b>${sq("video", 22)}Compress Video</b><em>64%</em></span><span class="dBar"><i style="width:64%"></i></span>${demoRow(`${sq("audio", 22)}Transcribe`, "Done", "ok")}`],
    ["Nothing to install", "No Homebrew, no Ghostscript, no Terminal. Every engine is inside the app.",
      `${demoRow("Homebrew", "Not needed")}${demoRow("Terminal", "Not needed")}${demoRow(`${esc(site.name)}.app`, "Everything inside", "ok")}`],
    ["Your files stay on your Mac", "Every tool runs on your Mac. No account, no analytics, nothing uploaded.",
      `${demoRow("Uploads", "None", "ok")}${demoRow("Account", "None", "ok")}${demoRow("Analytics", "None", "ok")}`],
  ];
  const body = (root) => `
<section class="hSky" aria-labelledby="hero-h">
 <svg class="hClouds" viewBox="0 0 1440 400" preserveAspectRatio="xMidYMin slice" aria-hidden="true"><ellipse cx="220" cy="120" rx="170" ry="34"/><ellipse cx="330" cy="150" rx="110" ry="24"/><ellipse cx="1180" cy="90" rx="200" ry="40"/><ellipse cx="1060" cy="140" rx="120" ry="26"/></svg>
 <div class="wrap center">
  ${latest ? `<a class="hNew" href="${root}new/"><span>New</span>${esc(latest.label)}: ${esc(latest.list.slice(0, 2).map((t) => t.name).join(", "))}${latest.list.length > 2 ? ` and ${latest.list.length - 2} more` : ""} <span aria-hidden="true">→</span></a>` : next.length ? `<a class="hNew" href="${root}new/"><span>New</span>${esc(planned[0].label || "Next")}: ${esc(next.slice(0, 2).map((x) => x.name).join(", "))}${next.length > 2 ? ` and ${next.length - 2} more` : ""} <span aria-hidden="true">→</span></a>` : ""}
  <h1 id="hero-h">Every file tool<br>your Mac needs</h1>
  <p class="lead">${TOOL_COUNT} tools for video, audio, images and PDFs in one app. Drop a file, say where it's going, done. Runs on your Mac. Pay once.</p>
  <div class="ctas">${buyButton(root, "btn main", `Get it for $${esc(PRICE())}`)}<a class="btn ghost" href="#shelves">Explore the tools</a></div>
  <p class="note">${esc(site.refund)} · ${esc(site.requirements)} · <a href="${root}download/">Already bought? Download</a></p>
  ${phonePanel(root)}
 </div>
 <div class="wrap hStage">${appShow()}</div>
</section>

<section class="band" id="shelves" aria-labelledby="shelf-h">
 <div class="wrap center">
  <h2 id="shelf-h">Whatever the file,<br>${esc(site.name)} has the tool for it</h2>
  <p class="lead">Pick the job, not the codec. Every tool here is in the one app, for one price.</p>
  <div class="hTabs" role="tablist" aria-label="Collections">${shelves.map((s, n) => `<button type="button" role="tab" id="tab-${esc(s.id)}" aria-controls="shelf-${esc(s.id)}" aria-selected="${n === 0}">${esc(s.name)}</button>`).join("")}</div>
 </div>
 ${shelves.map((s) => `<div class="wrap hShelf" id="shelf-${esc(s.id)}" role="tabpanel" aria-labelledby="tab-${esc(s.id)}" data-shelf>
  <div class="hShelfBar"><p>${esc(s.lead)}</p><span class="hArrows"><button type="button" class="hArr" data-dir="-1" aria-label="Previous tools in ${esc(s.name)}">${arrowL}</button><button type="button" class="hArr" data-dir="1" aria-label="More tools in ${esc(s.name)}">${arrowR}</button></span></div>
  <ul class="jRail">${s.items.map((i, k) => jobCard(root, i, k)).join("")}</ul>
 </div>`).join("")}
</section>

${showcase.length ? `<section class="band alt" aria-labelledby="show-h">
 <div class="wrap center">
  <h2 id="show-h">Every tool, at work</h2>
  <p class="lead">The tools as you'll use them. Here are ${showcase.length} of the ${TOOL_COUNT} tools you get with one purchase.</p>
 </div>
 <div class="wrap sc" data-showcase>
  <ul class="scRail">${showcase.map((t) => `<li class="scSlide"><a href="${root}${esc(t.slug)}/"><span class="scPic">${ill(root, t)}</span><span class="scCap">${toolIcon(t, 36)}<span><b>${esc(t.name)}</b><small>${esc(catById[t.category].name)}</small></span></span></a></li>`).join("")}
   <li class="scSlide"><a href="${root}tools/"><span class="scPic scMore"><b>+${TOOL_COUNT - showcase.length}</b><span>more tools, ${TOOL_COUNT} in all</span></span><span class="scCap"><span><b>See all ${TOOL_COUNT} tools →</b><small>Every one is included in a single purchase</small></span></span></a></li></ul>
  <div class="scCtl"><button type="button" class="hArr" data-play aria-label="Pause the slideshow"><svg viewBox="0 0 24 24" aria-hidden="true"><path class="pz" d="M8 5v14M16 5v14"/><path class="pl" d="M7 5l12 7-12 7z"/></svg></button><span class="scCount num" aria-live="polite"><b>01</b> / ${String(showcase.length + 1).padStart(2, "0")}</span><span class="scProg" aria-hidden="true"><i></i></span><button type="button" class="hArr" data-dir="-1" aria-label="Previous tool">${arrowL}</button><button type="button" class="hArr" data-dir="1" aria-label="Next tool">${arrowR}</button></div>
 </div>
</section>` : ""}

<section class="band" aria-labelledby="fx-h">
 <div class="wrap">
  <h2 id="fx-h">Made to be trusted with your files</h2>
  <p class="lead">The same rules in every tool.</p>
  <ul class="fx">${features.map(([h, p, demo]) => `<li><div class="fxDemo" aria-hidden="true">${demo}</div><h3>${esc(h)}</h3><p>${esc(p)}</p></li>`).join("")}</ul>
 </div>
</section>

${startHere.length ? `<section class="band tight" aria-labelledby="start-h">
 <div class="wrap">
  <h2 id="start-h">Six jobs to start with</h2>
  <p class="lead">What people reach for first, all in the same app.</p>
  <ul class="rows">${startHere.map((i) => `<li><a href="${root}${esc(i.t.slug)}/">${toolIcon(i.t, 52)}<span><b>${esc(i.t.name)}</b><span>${esc(i.t.summary)}</span></span>${arrowR}</a></li>`).join("")}</ul>
  <p class="rowsMore"><a href="${root}tools/">And ${TOOL_COUNT - startHere.length} more Mac tools →</a></p>
 </div>
</section>` : ""}

<section class="band tight" aria-labelledby="kinds-h">
 <div class="wrap">
  <h2 id="kinds-h">Browse by kind of file</h2>
  <ul class="hKinds">${CAT_ORDER.map((id) => { const list = toolsIn(id).filter((t) => t.status !== "coming"); return `<li class="${id}"><a href="${root}${esc(catById[id].slug)}/"><span class="kIcons">${list.slice(0, 3).map((t) => toolIcon(t, 40)).join("")}</span><b>${esc(catById[id].label)}</b><span class="n">${plural(list.length, "tool")}</span><span class="ex">${esc(list.slice(0, 3).map((t) => t.name).join(" · "))}</span></a></li>`; }).join("")}
   ${next.length ? `<li class="wk"><a href="${root}new/"><span class="kIcons">${next.slice(0, 3).map((x) => toolIcon(x, 40)).join("")}</span><b>Coming next</b><span class="n">${plural(PLANNED_COUNT, "tool")} planned</span><span class="ex">${esc(next.slice(0, 3).map((x) => x.name).join(" · "))}</span></a></li>` : ""}
  </ul>
 </div>
</section>

<section class="band alt" aria-labelledby="how-h">
 <div class="wrap hHow">
  ${howArt()}
  <div>
   <h2 id="how-h">How to start using ${esc(site.name)}</h2>
   <p class="lead">No account and nothing else to install.</p>
   <ol class="hSteps">
    <li><span class="hNum">1</span><div><h3>Get the app</h3><p>$${esc(PRICE())} once for the whole pack, with a licence key by email straight after paying.</p></div></li>
    <li><span class="hNum">2</span><div><h3>Drop a file</h3><p>On the window, the Dock icon or a tool. Whole folders work too.</p></div></li>
    <li><span class="hNum">3</span><div><h3>Say where it's going</h3><p>Discord, email, a form's upload limit. ${esc(site.name)} saves the result next to the original.</p></div></li>
   </ol>
   <div class="ctas">${buyButton(root, "btn main", "Get it now")}</div>
  </div>
 </div>
</section>

${arr(compare.builtIns).length ? `<section class="band" aria-labelledby="mac-h">
 <div class="wrap">
  <h2 id="mac-h">Already on your Mac, and what ${esc(site.name)} adds</h2>
  <p class="lead">macOS does a lot for free. ${esc(site.name)} picks up where its built-in apps stop.</p>
  <ul class="cmp">${arr(compare.builtIns).map((r) => `<li><h3>${r.slug ? `<a href="${root}${esc(r.slug)}/">${esc(r.job)}</a>` : esc(r.job)}</h3><p><b>What macOS does for free:</b> ${esc(r.macos)}</p><p><b>What ${esc(site.name)} adds:</b> ${esc(r.fileCaddy)}</p></li>`).join("")}
  </ul>
  ${askAi(`Compare the built-in macOS apps (Preview, QuickTime Player, Finder) with ${site.name} for Mac. What does each do, and where does ${site.name} add something?`, "", "Ask AI to compare")}
 </div>
</section>` : ""}

<section class="band alt" aria-labelledby="privacy-h">
 <div class="wrap split">
  <div><h2 id="privacy-h">Your files never leave your Mac.</h2><p class="lead">No account, no analytics, no crash reports. This is the complete list of times the app goes online.</p><a class="btn ghost small" href="${root}privacy/">Privacy details</a></div>
  ${callsHtml}
 </div>
</section>

${pricing(root).replace('<section class="band"', '<section class="band pHome"')}

<section class="band tight" aria-labelledby="faq-h">
 <div class="wrap split"><div><h2 id="faq-h">You ask, we answer</h2>${askAi(`I have a question about ${site.name} for Mac: how it works, what it costs, and whether it is private.`)}</div>${faqHtml(homeFaq)}</div>
</section>

${ctaBand(root, "web_home", `Every tool for $${PRICE()}`, tryText())}`;
  addPage({ path: "", title: `${site.name}: ${TOOL_COUNT} Mac tools in one app`, summary: site.pitch, kind: "Page", text: description },
    layout({ path: "", ct: "web_home", title: `${site.name}: ${TOOL_COUNT} Mac tools in one app, more every week`, description: `${TOOL_COUNT} Mac tools for video, PDFs, images and audio in one app, ${CADENCE}. All on-device. Pay once; new tools included.`.slice(0, 155), body,
      jsonld: [appLd({ description: site.pitch }), faqLd(homeFaq.flatMap(([, f]) => f))] }));
}

// All tools
addPage({ path: "tools/", title: "All tools", summary: "Every FileCaddy tool, by category.", kind: "Page" },
  layout({ path: "tools/", current: "tools", ct: "web_tools", title: `All ${site.name} tools for Mac`, description: `Every ${site.name} tool for video, audio, images, PDFs and files, all on-device.`,
    jsonld: [crumbsLd([["All tools", "tools/"]])],
    body: (root) => `<section class="band"><div class="wrap">${crumbsHtml(root, [["All tools"]])}
  <h1 class="page">All ${TOOL_COUNT} tools</h1><p class="lead">The whole ${esc(site.name)} pack today, ${esc(CADENCE)}, all in one $${esc(PRICE())} licence. <a href="${root}new/">What's coming next</a>.</p>
  <div class="pageStage">${appStage("tools")}</div>
  ${CAT_ORDER.map((id) => `<h2 style="margin-top:44px;display:flex;align-items:center;gap:12px">${sq(id, 34)}<a href="${root}${esc(catById[id].slug)}/" style="text-decoration:none">${esc(catById[id].name)}</a></h2>${toolGrid(root, toolsIn(id))}`).join("")}
 </div></section>${ctaBand(root, "web_tools", "Every tool, one app", tryText())}` }));

// What's new: weekly tool drops
addPage({ path: "new/", title: "What's new", summary: `${TOOL_COUNT} tools at launch, ${CADENCE}. Weekly drops and what's planned next.`, kind: "Page",
  text: planned.map((w) => `${w.label} (${w.date}): ${arr(w.tools).map((x) => x.name).join(", ")}`).join("\n") },
  layout({ path: "new/", current: "new", ct: "web_new", title: `What's new in ${site.name}: weekly tool drops`,
    description: `${site.name} adds ${CADENCE} to the pack. See what's in the launch and what's planned for the next weeks.`.slice(0, 155),
    jsonld: [crumbsLd([["What's new", "new/"]])],
    body: (root) => `<section class="band"><div class="wrap">${crumbsHtml(root, [["What's new"]])}
  <h1 class="page">New tools every week</h1>
  <p class="lead">${esc(site.name)} has ${TOOL_COUNT} tools today and adds new ones every week through the app's normal update. Every tool added in 1.x is included in the one-time price.</p>
  <div class="ctas">${buyButton(root)}<a class="btn ghost" href="mailto:${esc(site.supportEmail)}?subject=Tool%20request">Request a tool</a></div>
 </div></section>
${latest ? `<section class="band tight" aria-labelledby="latest-h"><div class="wrap">
  <h2 id="latest-h">${esc(latest.label)}</h2>
  <p class="lead" style="font-size:17px">${esc(latest.note || "")}</p>
  <ul class="packGrid">${latest.list.map((t) => packTile(root, t)).join("")}</ul>
</div></section>
` : ""}<section class="band tight" aria-labelledby="launch-h"><div class="wrap">
  <h2 id="launch-h">In the app now</h2>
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
${ctaBand(root, "web_new", `Every tool for $${PRICE()}`, tryText())}` }));

// Tool pages
for (const t of tools) {
  const cat = catById[t.category] || { name: "", slug: "tools" };
  const related = arr(t.related).map((s) => toolBySlug[s]).filter(Boolean);
  const faq = arr(t.faq);
  const crumbs = [[cat.label || `${cat.name} tools`, `${cat.slug}/`], [t.name]];
  const body = (root) => `<section class="band toolHero" style="padding-top:clamp(24px,4vw,48px);padding-bottom:clamp(32px,4vw,56px)">
 <div class="wrap">
  ${crumbsHtml(root, crumbs)}
  <div class="kind">${toolIcon(t, 34)}${esc(cat.label || cat.name)} · one of ${TOOL_COUNT} tools in ${esc(site.name)}</div>
  <h1 class="page" style="max-width:20em;margin-inline:auto">${esc(t.h1)}${badges(t)}</h1>
  ${byline(root, t)}
  <p class="lead">${esc(t.intro)}</p>
  <div class="ctas">${buyButton(root, "btn main", "Get it now")}<a class="btn ghost" href="${root}${esc(cat.slug)}/">More ${esc(cat.name === "PDF" ? "PDF" : cat.name.toLowerCase())} tools</a></div>
  <p class="note">Part of the ${TOOL_COUNT}-tool pack: $${esc(PRICE())} once, ${esc(site.refund)}. Runs on your Mac; nothing is uploaded.</p>
  ${phonePanel(root)}
  ${askAi(`How do I use ${site.name}'s ${t.name} on a Mac, and how does it compare with doing it in the apps built into macOS?`, `${t.slug}/`, `Ask AI about ${t.name}`)}
 </div>
</section>
<section class="band tight"><div class="wrap">${toolStage(t)}</div></section>
${arr(t.presets).length ? `<section class="band tight" aria-labelledby="pre-h"><div class="wrap"><h2 id="pre-h">Presets</h2><p class="lead" style="font-size:17px">Named by where the file is going, not by codec. Advanced settings are there when you want them.</p><ul class="presets">${arr(t.presets).map((p) => `<li class="glass"><b>${esc(p.name)}</b><span>${esc(p.detail)}</span></li>`).join("")}</ul></div></section>` : ""}
${arr(t.steps).length ? `<section class="band tight" aria-labelledby="how-h"><div class="wrap"><h2 id="how-h">How it works</h2><ol class="steps">${arr(t.steps).map((s) => `<li class="glass"><p>${esc(s)}</p></li>`).join("")}</ol></div></section>` : ""}
${arr(t.features).length ? `<section class="band tight" aria-labelledby="feat-h"><div class="wrap"><h2 id="feat-h">What you get</h2><div class="cards">${arr(t.features).map((f) => `<div class="feature glass"><h3>${esc(f.title)}</h3><p>${esc(f.body)}</p></div>`).join("")}</div></div></section>` : ""}
${t.builtIn ? `<section class="band tight" aria-labelledby="mac-h"><div class="wrap"><h2 id="mac-h">Built into macOS vs ${esc(site.name)}</h2><div class="versus glass"><div><h3>${esc(t.builtIn.app)}</h3><p>${esc(t.builtIn.does)}</p></div><div><h3>${esc(site.name)}</h3><p>${esc(t.builtIn.fileCaddyAdds)}</p></div></div></div></section>` : ""}
${arr(t.limits).length ? `<section class="band tight" aria-labelledby="lim-h"><div class="wrap narrow"><div class="limits"><h2 id="lim-h" style="font-size:20px;font-weight:700;margin:0">Good to know</h2><ul>${arr(t.limits).map((l) => `<li>${esc(l)}</li>`).join("")}</ul></div></div></section>` : ""}
${faq.length ? `<section class="band tight" aria-labelledby="faq-h"><div class="wrap split"><h2 id="faq-h">Questions</h2>${faqHtml([["", faq]])}</div></section>` : ""}
${testBox(t)}
${packBox(root)}
${related.length ? `<section class="band tight" aria-labelledby="rel-h"><div class="wrap"><h2 id="rel-h">Related tools</h2>${toolGrid(root, related)}</div></section>` : ""}
${sourcesHtml(t)}
${ctaBand(root, `web_t_${t.slug}`, `${t.name}, on your Mac`, tryText())}
${madeLine(t)}`;
  const jsonld = [appLd({ name: `${site.name}: ${t.name}`, description: t.metaDescription || t.summary, applicationSubCategory: t.name, isAccessibleForFree: false }), crumbsLd(crumbs.map(([n, h]) => [n, h || `${t.slug}/`])), pageLd(t, `${t.slug}/`, t.h1)];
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
  <div style="margin-bottom:14px">${sq(id, 44)}</div>
  <h1 class="page">${esc(c.h1 || `${c.name} tools for Mac`)}</h1>
  ${c.intro ? `<p class="lead">${esc(c.intro)}</p>` : ""}
  ${arr(c.highlights).length ? `<ul class="presets" style="margin-bottom:28px">${arr(c.highlights).map((h) => `<li class="glass"><span style="color:var(--ink)">${esc(h)}</span></li>`).join("")}</ul>` : ""}
  ${toolGrid(root, list)}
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
  ${rel.length ? `<h2 style="margin-top:36px;font-size:26px">Tools that use this</h2>${toolGrid(root, rel)}` : ""}</div></section>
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
  <p>${buyButton(root, "btn main small", "Get it now")}</p>
  ${arr(g.sections).map((s) => `<h2>${esc(s.h2)}</h2>${arr(s.body).map((p) => `<p>${esc(p)}</p>`).join("")}${arr(s.steps).length ? `<ol class="guideSteps">${arr(s.steps).map((st) => `<li>${esc(st)}</li>`).join("")}</ol>` : ""}`).join("")}</article>
  ${arr(g.faq).length ? `<h2>Questions</h2>${arr(g.faq).map((f) => `<details><summary>${esc(f.q)}</summary><p>${esc(f.a)}</p></details>`).join("")}` : ""}
  ${rel.length ? `<h2 style="margin-top:36px;font-size:26px">Tools for this</h2>${toolGrid(root, rel)}` : ""}</div></section>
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
  const dev = ENGINES[w.engine];
  const siblings = webtools.filter((o) => o !== w && webGroup(o) === webGroup(w));
  const tool = (root) => dev ? devToolHtml(w) : `<section id="tool" class="webtool glass" data-state="idle" data-suffix="${esc(w.suffix || "small")}" aria-label="${esc(w.name)}">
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
   <div class="pitch macOnly"><b>Got a whole folder of clips?</b><p>${esc(site.name)} for Mac compresses dozens at once, handles any length and format, and has ${TOOL_COUNT} file tools in one app. Pay once.</p>${buyButton(root, "btn main small", "Get it now")}</div></div>
  <div data-show="error"><div class="errorBox" role="alert"><strong id="error-title">Something went wrong.</strong><p id="error-hint"></p></div><div class="ctas toolActions"><button id="error-reset" class="btn ghost" type="button">Try another video</button></div></div>
 </section>`;
  addPage({ path, title: w.h1, summary: w.metaDescription || w.intro, kind: "Free tool", keywords: arr(w.searchTerms).join(", "), text, index: indexable(w) },
    layout({ path, current: "tools", noindex: !indexable(w), ct, title: w.metaTitle || `${w.h1} · ${site.name}`, description: w.metaDescription || w.intro || "",
      head: (root) => `\n<link rel="stylesheet" href="${asset(root, "tool.css")}">`,
      jsonld: [crumbsLd([["All tools", "tools/"], [w.h1, path]]),
        { "@context": "https://schema.org", "@type": "WebApplication", name: `${w.name} by ${site.name}`, url: abs(path), applicationCategory: dev ? "DeveloperApplication" : "MultimediaApplication",
          operatingSystem: "Any (runs in the browser)", browserRequirements: dev ? "Any modern browser with JavaScript" : "A browser with WebCodecs: recent Chrome, Edge, Safari or Firefox",
          offers: { "@type": "Offer", price: "0", priceCurrency: "USD" }, author: authorLd(), publisher: authorLd(),
          ...(w.published ? { datePublished: w.published } : {}), ...(w.updated || w.published ? { dateModified: w.updated || w.published } : {}) },
        ...(arr(w.faq).length ? [faqLd(w.faq)] : [])],
      body: (root) => `<section class="band"><div class="wrap narrow">${crumbsHtml(root, [["All tools", "tools/"], [w.h1]])}
  <h1 class="page">${esc(w.h1)}</h1>${byline(root, w)}<p class="lead">${esc(w.intro)}</p>
  ${arr(w.badges).length ? `<p class="toolBadges">${arr(w.badges).map((b) => `<span>${esc(b)}</span>`).join("")}</p>` : ""}
  ${dev ? `</div><div class="wrap devWide">${tool(root)}</div><div class="wrap narrow">` : tool(root)}
  <div class="prose">
   <h2>How to use it</h2><ol class="guideSteps">${arr(w.steps).map(([a, b]) => `<li><b>${esc(a)}</b> ${esc(b)}</li>`).join("")}</ol>
   ${w.table ? `<h2>${esc(w.table.h2)}</h2><div class="tableScroll"><table class="dataTable"><thead><tr>${arr(w.table.head).map((h) => `<th>${esc(h)}</th>`).join("")}</tr></thead><tbody>${arr(w.table.rows).map((r) => `<tr>${r.map((c) => `<td>${esc(c)}</td>`).join("")}</tr>`).join("")}</tbody></table></div>${w.table.note ? `<p class="note">${esc(w.table.note)}</p>` : ""}` : ""}
  </div>
  ${arr(w.faq).length ? `<h2>Questions</h2>${arr(w.faq).map((f) => `<details><summary>${esc(f.q)}</summary><p>${esc(f.a)}</p></details>`).join("")}` : ""}
  ${relGuides.length ? `<h2 style="margin-top:36px;font-size:26px">Guides</h2><ul>${relGuides.map((g) => `<li><a href="${root}guides/${esc(g.slug)}/">${esc(g.h1)}</a></li>`).join("")}</ul>` : ""}
  ${relTools.length ? `<h2 style="margin-top:36px;font-size:26px">In the Mac app</h2>${toolGrid(root, relTools)}` : ""}
  ${siblings.length ? `<h2 style="margin-top:36px;font-size:26px">More free ${webGroup(w) === "dev" ? "developer " : ""}tools</h2>${webList(root, siblings)}` : ""}</div></section>
${testBox(w)}${sourcesHtml(w)}${ctaBand(root, ct, `Every file tool your Mac needs`, tryText())}${madeLine(w)}
<script type="module" src="${asset(root, dev ? dev.js : "video-tool.js")}"></script>` }));
}

// Hub for the free browser tools: /free-tools/
if (webtools.length) {
  const path = "free-tools/", ct = "web_free_tools", live = webtools.filter(indexable);
  const title = "Free online tools: developer tools and a video compressor";
  const desc = "Free tools that run in your browser: text compare, Unix timestamp converter, JWT decoder, UUID generator, hex to RGB, YAML and CSV converters, cron and more. Nothing is uploaded.";
  addPage({ path, title: "Free online tools", summary: desc, kind: "Page", text: webtools.map((w) => `${w.name}: ${w.intro}`).join("\n"), index: live.length > 0 },
    layout({ path, current: "tools", noindex: !live.length, ct, title: `Free Online Tools, No Upload · ${site.name}`, description: desc.slice(0, 158),
      jsonld: [crumbsLd([["Free online tools", path]]), { "@context": "https://schema.org", "@type": "ItemList", name: title,
        itemListElement: webtools.map((w, i) => ({ "@type": "ListItem", position: i + 1, url: abs(`${w.slug}/`), name: w.name })) }],
      body: (root) => `<section class="band"><div class="wrap narrow">${crumbsHtml(root, [["Free online tools"]])}
  <h1 class="page">Free online tools</h1><p class="lead">Small tools that run entirely in your browser. No sign-up, no limits, and nothing you paste or drop is uploaded.</p>
  ${WEB_GROUPS.map(([g, name, lead]) => { const list = webtools.filter((w) => webGroup(w) === g); return list.length ? `<h2 style="margin-top:32px">${esc(name)}</h2><p>${esc(lead)}</p>${webList(root, list)}` : ""; }).join("")}
  <h2 style="margin-top:40px">Need it on your Mac?</h2><p>${esc(site.name)} is ${TOOL_COUNT} file tools in one Mac app: video, audio, images and PDFs, all on-device, for one price. <a href="${root}tools/">See every tool</a>.</p>
 </div></section>${ctaBand(root, ct, "Every file tool your Mac needs", tryText())}` }));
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
  <p>${buyButton(root, "btn main small", "Get it now")}</p>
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
  { q: "Is there a free trial or a free version?", a: "No. Every tool needs a licence. If FileCaddy isn't right for you, ask within 7 days for a full refund." },
  { q: "Can I move my licence?", a: "Yes. Settings › Licence › Deactivate this Mac, then enter your key on the new Mac." },
  { q: "Refunds?", a: "Within 7 days of buying, no questions asked. Email " + site.supportEmail + " with your receipt." },
  { q: "Who handles payment?", a: "Dodo Payments, which charges the right tax for your country and sends the receipt and licence key." },
];
addPage({ path: "pricing/", title: "Pricing", summary: "Pay once: $19 for 1 Mac, $29 for 3, $39 for 5.", kind: "Page" },
  layout({ path: "pricing/", current: "pricing", ct: "web_pricing", title: `Pricing · ${site.name}`, description: "FileCaddy is a one-time purchase: $19 for one Mac, $29 for three, $39 for five. Every tool included, 7-day refund.",
    jsonld: [crumbsLd([["Pricing", "pricing/"]]), faqLd(pricingFaq), appLd()],
    body: (root) => `<section class="band pricingPage" style="padding-bottom:0"><div class="wrap">${crumbsHtml(root, [["Pricing"]])}<div class="titled">${appIcon(root, 72, "appIcon", true)}<h1 class="page">Pay once. Keep it.</h1></div><p class="lead">Every tool, every 1.x update, one payment.</p></div></section>
${pricing(root, false)}
<section class="band tight"><div class="wrap split"><div><h2>Questions</h2>${askAi(`What is ${site.name} for Mac, what does it cost, and how is it different from the apps built into macOS?`, "pricing/")}</div>${faqHtml([["", pricingFaq]])}</div></section>${ctaBand(root, "web_pricing", `Every tool for $${PRICE()}`, tryText())}` }));

// Download: how the app is delivered. The Download button appears once site.downloadUrl is set
// (the stable DMG link from the releases repo, see docs/RELEASING.md).
addPage({ path: "download/", title: "Download", summary: "How you get FileCaddy: buy, download the Mac app, activate it with your licence key.", kind: "Page" },
  layout({ path: "download/", ct: "web_download", title: `Download ${site.name} for Mac`, description: `${site.name} is a downloadable app for macOS 14 or later. Buy once ($${PRICE()}), download it, and activate it with the licence key from your receipt email.`,
    jsonld: [crumbsLd([["Download", "download/"]]), appLd()],
    body: (root) => `<section class="band"><div class="wrap narrow">${crumbsHtml(root, [["Download"]])}
  <div class="titled">${appIcon(root, 72, "appIcon", true)}<h1 class="page">Get ${esc(site.name)} for Mac</h1></div>
  <p class="lead">${esc(site.name)} is a downloadable Mac app. Buy it once, download it, and activate it with your licence key: $${esc(PRICE())} for one Mac, ${esc(site.refund)}.</p>
  <div class="ctas">${buyButton(root)}${site.downloadUrl ? `<a class="btn ghost" href="${esc(site.downloadUrl)}">Download for Mac</a>` : ""}</div>
  ${phonePanel(root)}
  <div class="pageStage">${appStage("home")}</div>
  <div class="prose">
   <h2>How you get it</h2>
   <ol class="guideSteps">
    <li><b>Buy.</b> Pick 1, 3 or 5 Macs on the <a href="${root}pricing/">pricing page</a> and pay once at checkout (Dodo Payments).</li>
    <li><b>Get your key.</b> Your licence key is on the confirmation page straight after paying, and in your receipt email from Dodo Payments.</li>
    <li><b>Download and install.</b> Download FileCaddy.dmg from the confirmation page or this page, open it and drag FileCaddy into Applications.</li>
    <li><b>Activate.</b> Open FileCaddy and enter the key in Settings › Licence, or click Activate on the confirmation page.</li>
   </ol>
   <h2>Requirements</h2><p>${esc(site.requirements)}. About the size of a typical Mac utility; no extra downloads. Transcribe uses the speech model macOS installs for Dictation.</p>
   <h2>Installing</h2>
   <p>The app is signed with an Apple Developer ID and notarized by Apple, so macOS opens it normally. You don't need an account, and there's nothing else to install.</p>
   <h2>Updating</h2><p>FileCaddy checks for updates once a day and asks before installing. Every 1.x update is free. You can turn the check off in Settings.</p>
   <h2>Uninstalling</h2><p>Drag FileCaddy from Applications to the Trash. Your files were never changed, so there's nothing to undo. Moving to a new Mac? Settings › Licence › Deactivate first, then activate on the new Mac.</p>
   <p class="note">${policyLinks(root)}</p>
  </div>
 </div></section>` }));

// Thank-you page after checkout. Dodo Payments sends the buyer here with ?payment_id, status, email
// and license_key. The key stays in the browser: it's shown, copyable, and passed to the app through a
// filecaddy://activate link (the app asks before activating). Not indexed, not in search.
write("thanks/", layout({ path: "thanks/", noindex: true, ct: "web_thanks", title: `Thank you · ${site.name}`, description: "Your FileCaddy licence.",
  body: (root) => `<section class="band center"><div class="wrap narrow">
  <div id="paid">
   ${appIcon(root, 96, "appIcon hero", true)}
   <h1 class="page">Thank you. ${esc(site.name)} is yours.</h1>
   <p class="lead">Your licence key is below and in the receipt email from Dodo Payments. Every tool we add in 1.x is included.</p>
   <div class="glass" id="keyBox" hidden style="padding:24px;text-align:left;margin:0 auto 24px;max-width:560px">
    <p class="note" style="margin:0 0 8px">Your licence key</p>
    <div style="display:flex;gap:10px;align-items:center;flex-wrap:wrap">
     <code id="key" style="flex:1 1 260px;font:600 16px ui-monospace,SFMono-Regular,Menlo,monospace;padding:12px 14px;border-radius:10px;background:var(--alt);border:1px solid var(--line);overflow-wrap:anywhere"></code>
     <button class="btn ghost small" type="button" id="copyKey">Copy</button>
    </div>
    <div class="ctas" style="margin-top:18px"><a class="btn main" id="activate" href="#">Activate in ${esc(site.name)}</a><a class="btn ghost" href="${site.downloadUrl ? esc(site.downloadUrl) : `${root}download/`}">Download ${esc(site.name)}</a></div>
    <p class="note">Activate opens ${esc(site.name)} and asks before using the key. No app yet? Download it, open it once, then click Activate again.</p>
   </div>
   <ol class="steps" style="text-align:left">
    <li class="glass"><p><b>Download</b> ${esc(site.name)}, open the DMG and drag it to Applications.</p></li>
    <li class="glass"><p><b>Activate</b> with the button above, or paste the key in ${esc(site.name)} › Settings › Licence.</p></li>
    <li class="glass"><p><b>Moving to a new Mac?</b> Settings › Licence › Deactivate on the old one, then activate on the new one.</p></li>
   </ol>
  </div>
  <div id="unpaid" hidden>
   <h1 class="page">The payment didn't go through.</h1>
   <p class="lead">Nothing was charged. You can try again, or email <a href="mailto:${esc(site.supportEmail)}">${esc(site.supportEmail)}</a> and we'll help.</p>
   <div class="ctas"><a class="btn main" href="${root}pricing/">Back to pricing</a></div>
  </div>
 </div></section>
<script>(function(){var q=new URLSearchParams(location.search),st=q.get("status"),k=(q.get("license_key")||"").split(",")[0].trim();
if(st&&st!=="succeeded"&&st!=="active"){document.getElementById("paid").hidden=true;document.getElementById("unpaid").hidden=false;return}
if(!k)return;document.getElementById("keyBox").hidden=false;document.getElementById("key").textContent=k;
document.getElementById("activate").href="filecaddy://activate?key="+encodeURIComponent(k);
var b=document.getElementById("copyKey");b.addEventListener("click",function(){navigator.clipboard.writeText(k).then(function(){b.textContent="Copied"})});
history.replaceState(null,"",location.pathname)})();</script>` }));

// Terms and refund policy. Plain words; the 7-day refund matches the app (LicenseRules.refundDays).
const POLICY_UPDATED = "2026-12-04";
const LicenseRules_refundDays = () => 7;
const planList = () => paidPlans().map((p) => `${p.name} $${p.price}`).join(", ");
const policyPage = (path, title, description, h1, lead, sections) => addPage({ path, title, summary: description, kind: "Page" },
  layout({ path, title: `${title} · ${site.name}`, description,
    jsonld: [crumbsLd([[title, path]]), pageLd({ published: POLICY_UPDATED, updated: POLICY_UPDATED }, path, title)],
    body: (root) => `<section class="band"><div class="wrap narrow">${crumbsHtml(root, [[title]])}
  <article class="prose"><h1 class="page">${esc(h1)}</h1>
  <p class="byline">Last updated <time datetime="${POLICY_UPDATED}">${esc(fmtDate(POLICY_UPDATED))}</time></p>
  <p class="lead">${lead(root)}</p>
  ${sections.map(([h, paras]) => `<h2>${esc(h)}</h2>${paras.map((x) => `<p>${typeof x === "function" ? x(root) : esc(x)}</p>`).join("")}`).join("\n  ")}
  <p class="note">${policyLinks(root)} · <a href="${root}support/">Support</a></p>
  </article></div></section>` }));

policyPage("terms/", "Terms", `The terms for buying and using ${site.name}: what you get, the licence, updates, refunds and support.`,
  "Terms of sale and use",
  (root) => `These terms cover buying and using ${esc(site.name)}, a Mac app made by ${esc(MAKER)} (“we”). By buying or using ${esc(site.name)} you agree to them. Questions: <a href="mailto:${esc(site.supportEmail)}">${esc(site.supportEmail)}</a>.`,
  [
    ["What you buy", [
      `${site.name} is a downloadable app for macOS (${site.requirements}). You buy a licence to use it, as a one-time payment with no subscription: ${planList()}, in US dollars. The plan sets how many of your Macs can use the licence at the same time.`,
      "Prices on this site are the prices at checkout. Sales tax or VAT is added at checkout where it applies.",
    ]],
    ["Payment", [
      (root) => `Payments are handled by <a href="https://dodopayments.com" rel="noopener">Dodo Payments</a>, our merchant of record. Dodo Payments charges you, collects tax and sends your receipt, so its terms of sale also apply to the payment. We never see your card details.`,
    ]],
    ["Delivery", [
      (root) => `Delivery is digital and immediate. Straight after payment you get your licence key on the confirmation page and by email from Dodo Payments, and you download the app from the confirmation page or the <a href="${root}download/">download page</a>. Nothing is shipped.`,
      `If your key or download doesn't arrive, email ${site.supportEmail} from the address you paid with and we'll send it again.`,
    ]],
    ["Your licence", [
      `You may use ${site.name} on as many Macs as your plan allows (1, 3 or 5), for personal or work use. To move it to another Mac, deactivate it in Settings › Licence on the old one first. Team and volume licences for more Macs are available on request: email ${site.supportEmail}.`,
      "Please don't share, resell or publish your licence key, or try to get around the licence check. We may deactivate a key that is shared publicly, that was bought fraudulently, or whose payment was refunded or charged back.",
      `The app and its design belong to ${MAKER}. You get a licence to use it, not ownership of it. Open-source parts are used under their own licences.`,
    ]],
    ["Updates", [
      `Every 1.x update is included, with the new tools we add in 1.x. The app checks for updates once a day and asks before installing. A future major version (2.0) may be sold separately; your 1.x licence keeps working.`,
    ]],
    ["Refunds", [
      (root) => `You can get a full refund within ${LicenseRules_refundDays()} days of buying, no questions asked. How it works is on the <a href="${root}refund/">refund policy</a> page.`,
    ]],
    ["Your files", [
      `${site.name} works on files on your Mac and never uploads them. Results are saved as new files and originals are never overwritten, but you are responsible for your files and backups, and for having the right to process them.`,
      "If you connect an AI app to FileCaddy, that app can ask FileCaddy to work on files and sees the results; you choose which AI apps to connect and which tools they may use.",
    ]],
    ["What the app connects to", [
      (root) => `The app goes online only to activate and check your licence (about once a month), to check for updates, and for tools that need a network, such as downloading a video from a link you give. The full list is on the <a href="${root}privacy/">privacy page</a>.`,
    ]],
    ["Warranty and liability", [
      `${site.name} is provided as is. We work hard to make it reliable and fix problems quickly, but we can't promise it will be free of errors or suit every purpose. To the extent the law allows, our total liability for any claim about ${site.name} is limited to the amount you paid for it. Nothing in these terms limits rights you have under consumer law that can't be excluded.`,
    ]],
    ["Changes and contact", [
      `We may update these terms for future purchases; the version in force when you bought applies to your purchase. For anything about these terms, your licence or a payment, email ${site.supportEmail}.`,
    ]],
  ]);

policyPage("refund/", "Refund policy", `${site.name} refunds: a full refund within 7 days of buying, no questions asked. How to ask, and what happens to your licence.`,
  "Refund policy",
  (root) => `<b>Quick answer:</b> email <a href="mailto:${esc(site.supportEmail)}?subject=Refund">${esc(site.supportEmail)}</a> within ${LicenseRules_refundDays()} days of buying and we refund you in full to the payment method you used, for any plan, no questions asked. Your licence key is deactivated after the refund.`,
  [
    ["How to ask for a refund", [
      (root) => `Email <a href="mailto:${esc(site.supportEmail)}?subject=Refund">${esc(site.supportEmail)}</a> from the address you bought with, within ${LicenseRules_refundDays()} days of your purchase. Include your order or payment ID: it's in the receipt Dodo Payments emailed you and on the page you saw after paying.`,
      "You don't need to give a reason, though we're grateful to hear what didn't work.",
    ]],
    ["How you're refunded", [
      "The refund is for the full amount you paid, including any tax charged.",
      "Dodo Payments, our merchant of record, sends it back to your original payment method. Your bank decides how long it takes to show up.",
    ]],
    ["Your licence after a refund", [
      `When the refund is issued, the licence key is deactivated, and ${site.name} stops working on the Macs it was activated on. Files you made with it are yours to keep.`,
    ]],
    ["After 7 days", [
      `After ${LicenseRules_refundDays()} days, purchases are final, except where the consumer law of your country gives you a right to a refund. If you were charged twice by mistake, we refund the extra charge at any time.`,
    ]],
    ["Your legal rights", [
      "This policy is in addition to your legal rights as a buyer. It does not take any of them away.",
    ]],
    ["Before you dispute a charge", [
      "Please email us first: a refund is faster than a bank dispute, and we answer every message, usually within a day.",
    ]],
  ]);

// Support
const supportFaq = [
  { q: "I lost my licence key", a: `Search your email for the receipt from Dodo Payments; the key is in it. Still stuck? Email ${site.supportEmail} from the address you bought with.` },
  { q: "How do I move FileCaddy to a new Mac?", a: "On the old Mac: Settings › Licence › Deactivate this Mac. Then enter the same key on the new Mac. If the old Mac is gone, email us and we'll free the activation." },
  { q: "My key says it's already active on its maximum number of Macs", a: "Deactivate it on a Mac you no longer use, or upgrade to a 3- or 5-Mac licence. Email us if you can't reach the old Mac." },
  { q: "How do I get updates?", a: "FileCaddy checks once a day and asks before installing. FileCaddy › Check for Updates… checks now. Every 1.x update is free." },
  { q: "Can I get a refund?", a: `Yes, within 7 days of buying, no questions asked. Email ${site.supportEmail} with your receipt. The full policy is at ${URL_BASE}/refund/.` },
  { q: "A tool failed on one of my files", a: "Copy the message FileCaddy shows (it names the file and the reason) and email it to us, with the file's Media Info if it's a video. We read every report." },
];
addPage({ path: "support/", title: "Support", summary: "Licence keys, moving to a new Mac, updates, refunds and problem reports.", kind: "Page" },
  layout({ path: "support/", ct: "web_support", title: `Support · ${site.name}`, description: "Help with FileCaddy licence keys, moving to a new Mac, updates, refunds and problem reports.",
    jsonld: [crumbsLd([["Support", "support/"]]), faqLd(supportFaq)],
    body: (root) => `<section class="band"><div class="wrap">${crumbsHtml(root, [["Support"]])}
  <div class="split"><div><h1 class="page">Support</h1><p class="lead">Email <a href="mailto:${esc(site.supportEmail)}">${esc(site.supportEmail)}</a>. A person reads every message, usually within a day.</p>
   <div class="ctas"><a class="btn main" href="mailto:${esc(site.supportEmail)}">Email support</a><a class="btn ghost" href="${root}pricing/">Pricing</a></div></div>
  ${faqHtml([["", supportFaq]])}</div>
 </div></section>` }));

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
   <p>On a phone you can ask us to email you the link to open on your Mac. That sends one email, through our email provider Resend, and we don't keep your address or add it to any list.${site.turnstileSiteKey ? ` To keep bots from misusing it, the form loads Cloudflare Turnstile when you tap into it, which checks that a person is using the page.` : ""}</p>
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

// Press kit (/press/): fact sheet, ready-to-use descriptions, logos, icon, images and one ZIP of all of it.
// Files are written to public/press/ (not /assets/, which is cached for a year without a version).
// Screenshots: put PNG or JPG files in src/press/screenshots/ and they appear here and in the ZIP.
{
  const pressDir = join(here, "src", "press");
  const shotDir = join(pressDir, "screenshots");
  const shots = existsSync(shotDir) ? readdirSync(shotDir).filter((f) => /\.(png|jpe?g|webp)$/i.test(f)).sort() : [];
  const offer = site.launchOffer && site.launchOffer.ends && site.launchOffer.ends >= new Date().toISOString().slice(0, 10) ? site.launchOffer : null;
  const plans = paidPlans();
  const priceLine = plans.map((p) => `${p.name} $${p.price}`).join(", ");
  const catCounts = CAT_ORDER.map((id) => [catById[id].name, readyTools.filter((t) => t.category === id).length]).filter(([, n]) => n);
  const examples = { video: "compress a video to fit Discord, email or WhatsApp, trim it, make clips or turn it into a GIF",
    audio: "convert, compress, merge or transcribe audio", images: "convert HEIC to JPG, compress, resize, remove backgrounds, read text (OCR) or strip metadata",
    pdf: "compress, merge, split, sign, redact, password-protect or make PDFs searchable", files: "batch rename, check checksums, fix photo dates or merge CSV files" };
  const desc = {
    line: `${site.name}: ${readyTools.length} file tools for your Mac. ${site.tagline}`,
    short: `${site.name} is a Mac app with ${readyTools.length} tools for compressing, converting and fixing video, audio, images, PDFs and other files. Everything runs on your Mac, nothing is uploaded, and you pay once.`,
    long: [
      `${site.name} is a native Mac app with ${readyTools.length} file tools in one window. You can ${examples.video}; ${examples.images}; ${examples.pdf}; ${examples.audio}; and ${examples.files}.`,
      `Every tool runs on your Mac, so files are never uploaded, and there's no account. Presets are named by where the file is going, such as Discord, Gmail or WhatsApp, so you don't need to know codec settings. Results are saved as new files, and a compressed file that wouldn't be smaller is never saved.`,
      `${site.name} also has a built-in MCP server, so AI apps such as Claude, ChatGPT and Cursor can use the same tools on files on your Mac.`,
      `It costs $${PRICE()} once for one Mac (${priceLine}), with every 1.x update and the new tools added in them included, and a 7-day refund. It needs ${site.requirements}. ${site.name} is made by ${MAKER}, an independent studio.`,
    ],
  };
  const facts = [
    ["Product", site.name],
    ["Made by", `${MAKER}, an independent studio`],
    ...(site.launched ? [["Released", fmtDate(site.launched)]] : []),
    ["What it is", `A native Mac app with ${readyTools.length} file tools: ${catCounts.map(([n, c]) => `${n} ${c}`).join(", ")}`],
    ["Runs on", site.requirements],
    ["Price", `One-time purchase: ${priceLine}. No subscription.`],
    ...(offer ? [["Launch offer", `${offer.percent}% off with the code ${offer.code} until ${fmtDate(offer.ends)}`]] : []),
    ["Refund", site.refund],
    ["Updates", `${site.updates}, including new tools`],
    ["Privacy", "Files are processed on the Mac and never uploaded. No account, no analytics in the app."],
    ["AI apps", "Built-in MCP server for Claude, ChatGPT, Cursor and other AI apps"],
    ["Website", URL_BASE.replace(/^https?:\/\//, "")],
    ["Press contact", site.supportEmail],
  ];
  const keyPoints = [
    ["Every file job in one app", `${readyTools.length} tools for video, audio, images, PDFs and files, so there's no need for a different app or website for each job.`],
    ["Nothing is uploaded", "Every tool runs on the Mac, with Apple's frameworks or engines bundled in the app. It works offline, apart from tools that need a link you give them."],
    ["Fit any file under any limit", "Pick where the file is going (Discord, Gmail, WhatsApp or a size in MB) and FileCaddy makes it fit."],
    ["Safe with your files", "Results are new files. Originals aren't overwritten, and a compressed result that isn't smaller is never saved."],
    ["Works with AI apps", "A built-in MCP server lets Claude, ChatGPT, Cursor and other AI apps use the same tools on the Mac."],
    ["Pay once", `$${PRICE()} once for one Mac. Every 1.x update is included, with a 7-day refund.`],
  ];
  // Files offered one by one and in the ZIP: [file name in /press/, source, label, preview background]
  const brandSrc = (f) => join(here, "src", "assets", "brand", f);
  const files = [
    ["filecaddy-icon-1024.png", join(pressDir, "filecaddy-icon-1024.png"), "App icon, PNG, 1024 × 1024", ""],
    ["filecaddy-icon.svg", brandSrc("icon.svg"), "App icon, SVG", ""],
    ["filecaddy-mark-color.svg", brandSrc("glyph-color.svg"), "Logo mark for light backgrounds, SVG", "light"],
    ["filecaddy-mark-on-dark.svg", brandSrc("glyph-dark.svg"), "Logo mark for dark backgrounds, SVG", "dark"],
    ["filecaddy-mark-white.svg", brandSrc("glyph-white.svg"), "Logo mark, white, SVG", "dark"],
    ["filecaddy-mark-mono.svg", brandSrc("glyph-mono.svg"), "Logo mark, one colour, SVG", "light"],
    ["filecaddy-share-image.png", join(here, "src", "assets", "og.png"), "Share image, PNG, 1200 × 630", ""],
  ].filter(([, src]) => existsSync(src));
  const ills = readyTools.filter(hasIll);
  const readme = `${site.name} press kit
${URL_BASE}/press/

ONE LINE
${desc.line}

SHORT DESCRIPTION
${desc.short}

LONG DESCRIPTION
${desc.long.join("\n\n")}

FACT SHEET
${facts.map(([k, v]) => `${k}: ${v}`).join("\n")}

ALL ${readyTools.length} TOOLS
${CAT_ORDER.map((id) => `${catById[id].label}: ${toolsIn(id).filter((t) => t.status !== "coming").map((t) => t.name).join(", ")}`).join("\n")}

USING THESE FILES
You're free to use the icon, logo, images and text in articles, videos and reviews about ${site.name}.
Please write the name as ${site.name} (one word, capital F and C) and don't change the icon's colours or shape.
For a review licence or anything else, email ${site.supportEmail}.
`;
  // A small ZIP writer (stored, no compression: the images are already compressed). No dependencies.
  const CRC = new Uint32Array(256).map((_, n) => { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; return c >>> 0; });
  const crc32 = (buf) => { let c = 0xffffffff; for (const b of buf) c = CRC[(c ^ b) & 0xff] ^ (c >>> 8); return (c ^ 0xffffffff) >>> 0; };
  const zip = (entries) => {
    const local = [], central = []; let offset = 0;
    const dosTime = 0, dosDate = ((2026 - 1980) << 9) | (12 << 5) | 5; // fixed date, so the ZIP only changes when its files do
    for (const [name, data] of entries) {
      const n = Buffer.from(name, "utf8"), crc = crc32(data);
      const h = Buffer.alloc(30); h.writeUInt32LE(0x04034b50, 0); h.writeUInt16LE(20, 4); h.writeUInt16LE(0x0800, 6); h.writeUInt16LE(0, 8);
      h.writeUInt16LE(dosTime, 10); h.writeUInt16LE(dosDate, 12); h.writeUInt32LE(crc, 14); h.writeUInt32LE(data.length, 18); h.writeUInt32LE(data.length, 22); h.writeUInt16LE(n.length, 26); h.writeUInt16LE(0, 28);
      const c = Buffer.alloc(46); c.writeUInt32LE(0x02014b50, 0); c.writeUInt16LE(20, 4); c.writeUInt16LE(20, 6); c.writeUInt16LE(0x0800, 8); c.writeUInt16LE(0, 10);
      c.writeUInt16LE(dosTime, 12); c.writeUInt16LE(dosDate, 14); c.writeUInt32LE(crc, 16); c.writeUInt32LE(data.length, 20); c.writeUInt32LE(data.length, 24); c.writeUInt16LE(n.length, 28); c.writeUInt32LE(offset, 42);
      local.push(h, n, data); central.push(c, n); offset += 30 + n.length + data.length;
    }
    const cd = Buffer.concat(central), end = Buffer.alloc(22);
    end.writeUInt32LE(0x06054b50, 0); end.writeUInt16LE(entries.length, 8); end.writeUInt16LE(entries.length, 10); end.writeUInt32LE(cd.length, 12); end.writeUInt32LE(offset, 16);
    return Buffer.concat([...local, cd, end]);
  };
  const ZIP_NAME = "filecaddy-press-kit.zip";
  const zipBuf = zip([
    ["FileCaddy press kit/README.txt", Buffer.from(readme)],
    ...files.map(([f, src]) => [`FileCaddy press kit/${f}`, readFileSync(src)]),
    ...shots.map((f) => [`FileCaddy press kit/screenshots/${f}`, readFileSync(join(shotDir, f))]),
    ...ills.map((t) => [`FileCaddy press kit/tool-illustrations/${illId(t)}.webp`, readFileSync(join(here, "src", "assets", "tools", `${illId(t)}.webp`))]),
  ]);
  const kb = (n) => n >= 1e6 ? `${(n / 1e6).toFixed(1)} MB` : `${Math.max(1, Math.round(n / 1e3))} KB`;
  const copyBlock = (id, label, text) => `<div class="pressCopy glass"><div class="pressCopyHead"><h3 id="${id}-h">${esc(label)}</h3><button type="button" class="btn ghost small" data-copy="#${id}">Copy</button></div><div id="${id}" class="pressText">${[].concat(text).map((p) => `<p>${esc(p)}</p>`).join("")}</div></div>`;
  const pressCt = "web_press";
  addPage({ path: "press/", title: "Press kit", summary: `Fact sheet, descriptions, logos, icon and images for writing about ${site.name}.`, kind: "Page", keywords: "press kit media kit logo icon screenshots review" },
    layout({ path: "press/", ct: pressCt, title: `Press kit · ${site.name}`, description: `Everything for writing about ${site.name}: fact sheet, ready-to-use descriptions, app icon, logos and images, in one download.`,
      jsonld: [crumbsLd([["Press kit", "press/"]]), appLd()],
      body: (root) => `<section class="band"><div class="wrap">${crumbsHtml(root, [["Press kit"]])}
  <div class="pressHead">${appIcon(root, 96, "appIcon", true)}<div><h1 class="page">Press kit</h1>
   <p class="lead">Everything you need to write about ${esc(site.name)}: the facts, descriptions you can paste, and the icon, logos and images. Free to use in articles, videos and reviews.</p>
   <div class="ctas"><a class="btn main" href="${ZIP_NAME}" download>Download everything (ZIP, ${kb(zipBuf.length)})</a><a class="btn ghost" href="mailto:${esc(site.supportEmail)}?subject=${encodeURIComponent(`Press: ${site.name}`)}">Email us</a></div></div></div>

  <h2 class="pressH">Fact sheet</h2>
  <div class="glass pressFacts"><dl>${facts.map(([k, v]) => `<div><dt>${esc(k)}</dt><dd>${k === "Website" ? `<a href="${esc(URL_BASE)}/">${esc(v)}</a>` : k === "Press contact" ? `<a href="mailto:${esc(v)}">${esc(v)}</a>` : esc(v)}</dd></div>`).join("")}</dl></div>

  <h2 class="pressH">Descriptions</h2>
  <p class="note">Use them as they are or edit them. The tool count and prices update with the site.</p>
  <div class="pressCopies">${copyBlock("desc-line", "One line", desc.line)}${copyBlock("desc-short", "Short", desc.short)}${copyBlock("desc-long", "Long", desc.long)}</div>

  <h2 class="pressH">What makes it different</h2>
  <div class="cards">${keyPoints.map(([h, p]) => `<div class="feature glass"><h3>${esc(h)}</h3><p>${esc(p)}</p></div>`).join("")}</div>

  <h2 class="pressH">Icon and logos</h2>
  <div class="pressAssets">${files.map(([f, , label, bg]) => `<a class="pressAsset glass" href="${f}" download><span class="pressPrev${bg ? ` ${bg}` : ""}${f.endsWith("share-image.png") ? " wide" : ""}"><img src="${f}" alt="" loading="lazy" decoding="async"></span><b>${esc(label)}</b><span>${esc(f)}</span></a>`).join("")}</div>

  <h2 class="pressH">Screenshots</h2>
  ${shots.length
    ? `<div class="pressShots">${shots.map((f) => `<a class="glass" href="screenshots/${esc(f)}" download><img src="screenshots/${esc(f)}" alt="${esc(`${site.name} screenshot: ${f.replace(/\.[a-z]+$/i, "").replace(/[-_]+/g, " ")}`)}" loading="lazy" decoding="async"></a>`).join("")}</div>`
    : `<p>Email <a href="mailto:${esc(site.supportEmail)}?subject=${encodeURIComponent(`Screenshots: ${site.name}`)}">${esc(site.supportEmail)}</a> and we'll send current high-resolution screenshots, or tell us which tools you'd like shown.</p>`}

  ${ills.length ? `<h2 class="pressH">Tool illustrations</h2><p class="note">One for each tool, in light and dark. All ${ills.length} light versions are in the ZIP.</p>
  <div class="pressIlls">${ills.slice(0, 8).map((t) => `<a class="pressIll glass" href="${root}${esc(t.slug)}/">${ill(root, t)}<b>${esc(t.name)}</b></a>`).join("")}</div>` : ""}

  <h2 class="pressH">All ${readyTools.length} tools</h2>
  <div class="pressTools">${CAT_ORDER.map((id) => `<div><h3>${sq(id)}<a href="${root}${esc(catById[id].slug)}/">${esc(catById[id].label)}</a></h3><ul>${toolsIn(id).filter((t) => t.status !== "coming").map((t) => `<li><a href="${root}${esc(t.slug)}/">${esc(t.name)}</a></li>`).join("")}</ul></div>`).join("")}</div>

  <div class="split pressFoot">
   <div class="glass feature"><h3>Reviewing ${esc(site.name)}?</h3><p>Email <a href="mailto:${esc(site.supportEmail)}?subject=${encodeURIComponent(`Review licence: ${site.name}`)}">${esc(site.supportEmail)}</a> from your publication or channel and we'll send a free licence key. We usually answer within a day.</p></div>
   <div class="glass feature"><h3>Using these files</h3><p>You can use the icon, logos, images and text in anything about ${esc(site.name)}. Please write the name as ${esc(site.name)} (one word, capital F and C) and keep the icon's colours and shape as they are.</p></div>
  </div>
 </div></section>` }));
  mkdirSync(join(out, "press"), { recursive: true });
  writeFileSync(join(out, "press", ZIP_NAME), zipBuf);
  for (const [f, src] of files) cpSync(src, join(out, "press", f));
}

// 404
write("404.html", layout({ path: "404.html", noindex: true, title: `Page not found · ${site.name}`, description: "This page doesn't exist.",
  body: (root) => `<section class="band"><div class="wrap narrow"><h1 class="page">That page isn't here.</h1><p class="lead">Try the search (⌘K), or start from all tools.</p><div class="ctas"><a class="btn main" href="/tools/">All tools</a><a class="btn ghost" href="/">Home</a></div></div></section>` })
  .replace(/data-root="[^"]*"/, 'data-root="/"').replace(/(href|src)="\.\.\//g, '$1="/'));

// ---------- static assets, SEO files ----------
cpSync(join(here, "src"), out, { recursive: true });
// Older Safari (iOS/iPadOS before 17.5) drops every light-dark() colour: add plain fallbacks it can read.
for (const f of ["site.css", "tool.css"]) {
  const p = join(out, "assets", f);
  if (existsSync(p)) writeFileSync(p, lightDarkFallback(readFileSync(p, "utf8")));
}
// Stamp each module's imports (fit-video.js, devtool.js) so a changed helper is never served from a year-long cache.
for (const [file, deps] of Object.entries(ASSET_DEPS)) {
  const f = join(out, "assets", file);
  if (!existsSync(f)) continue;
  let src = readFileSync(f, "utf8");
  for (const d of deps.slice(1)) src = src.split(`from './${d}'`).join(`from './${d}?v=${assetV(d)}'`);
  writeFileSync(f, src);
}

const today = new Date().toISOString().slice(0, 10);
write("og-card/index.html", ogCard());
write("sitemap.xml", `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${pages.filter((p) => p.index).map((p) => `  <url><loc>${esc(abs(p.path))}</loc><lastmod>${today}</lastmod></url>`).join("\n")}
</urlset>
`);
write("robots.txt", `User-agent: *\nAllow: /\nDisallow: /go/\n\nSitemap: ${URL_BASE}/sitemap.xml\n`);
// Tracked download links: /go/download?ct=<token> → the download page (pre-launch: the waitlist). Netlify keeps the query string.
{
  const lines = [`/go/download  ${site.downloadUrl || "/download/"}  302`];
  // Plain /buy/ is what the app's "Buy for $19" buttons open, so it goes to the 1-Mac plan (the first).
  const single = paidPlans()[0];
  for (const p of paidPlans()) {
    const to = p.checkout ? checkoutUrl(p) : "/pricing/";
    lines.push(`/buy/${p.id}/  ${to}  302`, `/buy/${p.id}  ${to}  302`);
  }
  const buyAll = single && single.checkout ? checkoutUrl(single) : "/pricing/";
  lines.push(`/buy/  ${buyAll}  302`, `/buy  ${buyAll}  302`);
  // Sparkle's update feed lives in the public releases repo, next to the DMGs.
  if (site.releasesRepo) lines.push(`/appcast.xml  https://github.com/${site.releasesRepo}/releases/latest/download/appcast.xml  302`);
  write("_redirects", lines.join("\n") + "\n");
}
write("search-index.json", JSON.stringify(pages.map((p) => ({ title: p.title, url: "/" + p.path, summary: p.summary || "", kind: p.kind, keywords: p.keywords || "" }))));
const listed = (slug) => pages.some((p) => p.path === `${slug}/` && p.index);
const toolLines = tools.filter((t) => listed(t.slug)).map((t) => `- [${t.name}](${abs(t.slug + "/")}): ${t.summary || ""}${t.status === "coming" ? " (coming soon)" : ""}`).join("\n");
write("llms.txt", `# ${site.name}

> ${site.tagline} ${site.pitch} ${site.requirements}. $19 once for one Mac, every tool included; ${site.refund}. No free trial. No account, no uploads.

## Tools
${toolLines || "- [All tools](" + abs("tools/") + ")"}

## More
- [Pricing](${abs("pricing/")})
- [Privacy](${abs("privacy/")}): every network call the app makes
- [Security](${abs("security/")})
${guidesIndexable ? `- [Guides](${abs("guides/")})\n` : ""}${glossaryIndexable ? `- [Glossary](${abs("glossary/")})\n` : ""}- [About](${abs("about/")})
- [Press kit](${abs("press/")}): fact sheet, descriptions, logos and icon
- [Full text for AI tools](${abs("llms-full.txt")})
`);
write("llms-full.txt", `# ${site.name} (${URL_BASE})

${site.tagline} ${site.pitch}
Requirements: ${site.requirements}. No free trial or free tools. Pricing: ${arr(site.plans).map((p) => `${p.name} $${p.price}`).join(", ")}. ${site.refund}. ${site.updates}.

${pages.filter((p) => p.index && (p.kind === "Tool" || p.kind === "Guide")).map((p) => `## ${p.title}\nURL: ${abs(p.path)}\n${p.text || p.summary || ""}\n`).join("\n")}`);

console.log(`Built ${pages.length} pages into public/ (${tools.length} tools, ${glossary.length} terms, ${guides.length} guides).`);
