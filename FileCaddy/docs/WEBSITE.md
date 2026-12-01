# Website plan (filecaddy.app)

Goal: bring people to filecaddy.app from search, let them do the job right there, and sell the
Mac app to the ones on a Mac.

Data: Semrush, US database, December 2026. Volume = monthly searches. KD = keyword difficulty
(0–100; under ~40 is realistic for a new site).

## What the competitors show

| Site | Approach | US organic visits / month |
|---|---|---|
| freeconvert.com | One working browser tool per page | ~300,000 from its video converter page alone; video compressor 181,000, mp4→mp3 76,000, heic→jpg 33,000 |
| 8mb.video | One page, one tool (Discord video compressor) | ~44,000, of which ~26,000 search its own name |
| compresto.app | Mac app + large blog | ~2,500 despite 7,337 ranking keywords |

1. **Working tools get visitors; articles about them don't.** Compresto's blog-first approach
   barely moves.
2. **A memorable brand becomes a search term** (8mb.video). The name is FileCaddy; keywords go in
   page titles.
3. **"…mac" searches are tiny** (compress pdf mac 720, remove background mac 90). Traffic comes from
   everyone; the site sells the app to Mac visitors.

## Strategy

- Every tool page **does the job in the browser, on the visitor's device**: nothing is uploaded,
  which is the same promise as the app.
- The browser version has sensible limits; the app is the upgrade: batch, big files, every format,
  fit-under presets for every tool, offline, 24 tools in one place.
- Mac visitors see "Get FileCaddy for Mac". Everyone else gets the tool (and, later, a waitlist).
- Page titles carry the keyword: "Discord Video Compressor (Free, No Upload) – FileCaddy".

## Page roadmap

### 1. Launch

| Page | Path | Volume | KD |
|---|---|---|---|
| Discord video compressor | `/discord-video-compressor` | 8,100 ("video compressor for discord") + 6,600 ("discord video compressor") | 13 / 30 |
| Compress video | `/compress-video` | 33,100 | 34 |
| Merge PDF | `/merge-pdf` | 135,000 | 26 |
| GIF compressor | `/gif-compressor` | 27,100 + 14,800 ("compress gif") | 59 / 35 |
| Gmail / Outlook attachment size limit (guide) | `/guides/…` | 2,900 each | 29 / 25 |
| Discord file size limit (guide) | `/guides/discord-file-size-limit` | 1,900 | 33 |

### 2. Next

| Page | Volume | KD | Needs |
|---|---|---|---|
| mp4 to mp3 / video to mp3 | 135,000 / 74,000 | 47 / 53 | MP3 encoder (LAME in the app) |
| m4a to mp3 / wav to mp3 | 40,500 / 33,100 | 42 / 36 | same |
| png to pdf / heic to pdf | 110,000 / 40,500 | 50 / 38 | |
| split pdf | 40,500 | 47 | |
| mkv to mp4 | 22,200 | 27 | ffmpeg in the app |
| remove password from pdf | 6,600 | 28 | |
| resize video | 3,600 | 17 | |
| remove metadata from photo | 1,900 | 38 | |

### 3. Later (huge but hard)

heic to jpg 246,000 (KD 69) · compress pdf 135,000 (79) · video to gif 135,000 (64) ·
webp to png 201,000 (58) · pdf to jpg 301,000 (82) · jpg to pdf 450,000 (84) ·
remove background 823,000 (96) · image compressor 49,500 (90).

### App pages ("for Mac", small but ready to buy)

compress pdf mac 720 · reduce pdf size mac 720 · convert heic to jpg on mac 390 ·
merge pdf mac 390 · resize image mac 390 · video compressor mac 170 (KD 17) ·
trim video mac 170 · sign pdf mac 260 (KD 14) · batch rename files mac 320.

## Gaps in the app worth closing (by search demand)

- **MP3 export**: unlocks ~280,000 searches (mp4/video/m4a/wav to mp3).
- **GIF compressor**: 27,100 + 14,800; the app already writes GIFs.
- **Transcribe**: "transcribe audio to text" 22,200, CPC $3.08 (on-device, Apple Speech framework).
- **AVIF to JPG**: 33,100; ImageIO already reads AVIF.
- PDF to Word (450,000) is big but hard to do well; not now.

## Avoid

reduce file size (KD 92), file size reducer (99), make file smaller (96), photo compressor (87):
high volume but unwinnable for a new site.
