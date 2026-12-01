# Site build contract (filecaddy.app)

`node build.mjs` (no npm deps, Node 18+) reads `content/*.json` + `src/` and writes the whole site to
`public/` (git-ignored; Netlify and Cloudflare run the build). Pretty URLs: each page is `public/<path>/index.html`.

## URLs
- `/` home · `/pricing/` · `/download/` · `/privacy/` · `/security/` · `/tools/` (all tools) · `/404.html`
- Tool pages `/<slug>/`, slugs (exactly these 25, in this order):
  compress-video-mac, convert-video-to-mp4-mac, trim-video-mac, resize-crop-video-mac, video-to-gif-mac,
  extract-audio-from-video-mac, convert-audio-mac, transcribe-audio-mac,
  compress-images-mac, convert-images-mac, heic-to-jpg-mac, resize-images-mac, remove-background-mac,
  extract-text-from-image-mac, remove-metadata-mac,
  compress-pdf-mac, merge-pdf-mac, split-pdf-mac, organize-pdf-pages-mac, jpg-to-pdf-mac, pdf-to-jpg-mac,
  sign-pdf-mac, pdf-password-mac, ocr-pdf-mac, batch-rename-files-mac
- Category hubs `/<slug>/`: video-tools-mac, audio-tools-mac, image-tools-mac, pdf-tools-mac, file-tools-mac
- `/glossary/` and `/glossary/<slug>/` · `/guides/` and `/guides/<slug>/`
- `/sitemap.xml`, `/robots.txt`, `/llms.txt`, `/llms-full.txt`, `/search-index.json`, `/_headers`

## content/tools.json — array of
```json
{ "slug": "compress-video-mac", "toolId": "compress-video", "name": "Compress Video",
  "category": "video",            // video | audio | images | pdf | files
  "free": false, "status": "ready",   // "ready" or "coming" (Transcribe)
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

## content/compare.json — homepage "what macOS already does"
`{ "builtIns": [{ "job": "Compress a video to a size limit", "macos": "Not available (QuickTime exports fixed resolutions)", "fileCaddy": "Any size: Discord 10 MB, email 25 MB…", "slug": "compress-video-mac" }],
   "instead": [{ "kind": "A video compressor", "typical": "$15–$49" }] }`

## Writing rules
Plain, specific, honest. Never invent testimonials, user counts, ratings, or features the app doesn't have
(check Sources/FitTools and docs/TOOLS.md). No competitor brand names (Apple's built-in apps are fine).
Name presets by destination. Sentence case. No emoji.
