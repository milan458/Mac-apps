# Tool status

Status as of 30 Nov 2026. **Written** = engine and tests in the repo, **not yet compiled on a Mac**
(the first macOS CI run is the first build). ★ = free-forever tier.

| # | Tool | id | Engine | Presets | Status |
|---|---|---|---|---|---|
| 1 | Compress Video (hero) | `compress-video` | AVAssetReader → AVAssetWriter, VideoToolbox H.264/HEVC, explicit bitrate; fit-under via bitrate search, auto-downscale | Discord 20 MB, Discord 50 MB (Nitro Basic), Email 25 MB, WhatsApp, iMessage, Light, Balanced, Strong, Screen recording | Written |
| 2 | Convert Video | `convert-video` | Passthrough remux or re-encode | Fast (no re-encode), Make compatible (H.264 MP4), HEVC, MOV, Remove audio | Written; MKV/WebM/AVI need bundled ffmpeg |
| 3 | Trim Video & Audio | `trim` | Passthrough export; frame-exact re-encode option; WAV/AIFF sample-exact | Lossless, Remove first 5 s, Remove last 5 s, Frame-exact | Written |
| 4 | Resize & Crop Video | `resize-crop-video` | Shared transcoder (centre crop, scale) | 9:16, 1:1, 16:9, 4:5, 1080p, 720p, 480p | Written |
| 5 | Video to GIF | `video-to-gif` | AVAssetImageGenerator → CGImageDestination GIF; frame cap | Small, Medium, Large, Choppy & tiny, Discord 20 MB | Written |
| 6 | Extract Audio | `extract-audio` | Audio-only passthrough to M4A, else re-encode; WAV/AIFF | M4A, WAV, AIFF | Written |
| 7 | Convert Audio ★ | `convert-audio` | AVAudioFile + AVAudioConverter | M4A 256/128, WAV, AIFF, FLAC, Apple Lossless | Written; **MP3 needs bundled LAME** |
| 8 | Transcribe | `transcribe` | Apple Speech framework, on-device only (`requiresOnDeviceRecognition`); audio decoded to 16 kHz mono and recognised in pieces of up to 60 s cut at the quietest moment; cue layout in FitCore (`Transcript`) | Text and subtitles, Text only, Subtitles, Text with times | Written; needs `NSSpeechRecognitionUsageDescription` (in project.yml), so it runs in the app only, not the CLI |
| 9 | Compress Images ★ | `compress-images` | ImageIO re-encode; fit-under over quality, then scale | Light, Balanced, Strong, Web, Fit under 2 MB, Fit under 500 KB | Written; PNG is lossless-only (no quantiser yet) |
| 10 | Convert Images ★ (+ HEIC to JPG) | `convert-images`, `heic-to-jpg` | ImageIO | JPG, PNG, HEIC, WebP, TIFF | Written; WebP export depends on macOS support (checked at runtime) |
| 11 | Resize Images ★ | `resize-images` | ImageIO decode-time downsampling | Web 1600, Email 1024, Retina 2x, Full HD, Square 1080, Thumbnail | Written |
| 12 | Remove Background | `remove-background` | Vision foreground instance mask (macOS 14) | Transparent PNG, White background, Sticker | Written |
| 13 | Extract Text (OCR) | `extract-text` | Vision text recognition; real PDF text when present | Accurate, Fast, OCR every page | Written |
| 14 | Remove Metadata | `remove-metadata` | Lossless ImageIO metadata copy, verified, re-encode fallback; PDF attributes | Remove everything, Location only | Written |
| 15 | Compress PDF (hero) | `compress-pdf` | PDFKit JPEG/screen image options; scanned pages re-rendered; fit-under search; `previewSizes` for side-by-side | Light, Medium, Strong, Fit under … | Written |
| 16 | Merge PDFs ★ | `merge-pdfs` | PDFKit; images become pages; bookmark per file | — | Written |
| 17 | Split / Extract Pages | `split-pdf` | Ranges, every N, one per page | One file per page, Every 2 pages, First page only | Written |
| 18 | Organize & Delete Pages | `organize-pages` | Order / delete / rotate engine for the coming thumbnail grid | — | Written (engine only; grid UI is app work) |
| 19 | Images to PDF | `images-to-pdf` | CoreGraphics PDF context, JPEG pass-through | Fit to image, A4, Letter, Full quality | Written |
| 20 | PDF to Images | `pdf-to-images` | Display-space renderer (rotation-correct) | JPG 150, PNG 300, Screen 72, HEIC 150 | Written |
| 21 | Sign PDF | `sign-pdf` | Signature image flattened onto one page | — | Written (engine only; draw/type signature UI is app work) |
| 22 | Add / Remove Password | `pdf-password` | PDFKit write options; verified decryption with rebuild fallback | — | Written |
| 23 | Make PDF Searchable | `make-searchable` | Vision OCR + invisible text layer, skips pages with text | — | Written |
| 24 | Batch Rename | `filecaddy rename` | `BatchRename` in FitCore: find/replace, regex, template tokens, case, conflicts, two-phase apply, undo | Date first, Numbered, Web friendly | Written (FitCore, tested on Linux) |

## Engine checks still open (from the plan)

- **ffmpeg**: LGPL dylib without x264/x265 for MKV/WebM/AVI input. Not bundled yet.
- **LAME** for MP3 export. Not bundled yet; MP3 currently fails with a clear message.
- **WebP export on macOS 14**: checked at runtime via `CGImageDestinationCopyTypeIdentifiers`; bundle libwebp if missing.
- **Speech models**: Transcribe uses Apple's on-device recogniser, not WhisperKit (not bundled for launch). If a language's model isn't on the Mac, it explains how to add it (System Settings › Keyboard › Dictation); macOS downloads it, FileCaddy doesn't.
- **PNG lossy compression**: needs a colour quantiser (our own; libimagequant is GPL).
- **HDR video**: the transcoder outputs 8-bit SDR; HDR iPhone clips need a check.
