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
  fit-under presets for every tool, offline, 51 tools in one place.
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

## Competitor research (Semrush, US, December 2026)

### Who gets the traffic

| Tier | Site | US organic visits / month | Keywords | What wins |
|---|---|---|---|---|
| Big | ilovepdf.com | 3,364,000 | 150,000 | One PDF tool per page |
| Big | freeconvert.com | 2,783,000 | 276,000 | One converter per format pair |
| Big | cloudconvert.com | 1,938,000 | 98,000 | Same |
| Big | smallpdf.com | 1,524,000 | 120,000 | PDF tools |
| Big | ezgif.com | 963,000 | 40,000 | GIF tools (#1 for gif compressor, crop gif, gif to mp4) |
| Mid | clideo.com | 447,000 | 74,000 | Video tools; #1 for reverse video, cut audio |
| Mid | pdfgear.com | 122,000 | 46,000 | Free PDF app + web tools + how-to articles |
| Mid | tinywow.com | 69,000 | 25,000 | Many tools, ranks 3–9 |
| Mid | 8mb.video | 45,000 | 888 | **One tool**: the Discord compressor cluster, all #1 |
| Mac app | pdfexpert.com | 36,000 | 10,000 | Brand + how-to pages (crop PDF, split PDF) |
| Mac app | charliemonroe.net (Permute, Downie) | 19,000 | 508 | Almost all brand searches |
| Mac app | compresto.app | 2,500 | 7,400 | Blog long tail: many keywords, little traffic |
| Mac app | mactoolbox.app | 0 | 26 | "… on Mac" pages ranking 27–91 |

Lessons:
1. **Mac apps get almost nothing from Google except their own name.** Traffic goes to sites with a
   working tool on the page. Our "X for Mac" pages are the sales pages, not the traffic source.
2. **A narrow site can own a cluster** (8mb.video: 888 keywords, all Discord, all #1). Depth on
   one topic beats 51 thin topics for a new domain.
3. **Blog long tail doesn't pay** (Compresto: 7,400 keywords, 2,500 visits).
4. **Every big player uploads the file** to its servers, with limits, queues, watermarks or
   sign-ups. "Runs in your browser, nothing uploaded" is a real difference to put in titles.

### Gaps: high volume, low difficulty (KD under ~40), something we can build

| Search | Volume | KD | Who holds it now | Our page |
|---|---|---|---|---|
| merge pdf | 135,000 | 26 | iLovePDF, Smallpdf, PDFgear #8 | Browser Merge PDF |
| compress video | 33,100 | 34 | FreeConvert #1, Clideo #4, 8mb #12 | Browser compressor (Discord engine) |
| mov to mp3 | 22,200 | **9** | CloudConvert #1 | Browser audio extractor |
| mkv to mp4 | 22,200 | 27 | CloudConvert #1 | Browser remux (no re-encode) |
| wav to mp3 | 33,100 | 36 | CloudConvert, FreeConvert | Browser audio converter |
| compress mp4 | 12,100 | 33 | FreeConvert #1 | Same page as compress video |
| reverse video / video reverser | 6,600 / 5,400 | 36 / **8** | Clideo #1 | Browser reverse video |
| remove password from pdf | 6,600 | 28 | big PDF sites | Browser tool |
| discord banner size | 6,600 | **11** | articles | Discord sizes guide + resizer |
| discord emoji size | 2,400 | **13** | articles | Same |
| discord pfp size | 1,600 | 16 | articles | Same |
| discord file size limit | 1,900 | 33 | articles | Guide, links to the compressor |
| compress gif for discord | 480 | 26 | Compresto (blog) | GIF compressor, Discord preset |
| gmail / outlook attachment size limit | 2,900 / 2,900 | 29 / 25 | articles | Guides, link to compressors |
| email attachment size limit | 1,600 | 24 | articles | Same |
| how to send large video files | 3,600 | 26 | articles | Guide (CPC $2.56: buyers) |
| remove metadata from photo / remove exif data | 1,900 / 1,000 | 38 / 36 | Compresto #1 with a tool page | Browser EXIF remover |
| how to crop a pdf / how to separate pages in pdf | 4,400 / 3,600 | 41 / 34 | PDF Expert #5–6 (how-to pages) | How-to guides + app pages |
| mov to gif / crop gif | 8,100 / 8,100 | 32 / 33 | ezgif #1, TinyWow | Browser GIF tools (later) |
| gif compressor / compress gif | 22,200 / 14,800 | 34 / 35 | ezgif #1, FreeConvert #2 | Browser GIF compressor (later) |

Too hard for now: heic to jpg (KD 69), mp4 to gif (66), mov to mp4 (60), webm to mp4 (63),
compress png/jpeg (53/59), instagram video size (54), compress video for email (71),
anything with "converter" or "editor" in it (70–100).

Small in the US but large elsewhere (check the India database before building): compress image to
50kb / 100kb, compress pdf to 100kb / 200kb (form uploads).

### Plan

1. **Own the Discord cluster** (like 8mb.video, but for every Discord limit): the compressor we
   have, plus a Discord sizes guide (banner, emoji, pfp, file limit) with a free resizer for
   emoji, stickers, pfp and banner, plus GIF compression to Discord's limits. ~15,000 searches at
   KD 11–33 that articles hold today.
2. **Merge PDF in the browser**: the single biggest easy keyword (135,000 at KD 26).
3. **Reuse the video engine**: compress video / compress mp4, mkv to mp4, reverse video, mov to
   mp3 (KD 9). One engine, five pages, ~100,000 searches.
4. **Limit guides** that answer the question and hand over to a tool: Gmail, Outlook and email
   attachment limits, how to send large video files, WhatsApp video limit.
5. **How-to pages for app tools** (PDF Expert's pattern): how to crop a PDF, how to split PDF
   pages, how to remove photo metadata on Mac, each ending in the free tool or the app.
6. Later, once the domain has links: GIF tools (ezgif's ground), heic to png, wav/m4a to mp3, split pdf.

Every free tool page: title "<Tool> (Free, No Upload)", the job done on the page, a size or batch
limit that the app removes, "Get FileCaddy for Mac" for Mac visitors, and links between related tools.
