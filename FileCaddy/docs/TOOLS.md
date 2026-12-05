# Tool status

Status as of 30 Nov 2026. **Written** = engine and tests in the repo, **not yet compiled on a Mac**
(the first macOS CI run is the first build).

| # | Tool | id | Engine | Presets | Status |
|---|---|---|---|---|---|
| 1 | Compress Video (hero) | `compress-video` | AVAssetReader → AVAssetWriter, VideoToolbox H.264/HEVC, explicit bitrate; fit-under via bitrate search, auto-downscale | Discord 20 MB, Discord 50 MB (Nitro Basic), Email 25 MB, WhatsApp, iMessage, Light, Balanced, Strong, Screen recording | Written |
| 2 | Convert Video | `convert-video` | Passthrough remux or re-encode | Fast (no re-encode), Make compatible (H.264 MP4), HEVC, MOV, Remove audio | Written; MKV/WebM/AVI need bundled ffmpeg |
| 3 | Trim Video & Audio | `trim` | Passthrough export; frame-exact re-encode option; WAV/AIFF sample-exact | Lossless, Remove first 5 s, Remove last 5 s, Frame-exact | Written |
| 4 | Resize & Crop Video | `resize-crop-video` | Shared transcoder (centre crop, scale) | 9:16, 1:1, 16:9, 4:5, 1080p, 720p, 480p | Written |
| 5 | Video to GIF | `video-to-gif` | AVAssetImageGenerator → CGImageDestination GIF; frame cap | Small, Medium, Large, Choppy & tiny, Discord 20 MB | Written |
| 6 | Extract Audio | `extract-audio` | Audio-only passthrough to M4A, else re-encode; WAV/AIFF | M4A, WAV, AIFF | Written |
| 7 | Convert Audio | `convert-audio` | AVAudioFile + AVAudioConverter | M4A 256/128, WAV, AIFF, FLAC, Apple Lossless | Written; **MP3 needs bundled LAME** |
| 8 | Transcribe | `transcribe` | Apple Speech framework, on-device only (`requiresOnDeviceRecognition`); audio decoded to 16 kHz mono and recognised in pieces of up to 60 s cut at the quietest moment; cue layout in FitCore (`Transcript`) | Text and subtitles, Text only, Subtitles, Text with times | Written; needs `NSSpeechRecognitionUsageDescription` (in project.yml), so it runs in the app only, not the CLI |
| 9 | Compress Images | `compress-images` | ImageIO re-encode; fit-under over quality, then scale | Light, Balanced, Strong, Web, Fit under 2 MB, Fit under 500 KB | Written; PNG is lossless-only (no quantiser yet) |
| 10 | Convert Images (+ HEIC to JPG) | `convert-images`, `heic-to-jpg` | ImageIO | JPG, PNG, HEIC, WebP, TIFF | Written; WebP export depends on macOS support (checked at runtime) |
| 11 | Resize Images | `resize-images` | ImageIO decode-time downsampling | Web 1600, Email 1024, Retina 2x, Full HD, Square 1080, Thumbnail | Written |
| 12 | Remove Background | `remove-background` | Vision foreground instance mask (macOS 14) | Transparent PNG, White background, Sticker | Written |
| 13 | Extract Text (OCR) | `extract-text` | Vision text recognition; real PDF text when present | Accurate, Fast, OCR every page | Written |
| 14 | Remove Metadata | `remove-metadata` | Lossless ImageIO metadata copy, verified, re-encode fallback; PDF attributes | Remove everything, Location only | Written |
| 15 | Compress PDF (hero) | `compress-pdf` | PDFKit JPEG/screen image options; scanned pages re-rendered; fit-under search; `previewSizes` for side-by-side | Light, Medium, Strong, Fit under … | Written |
| 16 | Merge PDFs | `merge-pdfs` | PDFKit; images become pages; bookmark per file | — | Written |
| 17 | Split / Extract Pages | `split-pdf` | Ranges, every N, one per page | One file per page, Every 2 pages, First page only | Written |
| 18 | Organize & Delete Pages | `organize-pages` | Order / delete / rotate engine for the coming thumbnail grid | — | Written (engine only; grid UI is app work) |
| 19 | Images to PDF | `images-to-pdf` | CoreGraphics PDF context, JPEG pass-through | Fit to image, A4, Letter, Full quality | Written |
| 20 | PDF to Images | `pdf-to-images` | Display-space renderer (rotation-correct) | JPG 150, PNG 300, Screen 72, HEIC 150 | Written |
| 21 | Sign PDF | `sign-pdf` | Signature image flattened onto one page | — | Written (engine only; draw/type signature UI is app work) |
| 22 | Add / Remove Password | `pdf-password` | PDFKit write options; verified decryption with rebuild fallback | — | Written |
| 23 | Make PDF Searchable | `make-searchable` | Vision OCR + invisible text layer, skips pages with text | — | Written |
| 24 | Batch Rename | `batch-rename` (+ `filecaddy rename`) | `BatchRename` in FitCore: find/replace, regex, template tokens, case, conflicts, two-phase apply with rollback. Renames in place (combine mode, so numbering is in order); refuses the whole batch if any new name is invalid, duplicated or taken; Preview only; old → new in the result text | Date first, Numbered, Web friendly | Written |
| 25 | Make Clips | `make-clips` | `MakeClipsTool.makeClips(from:…)` takes any local video URL. Ranges and chunking in FitCore (`ClipPlan`); each clip read upright through AVAssetReaderVideoCompositionOutput, re-framed per frame with Core Image (moving crop from Vision face samples smoothed by `ReframePath`, or the whole picture on a blurred copy), captions drawn with Core Text and composited, H.264 + AAC via AVAssetWriter. Captions from on-device Speech (shared with Transcribe) or a matching .srt/.vtt; without speech access the clip is made without captions and a note says why | TikTok, Instagram Reels, YouTube Shorts (1080×1920, length-limit notes), Square post, Portrait post, Every minute | Written; captions from speech need the app (not the CLI/MCP) |
| E1 | File Checksums | `file-checksums` | CryptoKit MD5 / SHA-1 / SHA-256, streamed in 4 MB chunks; compare with a pasted hash or checksum list (mismatch fails the file); writes `name.ext.sha256` | SHA-256, MD5 SHA-1 and SHA-256, Just show | Written |
| E2 | Split & Join Files | `split-join-files` | FileHandle streaming into `name.ext.001…` plus a `name.ext.sha256` manifest (size, part count, SHA-256); join finds sibling parts, checks count, size and checksum | Email (25 MB), 10 MB, 100 MB, Join parts | Written |
| E3 | Fix File & Photo Dates | `fix-file-dates` | Created/modified dates in place from EXIF date taken (ImageIO), a video's creation date (AVFoundation), the date in the name (`FileNameDate` in FitCore) or a typed date; optional lossless copy with the EXIF date added; Preview only | From date taken or name, From the file name, Messaged photos, Preview only | Written |
| E4 | Organize Files into Folders | `organize-files` | `FileOrganizer` in FitCore: moves into subfolders by kind, date (Year/Month) or extension inside the files' own folder; Finder-style names on clashes, never overwrites, rolls back on failure, leaves subfolders of a dropped folder alone; Preview only | By kind, By year and month, By extension, Preview only | Written |
| E5 | Merge CSV Files | `merge-csv` | `CSV` / `CSVMerge` in FitCore: quotes, line breaks in quotes, BOM, Windows Latin 1, `,` `;` tab detection; columns matched by (similar) header name, union with blanks, optional source-file column | Spreadsheet, With file names, Semicolons, Tab separated | Written |
| V1 | Download Video | `download-video` | yt-dlp (fetched on first use from its GitHub releases, SHA-256 checked against `SHA2-256SUMS`, kept in `~/Library/Application Support/FileCaddy/Components/yt-dlp/`, rechecked weekly; `ManagedComponent`) reads the link with `-J`, using a Deno or Node.js on the Mac for YouTube, else FileCaddy's own Deno fetched and checked the same way (`deno-<arch>-apple-darwin.zip` + its `.sha256sum`); FitCore `VideoDownload` picks MP4 picture (H.264; HEVC/AV1 only for Best and only when this Mac decodes them in hardware) and M4A sound, or one progressive MP4; each stream is downloaded as is (no ffmpeg) and joined with AVMutableComposition + passthrough export; a section is cut afterwards with Trim's code. Results go to Downloads, named after the video's title | Best quality, 1080p, 720p, Audio only (M4A) | Written; goes online, like Web Page to PDF and Web Clipper |
| W1 | Web Clipper | `web-clipper` | Same WebKit loader and inputs as Web Page to PDF (.webloc, .url, .html, typed addresses → Downloads). Mozilla Readability 0.6.0 (Apache-2.0, `Support/ReadabilityScript.swift`) runs in its own JS world on a copy of the loaded page; `WebClip.article(in:)` in FitCore decides article vs whole page. PDF/image render a clean reading page (`WebClip.readerHTML`, page scripts off); Markdown via `HTMLMarkdown` in FitCore with title, byline, source and dates on top. No article → the whole page, with a note | Clean PDF, Markdown, Article as image, Whole page as image, Text only PDF | Written |

## App features that aren't file tools

| Feature | id | How it works | Status |
|---|---|---|---|
| Snip Screen | `snip-screen` | `/usr/sbin/screencapture -i` (region, Space for a window), `-i -w` (window) or `-D n` (the screen under the pointer), with an optional 3, 5 or 10 s wait first. Opens a floating, non-activating editor: arrow, rectangle, highlight, text, pixelate, crop, undo; Copy, Save (PNG or JPG to Settings › Snip's folder, the Desktop by default, named "Snip yyyy-MM-dd at HH.mm.ss"), Save As, drag out, Copy Text (Vision, on-device) and Pin (keeps the window on top). Started from the Tools screen card, ⌃⌥Space search, the Tools menu, the Dock menu, or a global shortcut (Carbon `RegisterEventHotKey`, off until set in Settings › Snip; macOS's ⇧⌘3/4/5/6 are refused). Drawing, pixelating, naming and shortcut rules are in `Sources/FitApp/Snip/SnipModel.swift` and tested in `SnipTests`. Not in `ToolRegistry`, so not in the CLI or AI apps. Needs Screen Recording permission for other apps' windows | Written |

Tools marked `changesOriginals` (Batch Rename, Fix File & Photo Dates, Organize Files) are the only ones that change the user's files in place, and only names, dates or folders, never contents. They run through the normal job runner and return their changes as result text instead of new files; the app shows "Changes the original files" next to Run, and AI apps see them as destructive.

## Engine checks still open (from the plan)

- **ffmpeg**: LGPL dylib without x264/x265 for MKV/WebM/AVI input. Not bundled yet.
- **LAME** for MP3 export. Not bundled yet; MP3 currently fails with a clear message.
- **WebP export on macOS 14**: checked at runtime via `CGImageDestinationCopyTypeIdentifiers`; bundle libwebp if missing.
- **Speech models**: Transcribe uses Apple's on-device recogniser, not WhisperKit (not bundled for launch). If a language's model isn't on the Mac, it explains how to add it (System Settings › Keyboard › Dictation); macOS downloads it, FileCaddy doesn't.
- **PNG lossy compression**: needs a colour quantiser (our own; libimagequant is GPL).
- **HDR video**: the transcoder outputs 8-bit SDR; HDR iPhone clips need a check.
