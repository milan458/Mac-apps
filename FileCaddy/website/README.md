# filecaddy.app website

A static site: plain HTML, CSS and ES modules, no build step. Every tool runs in the visitor's
browser (WebCodecs), so nothing is uploaded and there is no server code. The strategy and page
roadmap are in [../docs/WEBSITE.md](../docs/WEBSITE.md).

## Preview locally

WebCodecs only works on secure pages, and `http://localhost` counts:

```bash
python3 -m http.server 8000 --directory FileCaddy/website
```

Then open http://localhost:8000/discord-video-compressor/.

## Layout

| Path | What it is |
|---|---|
| `discord-video-compressor/index.html` | First tool page (target: "discord video compressor", "video compressor for discord") |
| `assets/fit-video.js` | Engine: fits a video under a byte limit (plan bitrate → pick resolution → encode → retry on overshoot) |
| `assets/video-tool.js` | Shared UI for "fit a video under a size" pages; reuse it for `/compress-video` with different presets |
| `assets/site.css` | Shared styles, light and dark |
| `vendor/mediabunny-1.66.5/` | [Mediabunny](https://mediabunny.dev) (MPL-2.0), unmodified, self-hosted so no third-party CDN sees visitors |

## Before going live

- Pages the app and this page link to, not built yet: `/` (home), `/compress-video`, `/mac`,
  `/buy`, `/support`, `/privacy`, and `/appcast.xml` for Sparkle updates.
- Any static host works (Netlify, Cloudflare Pages, GitHub Pages). Serve directories as clean
  URLs (`/discord-video-compressor` → `discord-video-compressor/index.html`) and `.mjs` as
  `text/javascript`.

## Tested

Headless Chromium (Linux), December 2026, all under the limit on the first pass, output plays:

| Input | Limit | Result |
|---|---|---|
| 45 s, 1080p60, 69 MB | 20 MB | 18.9 MB, 1080p30, AAC audio kept, 11 s |
| 20 s vertical 1080×1920 MOV, 38 MB | 10 MB | 9.5 MB, 1080×1920, 5 s |
| 8 min 720p, 188 MB | 20 MB | 19.1 MB, 426×240, 2 min |
| 1 h (planner check) | 20 MB | Refuses: "needs at least 70 MB" |

Audio: AAC is encoded where the browser can (Chrome/Edge/Safari on Mac and Windows); otherwise
the original AAC track is copied if it fits the budget, otherwise Opus. Not yet tested by hand
in Safari, Firefox, or with real iPhone HEVC footage.
