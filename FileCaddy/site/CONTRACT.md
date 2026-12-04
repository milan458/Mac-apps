# Site build contract (filecaddy.app)

- **When unsure, follow [mactoolbox.app](https://mactoolbox.app)** (Toolbox for Mac by Nikhil Barik): the same model (pay-once Mac tool pack, $19/1 Mac, Dodo Payments as merchant of record, MCP for AI apps). Check how it handles a page, policy, price, wording or feature before deciding something new.

`node build.mjs` (no npm deps, Node 18+) reads `content/*.json` + `src/` and writes the whole site to
`public/` (git-ignored; Netlify and Cloudflare run the build). Pretty URLs: each page is `public/<path>/index.html`.

## URLs
- `/` home · `/pricing/` · `/download/` · `/privacy/` · `/security/` · `/tools/` (all tools) · `/404.html`
- Tool pages `/<slug>/`, slugs (exactly these 51 at launch, in this order):
  compress-video-mac, convert-video-to-mp4-mac, trim-video-mac, resize-crop-video-mac, video-to-gif-mac,
  screen-recording-to-mp4-mac, split-video-mac, rotate-flip-video-mac, extract-frames-from-video-mac,
  video-file-info-mac, convert-subtitles-mac, shift-subtitle-timing-mac,
  extract-audio-from-video-mac, convert-audio-mac, transcribe-audio-mac, compress-audio-mac, merge-audio-files-mac,
  compress-images-mac, convert-images-mac, heic-to-jpg-mac, resize-images-mac, remove-background-mac,
  extract-text-from-image-mac, remove-metadata-mac, images-to-gif-mac, watermark-images-mac, crop-images-mac,
  rotate-flip-images-mac, combine-images-mac,
  compress-pdf-mac, merge-pdf-mac, split-pdf-mac, organize-pdf-pages-mac, jpg-to-pdf-mac, pdf-to-jpg-mac,
  sign-pdf-mac, pdf-password-mac, ocr-pdf-mac, redact-pdf-mac, flatten-pdf-form-mac, add-page-numbers-pdf-mac,
  crop-pdf-mac, grayscale-pdf-mac, web-page-to-pdf-mac, extract-images-from-pdf-mac,
  batch-rename-files-mac, file-checksum-mac, split-large-files-mac, fix-file-dates-mac,
  organize-files-into-folders-mac, merge-csv-files-mac
- After launch, 6 to 7 tools join every week (`content/roadmap.json`); each gets a page here when it ships.
- Category hubs `/<slug>/`: video-tools-mac, audio-tools-mac, image-tools-mac, pdf-tools-mac, file-tools-mac
- `/glossary/` and `/glossary/<slug>/` · `/guides/` and `/guides/<slug>/`
- Free browser tools `/<slug>/` from `content/webtools.json` (no `-mac` suffix: they run in any browser), e.g. `/discord-video-compressor/`, and their hub `/free-tools/`
- `/sitemap.xml`, `/robots.txt`, `/llms.txt`, `/llms-full.txt`, `/search-index.json`, `/_headers`

## content/tools.json — array of
```json
{ "slug": "compress-video-mac", "toolId": "compress-video", "name": "Compress Video",
  "category": "video",            // video | audio | images | pdf | files
  "free": false, "status": "ready",   // "ready" or "coming" (all 51 are ready at launch)
  "h1": "Compress video on Mac to any size",
  "metaTitle": "Compress Video on Mac to Any Size, Offline · FileCaddy",   // ≤ 60 chars
  "metaDescription": "…",          // ≤ 155 chars
  "searchTerms": ["compress video mac", "…"],
  "summary": "One line for cards and lists.",
  "intro": "2–3 sentences.",
  "presets": [{ "name": "Discord 10 MB", "detail": "…" }],
  "steps": ["Drop …", "Pick …", "…"],
  "features": [{ "title": "…", "body": "…" }],          // 3–4
  "builtIn": { "app": "QuickTime Player", "does": "…", "fileCaddyAdds": "…" },   // or null
  "limits": ["Honest current limits, e.g. MKV input needs the next update."],  // may be []
  "faq": [{ "q": "…", "a": "…" }],                      // 3–5
  "related": ["compress-pdf-mac", "…"],                 // 3 slugs from the list above
  "window": { "rows": [{ "name": "standup.mov", "before": "412 MB", "after": "9.6 MB" }], "preset": "Discord · 10 MB" }
}
```
## content/categories.json — array of
`{ "slug": "video-tools-mac", "id": "video", "name": "Video", "h1": "…", "metaTitle": "…", "metaDescription": "…", "intro": "…", "highlights": ["…"] }`

## content/glossary.json — array of
`{ "slug": "bitrate", "term": "Bitrate", "short": "One sentence.", "body": ["paragraph", "…"], "tools": ["compress-video-mac"] }`

## content/guides.json — array of
`{ "slug": "send-large-video-discord", "h1": "…", "metaTitle": "…", "metaDescription": "…", "intro": "…",
   "sections": [{ "h2": "…", "body": ["paragraph"], "steps": ["optional"] }], "tools": ["compress-video-mac"] }`

## content/webtools.json — array of
Free tools that run in the visitor's browser (nothing uploaded). Same review gate, byline, sources and test fields
as tools and guides; `test.automated` records the automated browser run, `test.result` the hand test on a Mac.
`{ "slug": "discord-video-compressor", "engine": "fit-video", "name": "…", "h1": "…", "metaTitle": "…", "metaDescription": "…",
   "intro": "…", "badges": ["No upload"], "suffix": "discord", "targets": [{ "id": "free", "label": "Discord", "detail": "Free · 20 MB", "bytes": 20000000, "default": true }],
   "steps": [["Choose your video.", "…"]], "table": { "h2": "…", "head": [], "rows": [[]], "note": "…" }, "faq": [{ "q": "…", "a": "…" }],
   "tools": ["compress-video-mac"], "guides": ["send-large-video-discord"] }`
Download token: `web_w_<slug>`.
Optional for every tool: `"group"` (`"dev"` or `"video"`, for the hub and footer), `"short"` (footer label) and `"blurb"`
(one line for the hub and "More free tools" lists).

Engines: `fit-video` (above, `src/assets/video-tool.js`) and the developer tools, whose markup is in `devtools.mjs` and
script in `src/assets/dev-<name>.js` (shared helpers in `devtool.js`): `diff` (text compare), `timestamp`, `jwt`, `uuid`,
`color`, `yaml` (uses `src/vendor/js-yaml-4.1.0`, MIT), `csv` and `cron`. Developer tools need no `targets` or `suffix`;
`table.rows` cells may contain `\n` for line breaks.

## content/compare.json — homepage "what macOS already does"
`{ "builtIns": [{ "job": "Compress a video to a size limit", "macos": "Not available (QuickTime exports fixed resolutions)", "fileCaddy": "Any size: Discord 10 MB, email 25 MB…", "slug": "compress-video-mac" }],
   "instead": [{ "kind": "A video compressor", "typical": "$15–$49" }] }`

## Writing rules
The maker is **Inertia Projects** everywhere (byline, about page, footer, copyright, "how it was made"). Never a personal name.
Plain, specific, honest. Never invent testimonials, user counts, ratings, or features the app doesn't have
(check Sources/FitTools and docs/TOOLS.md). No competitor brand names (Apple's built-in apps are fine).
Name presets by destination. Sentence case. No emoji.

## Page spec (from "Vaultaire's playbook for DayXero and Noxium", 28 Nov 2026) — applies to every page

1. **One page per question.** No near-duplicates for close searches (doorway pages). `heic-to-jpg-mac` is about
   iPhone photos; `convert-images-mac` is about choosing formats (PNG, WebP, TIFF, HEIC export).
2. **Title and H1:** the search in plain words, under ~60 characters. No year unless the page is about that year.
3. **Opening:** the first one or two sentences answer the question. The next says who it's for.
4. **Body:** H2s written as the reader's questions or steps. Tables only for real comparisons; numbered steps for how-tos.
   Guides: whatever answers it, usually 1,200–2,000 words, no padding. Tool pages can be shorter.
5. **One thing only we can add, on every page:** a test run on a Mac (macOS version and date), a real app screenshot,
   our own number, or a small free tool. Until it exists the page carries a `test.plan` and stays noindex.
6. **Sources:** 2–5 primary sources, linked (Apple Support for built-in macOS features; the service's own help page for
   upload limits). Every number links to its source or comes out. No price ranges without a dated source.
7. **Our own app:** named where it fits, with a plain line that it's ours. No "best" claims without a test.
8. **FAQ:** 3–6 questions in real search phrasing.
9. **Buttons:** one after the answer, one at the end, plus header and footer, all through `/go/download?ct=<token>`
   (`web_t_<slug>` tool pages, `web_g_<slug>` guides, `web_c_<slug>` categories, `web_home`). `/go/` is blocked in
   robots.txt. Pre-launch `/go/download` leads to the waitlist, which records the token.
10. **Links:** 3–5 to related pages, plus one link in from a page that already gets traffic (the home page).
11. **Byline and dates:** "Inertia Projects", linking to `/about/` (the studio that builds FileCaddy). Visible "Published" and "Last updated"
    that match the JSON-LD. `updated` changes only when the content does.
12. **How it was made:** one line at the end. Before review: "Drafted with AI help. Testing and review by Inertia Projects in
    progress." After: "Drafted with AI help, tested and checked by Inertia Projects."
13. **Review before publishing:** Inertia Projects reads each page in its PR, checks facts against sources, runs the test.
14. **Not in bulk:** at launch only home, tools index, category hubs, pricing, download, privacy, security and about are
    indexable. Each tool, guide and glossary page becomes indexable only when `review.reviewed` and `review.tested` are
    true, about 2 a week. Noindexed pages are left out of sitemap.xml and llms*.txt.

### Extra content fields (tools, guides, glossary)
```json
"published": "2026-12-01", "updated": "2026-12-01",
"sources": [{ "title": "Apple Support: Merge PDFs in Preview on Mac", "url": "https://support.apple.com/…" }],
"test": { "plan": "The test Inertia Projects will run on a Mac to back this page", "result": null },
"review": { "reviewed": false, "tested": false }
```
compare.json `instead` items: `{ "kind": "A video compressor", "note": "…" }` — no prices unless each has a dated source.
