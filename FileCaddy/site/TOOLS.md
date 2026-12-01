# Free browser tools on filecaddy.app

Tool pages that do the job in the visitor's browser (WebCodecs), so nothing is uploaded and
there is no server code. They bring search traffic and point Mac visitors to the app. Strategy
and page roadmap: [../docs/WEBSITE.md](../docs/WEBSITE.md).

## Preview locally

WebCodecs only works on secure pages, and `http://localhost` counts:

```bash
python3 -m http.server 8000 --directory FileCaddy/site/public
```

Then open http://localhost:8000/discord-video-compressor/.

## Layout

| Path | What it is |
|---|---|
| `public/discord-video-compressor/index.html` | First tool page (target: "discord video compressor", "video compressor for discord") |
| `public/assets/fit-video.js` | Engine: fits a video under a byte limit (plan bitrate → pick resolution → encode → retry on overshoot) |
| `public/assets/video-tool.js` | Shared UI for "fit a video under a size" pages; reuse it for `/compress-video` with different presets |
| `public/assets/site.css` | Shared styles, light and dark |
| `public/vendor/mediabunny-1.66.5/` | [Mediabunny](https://mediabunny.dev) (MPL-2.0), unmodified, self-hosted so no third-party CDN sees visitors |

## Adding the next tool page

Copy `discord-video-compressor/`, change the copy, the presets (the radio buttons in `#targets`)
and `data-suffix`. `/compress-video` is next (33,100 searches, KD 34): same engine, presets for
email, WhatsApp and custom sizes. Link each new page from the landing page footer.

## Still to build before launch

The Mac app links to `/buy`, `/support` and `/privacy`, and Sparkle reads `/appcast.xml`.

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
