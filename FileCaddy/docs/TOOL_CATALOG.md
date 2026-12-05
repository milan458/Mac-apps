# Tool catalog

This is the list of tools FileCaddy could add after the current 25. It has 150 entries: the 20 tools already planned for weeks 2 to 4 and 130 new ones. It also picks the 26 that join the launch on 15 December 2026, and suggests an order for the rest at 6 to 7 tools a week.

Sources: the research doc "Ship 24 reliable tools, not 102" (cited as **Research**), the tool list on mactoolbox.app (cited as **Toolbox has it**), `site/content/roadmap.json` and `site/content/tools.json`. Where no source backs a tool, the demand signal says **Guess**.

## Summary

| Category | Existing | Planned wk 2 to 4 | New in catalog | Catalog total | All tools | At launch |
|---|---|---|---|---|---|---|
| Video | 5 | 4 | 13 | 17 | 22 | 10 |
| Audio | 3 | 1 | 11 | 12 | 15 | 5 |
| Images | 7 | 4 | 15 | 19 | 26 | 12 |
| PDF | 9 | 3 | 18 | 21 | 30 | 16 |
| Documents & Ebooks | 0 | 0 | 11 | 11 | 11 | 0 |
| Spreadsheets & Data | 0 | 0 | 12 | 12 | 12 | 1 |
| Subtitles | 0 | 1 | 7 | 8 | 8 | 2 |
| Files & Archives | 1 | 3 | 10 | 13 | 14 | 5 |
| Text & Clipboard | 0 | 1 | 10 | 11 | 11 | 0 |
| Developer | 0 | 3 | 11 | 14 | 14 | 0 |
| Screenshots | 0 | 0 | 8 | 8 | 8 | 0 |
| Mac | 0 | 0 | 4 | 4 | 4 | 0 |
| **Total** | **25** | **20** | **130** | **150** | **175** | **51** |

Notes on the counts:

- Trim Video & Audio is counted once, under Video. Transcribe is counted as existing.
- Some planned tools sit in a different category here than in `roadmap.json`: Translate Subtitles moves from Video to Subtitles, QR Code Maker from Files to Text & Clipboard, and JSON Formatter, Base64 Encode & Decode and UUID Generator from Files to Developer. File Checksums, Zip & Unzip and Watched Folders stay in Files.
- Twelve categories is a lot for a sidebar. If it feels crowded, show Subtitles inside Video and Screenshots inside Images. The catalog keeps them apart so the counts are clear.

## The 101-tool plan (decided 5 December 2026)

FileCaddy goes from 51 to 101 tools in seven weekly batches, finishing the week of 2 February 2027; that release is the "101 tools" relaunch. Toolbox for Mac lists 102. The 50 new tools are weeks 2 to 8 below, with four additions: **Make Clips** (the priority), **Download Video**, **Snip Screen** and **Web Clipper**. To keep the count at 101, UUID Generator, Base64 Encode & Decode and Convert Calendar move after 101, and Optimise Copied Images, Upscale Image, Compress GIF and Find Duplicate Files fill the freed slots.

| Week | Starts | Tools | Running total |
|---|---|---|---|
| 2 | 22 Dec 2026 | Make Clips, Download Video, Burn in Subtitles, Merge Videos, Change Speed, Replace Audio, GIF to Video | 58 |
| 3 | 29 Dec 2026 | Snip Screen, Web Clipper, Zip & Unzip, Watched Folders, Blur Faces, Fix Audio Sync, Loop Video | 65 |
| 4 | 5 Jan 2027 | Translate Subtitles, Extract Subtitles, QR Code Maker, Scan QR & Barcodes, JSON Formatter, Clean Up Audio, Redact Image | 72 |
| 5 | 12 Jan 2027 | Scan Document, Clean Up Scans, Combine Odd & Even Pages, Change PDF Page Size, PDF Booklet & N-up, Batch Print, Optimise Copied Images | 79 |
| 6 | 19 Jan 2027 | Convert Documents, Markdown to PDF, Convert to Markdown, Compress PowerPoint & Word, Convert Pages, Numbers & Keynote, EPUB to PDF, Upscale Image | 86 |
| 7 | 26 Jan 2027 | Convert Spreadsheets, Split CSV, Clean Up CSV, Convert Data Formats, Open Large CSV, Convert Contacts, Compress GIF | 93 |
| 8 | 2 Feb 2027 | Normalise Loudness, Split Audio, Remove Silences, Edit Audio Tags, Ringtone Maker, Text to Speech, Make Audiobook, Find Duplicate Files | 101 |

The new tools:

- **Make Clips**: cut a long video (or a downloaded one) into clips for TikTok, Reels and Shorts: several ranges per video, 9:16, 1:1 or 4:5 with the frame following faces, and captions burned in from on-device transcription.
- **Download Video**: works like Toolbox's. Paste links from YouTube, X, TikTok, Instagram, Vimeo and many other sites, choose Best Quality, 1080p, 720p or audio only, optionally only part of the video; the file lands in Downloads. Uses yt-dlp (public domain), fetched on first use and kept up to date outside the app bundle, because sites change often. With Web Page to PDF and Web Clipper, it is one of the only tools that go online.
- **Snip Screen**: drag to capture part of the screen (or a window), then annotate, blur, copy its text, save or pin it; optional global shortcut.
- **Web Clipper**: a link becomes a clean article (Readability) saved as PDF, Markdown or an image.

Every batch passes the Mac test run (`run_tests.py` on the owner's Mac, one case per tool) before it is released.

## Launch: 51 tools

The launch is the 25 existing tools plus the 26 picks below. Six of the picks are planned tools pulled forward from weeks 2 to 4.

A warning first. The research's headline is "Ship 24 reliable tools, not 102", and it calls 24 tools in 14 days "still aggressive". Adding 26 more in the same window only works because 22 of the 26 are Small and most reuse an engine that already exists (the transcoder, the GIF writer, the PDF overlay code, ImageIO, the fit-under search). None needs a third-party library. If the schedule slips, cut picks rather than ship anything that can fail silently.

| # | Tool | Category | Effort | Why it made the launch |
|---|---|---|---|---|
| 1 | Screen Recording to MP4 | Video | S | Research: the largest HN mention cluster; it is a preset on the Compress Video engine. Pulled from wk 2. |
| 2 | Split Video | Video | S | The "fit under any limit" job for clips that can't be compressed enough; passthrough export, no re-encode. |
| 3 | Rotate & Flip Video | Video | S | Sideways phone video is a daily problem; a transform change, often with no re-encode. |
| 4 | Extract Frames | Video | S | Toolbox has it; reuses the frame grabber from Video to GIF. |
| 5 | Media Info | Video | S | Explains why a file is big or won't upload; read-only, so very low risk. |
| 6 | Compress Audio | Audio | S | Rounds out "fit under any limit" for voice memos and podcasts; reuses the fit-under search. |
| 7 | Merge Audio | Audio | S | Obvious gap next to Trim and Convert; a few lines of AVMutableComposition. |
| 8 | Watermark | Images | S | Research: ship it with Page Numbers as one overlay engine. Pulled from wk 3. |
| 9 | Crop Images | Images | S | The one batch image job missing next to Resize; Preview crops one file at a time. |
| 10 | Rotate & Flip Images | Images | S | Toolbox has it; mostly a lossless orientation tag change. |
| 11 | Combine Images | Images | S | Common for before and after shots and bug reports; Core Graphics only. |
| 12 | Images to GIF | Images | S | Reuses the Video to GIF writer and its size cap. |
| 13 | Redact PDF | PDF | M | Research: in the v1.1 list, with true removal; Toolbox leads with it. Pulled from wk 2. |
| 14 | Fill & Flatten Forms | PDF | M | Research: Preview gives "a false sense that they are successfully filling forms". Pulled from wk 2. |
| 15 | Add Page Numbers | PDF | S | Research: pairs with Watermark as an overlay; standard web PDF verb. Pulled from wk 2. |
| 16 | Crop PDF | PDF | S | Toolbox has it; sets the crop box with PDFKit. |
| 17 | Grayscale PDF | PDF | S | Makes PDFs smaller and cheaper to print, so it supports the size story. |
| 18 | Web Page to PDF | PDF | S | Toolbox has it; one WebKit call. |
| 19 | Extract Images from PDF | PDF | M | Fills the gap PDF to Images leaves: the original embedded photos, not page renders. |
| 20 | Convert Subtitles | Subtitles | S | Pairs with Transcribe's SRT and VTT output; the writers already exist in FitCore. |
| 21 | Shift Subtitle Timing | Subtitles | S | Classic subtitle chore; uses FitCore's TimeCode. |
| 22 | File Checksums | Files & Archives | S | Tiny with CryptoKit; trust signal for a privacy-minded app. Pulled from wk 4. |
| 23 | Split & Join Files | Files & Archives | S | The purest "fit any file under any limit" tool: any file, any size cap. |
| 24 | Fix File & Photo Dates | Files & Archives | M | Research: dates from EXIF already drive Batch Rename and HEIC to JPG; scanned and messaged photos lose them. |
| 25 | Organize Files into Folders | Files & Archives | S | Toolbox has Organize Downloads; pairs with Batch Rename. |
| 26 | Merge CSV Files | Spreadsheets & Data | S | Opens the data category with a common chore; plain Swift, no dependency. |

**Slip order.** If launch is at risk, move these to week 2 in this order: Extract Images from PDF, Fill & Flatten Forms, Fix File & Photo Dates, Merge CSV Files, Combine Images, Redact PDF. Each one moved takes a Small tool's slot in week 2, so the weekly cadence still holds.

## The catalog

Effort: **S** is about a day with Apple frameworks and existing engines. **M** is a few days, or new UI. **L** is a week or more, a bundled library or model, or hard output quality. Status: **Launch**, **Planned wk N** (from `roadmap.json`), or **Later (wk N)** with the week suggested below.

### Video

| # | Tool | What it does | Built with | Effort | Demand signal | Status |
|---|---|---|---|---|---|---|
| 1 | Screen Recording to MP4 | Turns big screen recordings into small MP4s in one drop. | AVFoundation, VideoToolbox (Compress Video engine) | S | Research: "highest HN mention cluster" | Launch (from wk 2) |
| 2 | Burn in Subtitles | Bakes an SRT or VTT file into the picture so captions show in every player. | AVFoundation, Core Animation text layers | M | Research: v1.1 #2, pairs with Transcribe | Planned wk 2 |
| 3 | Merge Videos | Joins clips into one video, even when their sizes and frame rates differ. | AVFoundation (AVMutableComposition) | M | Research: no demand found, costly edge cases | Planned wk 2 |
| 4 | Change Speed | Speeds up or slows down a video or audio file, keeping voices natural. | AVFoundation (scaleTimeRange), AVAudioUnitTimePitch | S | Research: no demand found; Toolbox has it | Planned wk 2 |
| 5 | Split Video | Cuts a long video into parts by length or by size, such as 25 MB pieces. | AVFoundation passthrough export | S | Fits "fit under any limit"; Guess on volume | Launch |
| 6 | Rotate & Flip Video | Fixes sideways or mirrored videos in batch, without re-encoding when possible. | AVFoundation (track transform), VideoToolbox fallback | S | Toolbox has Crop & Rotate Video; QuickTime rotates one file at a time | Launch |
| 7 | Extract Frames | Saves stills from a video or GIF every N seconds, at chosen times, or as a contact sheet. | AVAssetImageGenerator, ImageIO | S | Toolbox has it | Launch |
| 8 | Media Info | Shows codec, resolution, frame rate, bitrate, HDR, audio and EXIF details for any media file. | AVFoundation, ImageIO | S | Toolbox has it | Launch |
| 9 | Replace Audio | Swaps or removes a video's soundtrack, or lays music under it. | AVMutableComposition, AVAudioMix | S | Toolbox has it | Later (wk 2) |
| 10 | Fix Audio Sync | Shifts the audio earlier or later when it drifts from the picture. | AVMutableComposition (passthrough) | S | Guess: common with screen and game recordings | Later (wk 2) |
| 11 | Loop Video | Repeats a clip a set number of times, with a back-and-forth option once Reverse Video ships. | AVMutableComposition | S | Guess: short social clips | Later (wk 2) |
| 12 | GIF to Video | Turns GIFs and animated WebP into MP4s that are a fraction of the size. | ImageIO, AVAssetWriter, VideoToolbox | S | Size story: MP4 beats GIF on every upload limit | Later (wk 2) |
| 13 | Photos to Video | Turns a set of photos into a slideshow MP4 with a set time per photo and optional music. | AVAssetWriter, Core Image transitions | M | Guess | Later (wk 15) |
| 14 | Reverse Video | Plays a clip backwards, with or without sound. | AVAssetReader and AVAssetWriter, temporary frame cache | M | Guess | Later (wk 15) |
| 15 | Fade In & Out | Adds fades to the start and end of a video's picture and sound. | AVVideoComposition, AVAudioMix | S | Guess | Later (wk 15) |
| 16 | Stabilise Video | Smooths out shaky handheld footage. | Vision (image registration), Core Image | L | Guess; iMovie already does this for free | Later (wk 19) |
| 17 | Blur Faces in Video | Tracks and blurs faces through a video before you share it. | Vision face tracking, Core Image | L | Extends Blur Faces; Research: privacy is table stakes | Later (wk 20) |

Folded in, not separate tools: Mute Video (Research: "mute is a toggle, not a tool", already in Compress and Convert), Watermark Video (an extension of Watermark), Change Frame Rate (an option in Convert Video), blurred-background fill for vertical video (an option in Resize & Crop Video).

### Audio

| # | Tool | What it does | Built with | Effort | Demand signal | Status |
|---|---|---|---|---|---|---|
| 18 | Clean Up Audio | Reduces background noise and hum in voice recordings and videos. | AVAudioEngine with Apple's sound isolation unit where available, or bundled RNNoise (BSD) | M | Research: Later list; Toolbox has it | Planned wk 3 |
| 19 | Compress Audio | Shrinks voice memos and podcasts, or fits them under a size such as 10 MB. | AVAudioConverter (AAC), FitUnderSearch | S | Fits "fit under any limit" | Launch |
| 20 | Merge Audio | Joins audio files into one, in the order you drag them. | AVMutableComposition, AVAudioFile | S | Guess: obvious gap next to Trim | Launch |
| 21 | Split Audio | Cuts a long recording into parts by length, by size or at silences. | AVFoundation, Accelerate (silence detection) | S | Guess | Later (wk 8) |
| 22 | Normalise Loudness | Makes files equally loud, with presets for podcasts and streaming services. | AVAudioFile, Accelerate (our own loudness meter) | M | Guess: podcasters | Later (wk 8) |
| 23 | Remove Silences | Cuts long pauses out of recordings and talking-head videos. | AVFoundation, Accelerate | M | Guess: creators | Later (wk 8) |
| 24 | Edit Audio Tags | Edits title, artist, album and cover art for many MP3 and M4A files at once. | AVFoundation for M4A; ID3 writer of our own or ID3TagEditor (MIT) | M | Guess | Later (wk 8) |
| 25 | Text to Speech | Reads a text, Word or PDF file aloud into an audio file. | AVSpeechSynthesizer (write to buffer), PDFKit | S | Toolbox has it | Later (wk 8) |
| 26 | Ringtone Maker | Makes an iPhone ringtone from any song or clip. | AVFoundation (M4R export) | S | Guess | Later (wk 8) |
| 27 | Make Audiobook | Joins MP3s into one M4B audiobook with chapters. | AVFoundation; chapter atoms need our own MP4 writing step | M | Guess | Later (wk 8) |
| 28 | Audiogram Video | Turns an audio clip into a video with a moving waveform and a title, for social posts. | AVAssetWriter, Core Animation, Accelerate | M | Guess: podcasters | Later (wk 15) |
| 29 | Remove Vocals | Splits a song into vocals and backing track. | Bundled stem-separation model via Core ML (licence to check) | L | Guess: vocal remover websites are popular | Later (wk 19) |

### Images

| # | Tool | What it does | Built with | Effort | Demand signal | Status |
|---|---|---|---|---|---|---|
| 30 | Watermark | Adds a text or logo watermark to images and PDFs in batch. | Core Graphics, PDFKit (shared overlay engine with Add Page Numbers) | S | Research: "ship with Page Numbers as overlays" | Launch (from wk 3) |
| 31 | Optimise Copied Images | Shrinks images on the clipboard as you copy them, if you turn it on. | NSPasteboard, Compress Images engine | S | Research: Clop's clipboard optimisation earns loyalty | Planned wk 3 |
| 32 | Blur Faces | Finds faces in photos and blurs or pixelates them before you share. | Vision, Core Image | S | Research: Later list; Toolbox has it | Planned wk 3 |
| 33 | Upscale Image | Enlarges small images with less blur. | Core Image baseline; bundled super-resolution model (e.g. Real-ESRGAN, BSD) for good results | M | Research: Later list | Planned wk 3 |
| 34 | Crop Images | Crops many images to a ratio or size, trims empty borders, or pads them to square. | Core Graphics, Vision (saliency for smart crop) | S | Research: batch image jobs praised (Squash, Picmal) | Launch |
| 35 | Rotate & Flip Images | Rotates or flips many images and fixes photos that show sideways. | ImageIO (orientation tag, lossless where possible) | S | Toolbox has it | Launch |
| 36 | Combine Images | Stitches images side by side, top to bottom or in a grid. | Core Graphics, ImageIO | S | Guess: before and after shots, bug reports | Launch |
| 37 | Images to GIF | Turns a set of images into an animated GIF. | ImageIO (Video to GIF writer) | S | Guess; near-zero cost | Launch |
| 38 | Redact Image | Blacks out or pixelates areas, or every email and phone number it can read. | Vision text recognition, NSDataDetector, Core Image | M | Toolbox has it | Later (wk 3) |
| 39 | Compress GIF | Shrinks animated GIFs, or fits them under a limit such as a chat app's emoji size. | ImageIO, our own palette and frame-drop logic | M | Research: Compresto handles GIF | Later (wk 10) |
| 40 | Split Image | Cuts an image into a grid of tiles, for an Instagram grid or printing large. | Core Graphics | S | Guess | Later (wk 10) |
| 41 | Passport Photo | Makes a passport or ID photo at the right size with a plain background. | Vision face landmarks, Remove Background engine | M | Guess | Later (wk 10) |
| 42 | Print Photo Sheet | Lays out several photos on one A4 or Letter page to print. | Core Graphics, PDFKit | S | Guess; pairs with Passport Photo | Later (wk 10) |
| 43 | Auto Enhance Photos | Applies Apple's automatic colour and exposure fixes to a batch of photos. | Core Image (auto adjustment filters) | S | Guess | Later (wk 10) |
| 44 | Live Photo to Video | Turns Live Photos into short videos or GIFs. | AVFoundation, ImageIO | S | Guess | Later (wk 10) |
| 45 | Compare Images | Shows two images side by side and highlights what changed. | Core Image (difference blend) | S | Guess: designers and QA | Later (wk 10) |
| 46 | Find Similar Photos | Finds near-duplicate photos and bursts so you can keep the best one. | Vision feature prints | M | Guess: paid apps sell this job | Later (wk 17) |
| 47 | Extract Colour Palette | Pulls the main colours out of an image as hex codes. | Core Image | S | Guess | Later (wk 18) |
| 48 | Remove Object | Erases an unwanted object or person from a photo. | Bundled inpainting model via Core ML (licence to check) | L | Guess; Photos has Clean Up, but only on Apple Intelligence Macs | Later (wk 19) |

Folded in: format pairs such as JPG to PNG or WebP to JPG stay inside Convert Images as search aliases, the way HEIC to JPG works now. SVG and RAW input belong in Convert Images too.

### PDF

| # | Tool | What it does | Built with | Effort | Demand signal | Status |
|---|---|---|---|---|---|---|
| 49 | Redact PDF | Removes text and areas for good, not just covering them with a box. | PDFKit, Core Graphics (rasterise redacted pages), Vision to rebuild the text layer | M | Research: v1.1 list; Toolbox leads with it | Launch (from wk 2) |
| 50 | Fill & Flatten Forms | Fills a PDF form and flattens it so the answers can't shift or be edited. | PDFKit (form widgets, render to flatten) | M | Research: Preview form failures | Launch (from wk 2) |
| 51 | Add Page Numbers | Numbers the pages of one PDF or a folder of them, with Bates numbering as an option. | PDFKit, Core Graphics overlay | S | Research: ship with Watermark | Launch (from wk 2) |
| 52 | Crop PDF | Trims margins or crops every page to a chosen area. | PDFKit (crop box) | S | Toolbox has it | Launch |
| 53 | Grayscale PDF | Turns a colour PDF black and white for printing, often making it smaller. | Core Graphics (re-render in a grey colour space) | S | Guess; supports the size story | Launch |
| 54 | Web Page to PDF | Saves a web page or HTML file as a PDF, as one long page or split into pages. | WebKit (createPDF); loads only the page you give it | S | Toolbox has it | Launch |
| 55 | Extract Images from PDF | Saves the original images inside a PDF at full quality. | Core Graphics PDF scanner, ImageIO | M | Guess; fills the gap PDF to Images leaves | Launch |
| 56 | Scan Document | Scans paper with your iPhone camera, or from photos, into a straight, clean PDF. | Continuity Camera, Vision rectangle detection, Core Image | M | Toolbox has it | Later (wk 5) |
| 57 | Clean Up Scans | Straightens pages, whitens backgrounds and drops blank pages in scanned PDFs. | Vision, Core Image, PDFKit | M | Guess | Later (wk 5) |
| 58 | Combine Odd & Even Pages | Merges separately scanned fronts and backs into one PDF in the right order. | PDFKit | S | Guess: single-sided document feeders | Later (wk 5) |
| 59 | Change PDF Page Size | Resizes pages to A4, Letter or a custom size, scaling the content to fit. | PDFKit, Core Graphics | S | Guess | Later (wk 5) |
| 60 | PDF Booklet & N-up | Puts 2 or 4 pages on each sheet, or orders pages to print as a folded booklet. | Core Graphics | S | Guess | Later (wk 5) |
| 61 | PDF to Word | Turns a PDF into an editable Word document with paragraphs, headings and images. | PDFKit text runs, Vision document recognition on macOS 26, our own DOCX writer | L | Research: "pdf to word" 5.0M searches, but "on-device fidelity is hard" | Later (wk 9) |
| 62 | Export PDF Highlights | Saves highlights and notes from PDFs as Markdown or text. | PDFKit annotations | S | Guess: students and researchers | Later (wk 9) |
| 63 | Repair PDF | Rebuilds a damaged PDF, as far as Apple's PDF reader can still open it. | PDFKit, Core Graphics | S | Guess; honest limit: can't fix what PDFKit can't read | Later (wk 9) |
| 64 | Edit PDF Bookmarks | Adds, renames and reorders bookmarks, or builds them from headings. | PDFKit (PDFOutline) | M | Guess | Later (wk 9) |
| 65 | Compare PDFs | Shows what changed between two versions of a PDF. | PDFKit text extraction, our own diff | M | Guess: contracts | Later (wk 9) |
| 66 | PDF to PDF/A | Saves an archival PDF/A copy for courts and government portals. | Core Graphics, our own XMP and font checks; an outside validator for testing only | L | Guess: some portals require it | Later (wk 20) |
| 67 | PDF Tables to Excel | Pulls tables out of PDFs into Excel or CSV. | Vision document recognition (macOS 26), XLSX writer from Convert Spreadsheets; weaker on macOS 14 and 15 | L | Guess: a standard web PDF tool | Later (wk 20) |
| 68 | Make PDF Fillable | Finds the blanks in a flat form and turns them into fillable fields. | Vision (line and box detection), PDFKit widgets | L | Toolbox's latest headline feature | Later (wk 20) |
| 69 | Digitally Sign PDF | Signs a PDF with a certificate so later changes are detectable. | Security framework (keychain identities, CMS), our own incremental PDF writer | L | Guess: business and EU users | Later (wk 20) |

Folded in: Split PDF by Size (an option in Split / Extract Pages, and worth adding soon because it fits the size story), Rotate and Delete Pages (Organize Pages), Edit PDF Metadata (Remove Metadata), Stamps such as "Paid" (Watermark), Bates numbering (Add Page Numbers).

### Documents & Ebooks

| # | Tool | What it does | Built with | Effort | Demand signal | Status |
|---|---|---|---|---|---|---|
| 70 | Convert Documents | Converts between Word, RTF, OpenDocument, HTML and plain text. | AppKit (NSAttributedString document types) | S | Research: general converters draw 23 to 32M visits a month | Later (wk 6) |
| 71 | Markdown to PDF | Turns Markdown files into clean PDFs or Word files. | swift-markdown (Apache 2.0, bundled), WebKit | M | Toolbox has it | Later (wk 6) |
| 72 | Convert to Markdown | Turns Word files, PDFs and web pages into Markdown for notes or AI chats. | PDFKit, NSAttributedString, our own Markdown writer | M | Research: people shrink PDFs to fit AI uploads; Markdown is a smaller route | Later (wk 6) |
| 73 | Compress PowerPoint & Word | Shrinks big PPTX, DOCX and XLSX files by recompressing the images inside. | ZIP code shared with Zip & Unzip, ImageIO | M | Fits "fit under any limit": decks too big to email | Later (wk 6) |
| 74 | Convert Pages, Numbers & Keynote | Exports iWork files in batch to Word, Excel, PowerPoint or PDF. | Apple Events to Pages, Numbers and Keynote (must be installed; asks for Automation permission) | M | Guess: iWork files sent to Windows users | Later (wk 6) |
| 75 | EPUB to PDF | Turns an EPUB ebook into a PDF for printing or annotating. | ZIP reader, WebKit paged PDF | M | Guess | Later (wk 6) |
| 76 | Email to PDF | Saves .eml email files as PDFs, with attachments listed. | Our own MIME parser, WebKit; Outlook .msg would need more work | M | Guess: records and legal | Later (wk 9) |
| 77 | Make EPUB | Makes an EPUB ebook from Word, Markdown or text files, with a cover. | Our own EPUB writer (ZIP and XHTML), swift-markdown | M | Guess: self-publishers | Later (wk 18) |
| 78 | Translate Documents | Translates Word, text, Markdown and PDF files on your Mac, keeping the layout where it can. | Translation framework (macOS 15+) | M | Toolbox has Translate | Later (wk 19) |
| 79 | Summarise Document | Writes a short summary of a long document on your Mac. | Foundation Models (macOS 26, Apple Intelligence Macs only) | M | Toolbox has Summarize | Later (wk 19) |
| 80 | Office to PDF | Turns Word, Excel and PowerPoint files into PDFs. | NSAttributedString for simple Word files; Quick Look rendering for Excel and PowerPoint, fidelity varies | L | Research: on the Later list | Later (wk 20) |

### Spreadsheets & Data

| # | Tool | What it does | Built with | Effort | Demand signal | Status |
|---|---|---|---|---|---|---|
| 81 | Merge CSV Files | Combines many CSV files into one, lining up columns by header. | Swift (our own streaming CSV parser) | S | Guess: common office chore | Launch |
| 82 | Convert Spreadsheets | Converts between CSV, TSV and Excel files, with an encoding Excel opens correctly. | Our own CSV parser and XLSX writer; CoreXLSX (Apache 2.0) for reading | M | Research: general converter demand | Later (wk 7) |
| 83 | Split CSV | Splits a big CSV into files by row count or size, with the header in each. | Swift streaming | S | Fits "fit under any limit": import caps | Later (wk 7) |
| 84 | Clean Up CSV | Trims spaces, removes duplicate rows, fixes delimiters and dates, and saves as UTF-8. | Swift | M | Guess | Later (wk 7) |
| 85 | Convert Data Formats | Converts between JSON, CSV, YAML, XML and property lists. | Foundation (JSON, plist, XML), Yams (MIT) for YAML | S | Toolbox has CSV to JSON | Later (wk 7) |
| 86 | Open Large CSV | Opens and searches CSV files too big for Numbers or Excel. | Memory-mapped reading, AppKit table view | M | Guess | Later (wk 7) |
| 87 | Convert Contacts | Converts contacts between vCard and CSV, and splits or merges vCard files. | Contacts framework (vCard serialisation) | S | Guess: people switching phones | Later (wk 7) |
| 88 | Convert Calendar | Converts calendar files between ICS and CSV, and merges ICS files. | Our own ICS parser | S | Guess | Later (wk 7) |
| 89 | SQLite to CSV | Exports tables from a SQLite database to CSV or JSON. | libsqlite3 (part of macOS) | S | Guess: developers | Later (wk 16) |
| 90 | Chart from CSV | Makes a bar, line or pie chart image from a CSV. | Swift Charts, ImageRenderer | S | Guess | Later (wk 18) |
| 91 | Mask Personal Data | Hides emails, phone numbers and names in CSV and text files before sharing. | NSDataDetector, NaturalLanguage (name tagging) | M | Guess; fits the privacy theme | Later (wk 18) |
| 92 | Convert GPS Files | Converts GPX, KML and CSV tracks, and merges or splits them. | Our own XML parsing, MapKit preview | S | Guess: hikers and cyclists | Later (wk 18) |

### Subtitles

| # | Tool | What it does | Built with | Effort | Demand signal | Status |
|---|---|---|---|---|---|---|
| 93 | Convert Subtitles | Converts between SRT, VTT, ASS, SBV and plain text. | Our own parsers (SRT and VTT writers already in FitCore) | S | Pairs with Transcribe (Research: named purchase reason) | Launch |
| 94 | Shift Subtitle Timing | Moves subtitles earlier or later, or fixes drift between 23.976 and 25 fps. | FitCore TimeCode | S | Guess: classic subtitle chore | Launch |
| 95 | Translate Subtitles | Translates SRT and VTT files on your Mac, keeping the timings. | Translation framework (macOS 15+) | M | Research: Later list | Planned wk 4 |
| 96 | Extract Subtitles | Saves the subtitle tracks inside MP4, MOV and MKV files as SRT. | AVFoundation for MP4 and MOV; bundled LGPL ffmpeg (already planned) for MKV | M | Guess | Later (wk 4) |
| 97 | Add Subtitle Track | Adds subtitles as a track viewers can turn on and off, without burning them in. | AVAssetWriter text tracks; MKV output needs ffmpeg | M | Pairs with Burn in Subtitles | Later (wk 15) |
| 98 | Merge Subtitles | Combines two subtitle files, such as two languages shown together. | Our own code | S | Guess: language learners | Later (wk 15) |
| 99 | Clean Up Subtitles | Removes tags like [music], fixes line lengths and repairs text encoding. | Our own code | S | Guess | Later (wk 15) |
| 100 | Auto Sync Subtitles | Lines up a subtitle file with the speech in a video automatically. | Word timings from the Transcribe engine (WhisperKit) | L | Guess | Later (wk 19) |

### Files & Archives

| # | Tool | What it does | Built with | Effort | Demand signal | Status |
|---|---|---|---|---|---|---|
| 101 | Zip & Unzip | Zips with a password, splits archives into parts, and opens 7z and RAR files. | libarchive (BSD, bundled); RAR support to check | M | Research: only worth it "with password zip and 7z/RAR extraction" | Planned wk 3 |
| 102 | Watched Folders | Runs a chosen tool on files dropped into a folder, automatically. | FSEvents, shared job pipeline | M | Research: Compresto folder monitoring praised | Planned wk 3 |
| 103 | File Checksums | Checks a file against an MD5, SHA-1 or SHA-256 hash, or hashes text. | CryptoKit | S | Research: off the main thesis but tiny | Launch (from wk 4) |
| 104 | Split & Join Files | Splits any file into parts under a size you pick, and joins them back. | Foundation (FileHandle) | S | Fits "fit under any limit" for files nothing can shrink | Launch |
| 105 | Fix File & Photo Dates | Sets file dates and photo taken dates from EXIF, the file name, or a time shift. | ImageIO (lossless metadata write), FileManager | M | Research: EXIF dates already used by Batch Rename and HEIC to JPG | Launch |
| 106 | Organize Files into Folders | Sorts files into folders by date taken, type or extension, or flattens nested folders. | Foundation, ImageIO | S | Toolbox has Organize Downloads | Launch |
| 107 | Batch Print | Prints many PDFs, images and documents in one go with the same settings. | AppKit printing, PDFKit | S | Guess: Finder's Print opens each file's app first | Later (wk 5) |
| 108 | Find Duplicate Files | Finds identical files by content and moves the extras to the Trash. | CryptoKit, Foundation | M | Research: cut from priority, "Raycast and Toolbox already own" it | Later (wk 12) |
| 109 | Compare Folders | Shows which files differ, are missing or are newer between two folders. | Foundation, CryptoKit | M | Guess: backup checks | Later (wk 12) |
| 110 | List Folder Contents | Saves a list of a folder's files with sizes and dates as text, CSV or PDF. | Foundation | S | Guess: Finder has no simple way | Later (wk 12) |
| 111 | Fix File Extensions | Adds or corrects missing extensions by reading what each file really is. | UniformTypeIdentifiers, our own signature checks | S | Guess | Later (wk 12) |
| 112 | Clean Up for Windows & USB | Removes .DS_Store and ._ files before you copy to a USB stick or share with Windows users. | Foundation | S | Guess | Later (wk 12) |
| 113 | Make Disk Image | Makes a DMG from a folder, optionally encrypted, or converts between ISO and DMG. | hdiutil (part of macOS) | S | Guess: developers | Later (wk 12) |

### Text & Clipboard

| # | Tool | What it does | Built with | Effort | Demand signal | Status |
|---|---|---|---|---|---|---|
| 114 | QR Code Maker | Makes QR codes for links, Wi-Fi and contacts as PNG or SVG. | Core Image (QR generator) | S | Research: "No evidence found; off the file-tool thesis" | Planned wk 4 |
| 115 | Scan QR & Barcodes | Reads QR codes and barcodes from images, PDFs or the screen. | Vision barcode detection | S | Toolbox's QR tool reads codes | Later (wk 4) |
| 116 | Copy Text from Screen | Copies the text from any area of the screen you select. | ScreenCaptureKit (asks for Screen Recording), Vision | S | Toolbox has Capture Text | Later (wk 11) |
| 117 | Word Counter | Counts words, characters and reading time in text, Word and PDF files. | NaturalLanguage, PDFKit, AppKit | S | Toolbox has it | Later (wk 11) |
| 118 | Clean Up Text | Changes case, removes extra spaces and line breaks, and sorts or dedupes lines. | Foundation | S | Toolbox has Case Converter | Later (wk 11) |
| 119 | Convert Text Encoding | Converts text files to UTF-8 and fixes line endings, so garbled characters show properly. | Foundation string encodings | S | Guess | Later (wk 11) |
| 120 | Find & Replace in Files | Finds and replaces text across many files at once, with a preview and undo. | Foundation, NSRegularExpression (Batch Rename preview pattern) | M | Guess | Later (wk 11) |
| 121 | Compare Text | Shows the differences between two texts or files, line by line. | Swift CollectionDifference | S | Toolbox has Diff Checker | Later (wk 11) |
| 122 | Save Clipboard as File | Saves whatever you copied, text or image, straight to a file. | NSPasteboard | S | Guess: Finder can't paste a copied image as a file | Later (wk 11) |
| 123 | Clean Up Links | Strips tracking codes from links before you share them. | Foundation (URLComponents) | S | Toolbox has Clean Links | Later (wk 16) |
| 124 | Extract Emails & Links | Pulls every email address, link, phone number and date out of files. | NSDataDetector, PDFKit | S | Guess | Later (wk 18) |

### Developer

| # | Tool | What it does | Built with | Effort | Demand signal | Status |
|---|---|---|---|---|---|---|
| 125 | JSON Formatter | Formats, minifies and checks JSON files. | Foundation | S | Research: belongs in a "developer pack" | Planned wk 4 |
| 126 | Base64 Encode & Decode | Encodes and decodes files and text. | Foundation | S | Toolbox has it | Planned wk 4 |
| 127 | UUID Generator | Generates UUIDs in bulk. | Foundation | S | Toolbox has it | Planned wk 4 |
| 128 | JWT Decoder | Shows the header and claims inside a JSON Web Token. | Foundation, CryptoKit | S | Toolbox has it | Later (wk 14) |
| 129 | Timestamp Converter | Converts Unix timestamps and ISO dates between formats and time zones. | Foundation | S | Toolbox has it | Later (wk 14) |
| 130 | URL Encode & Decode | Encodes and decodes URLs and HTML entities. | Foundation | S | Guess | Later (wk 14) |
| 131 | Regex Tester | Tests a regular expression against text and shows the matches live. | NSRegularExpression | S | Toolbox has it | Later (wk 14) |
| 132 | App Icon Maker | Makes every icon size for macOS, iOS and the web from one image, including .icns and .ico. | ImageIO, Core Graphics | S | Guess: Mac developers | Later (wk 14) |
| 133 | Colour Picker & Converter | Picks a colour from anywhere on screen and converts between hex, RGB, HSL and Display P3. | NSColorSampler, AppKit | S | Toolbox has Color Picker | Later (wk 14) |
| 134 | Optimise SVG | Removes editor leftovers from SVG files to make them smaller. | XMLDocument cleanup of our own, or svgo (MIT) via JavaScriptCore | M | Size story for web assets | Later (wk 16) |
| 135 | Format & Minify Code | Formats or minifies HTML, CSS and JavaScript files. | JavaScriptCore with bundled Prettier and Terser (MIT) | M | Guess | Later (wk 16) |
| 136 | Unicode Inspector | Shows each character's name and code point, and finds hidden characters. | Foundation (Unicode scalar properties) | S | Toolbox has it | Later (wk 16) |
| 137 | Hex Viewer | Shows the raw bytes of any file. | AppKit, memory-mapped Data | S | Guess | Later (wk 16) |
| 138 | Check App Signature | Shows who signed an app and whether Apple notarised it. | Security framework (static code checks), spctl | S | Safe half of Toolbox's Fix "App Is Damaged" | Later (wk 16) |

### Screenshots

| # | Tool | What it does | Built with | Effort | Demand signal | Status |
|---|---|---|---|---|---|---|
| 139 | Beautify Screenshot | Puts a screenshot on a background with padding, rounded corners and a shadow. | Core Graphics, Core Image | S | Toolbox showcases it | Later (wk 13) |
| 140 | Screenshot Settings | Changes where screenshots go, their format, name and window shadow, without Terminal. | `defaults` for com.apple.screencapture | S | Guess: format and shadow need Terminal today | Later (wk 13) |
| 141 | Tidy Screenshots | Moves old screenshots into dated folders and renames them by the text inside. | Foundation, Vision text recognition | M | Guess: desktop clutter | Later (wk 13) |
| 142 | Code Screenshot | Turns code into a highlighted image for posts and slides. | Highlightr or highlight.js (BSD) via JavaScriptCore, Core Graphics | M | Guess | Later (wk 13) |
| 143 | Annotate Screenshot | Adds arrows, boxes, numbered steps and text to a screenshot. | AppKit drawing | M | Toolbox has it; Markup covers the basics | Later (wk 13) |
| 144 | Device Frames | Places screenshots inside Mac, iPhone and iPad frames. | Core Graphics; frames drawn by us, since Apple's marketing frames have usage terms | M | Guess: app developers | Later (wk 13) |
| 145 | Record Screen | Records the screen, a window or an area straight to a small MP4 or GIF under a size limit. | ScreenCaptureKit, AVAssetWriter | M | Toolbox has it; macOS has Command Shift 5 but no size targets | Later (wk 17) |
| 146 | Scrolling Screenshot | Captures a whole scrolling window as one tall image. | ScreenCaptureKit, Accessibility scrolling, Vision to stitch | L | Guess: a CleanShot feature | Later (wk 17) |

### Mac

| # | Tool | What it does | Built with | Effort | Demand signal | Status |
|---|---|---|---|---|---|---|
| 147 | Find Large Files | Finds the biggest files and folders on a disk, plus known space hogs like old iPhone backups. | Foundation (fast directory walk); Full Disk Access for some folders | M | Toolbox has Storage Explorer | Later (wk 17) |
| 148 | Clean Up Downloads | Finds old installers, duplicates and big files in Downloads and moves them to the Trash. | Foundation | S | Toolbox has Organize Downloads | Later (wk 17) |
| 149 | Clean Up Developer Caches | Moves Xcode DerivedData, old simulators and package caches to the Trash. | Foundation, xcrun simctl | S | Guess: developers | Later (wk 17) |
| 150 | Disk Speed Test | Measures the read and write speed of a disk or USB drive. | Foundation (uncached file reads and writes) | S | Toolbox has it | Later (wk 17) |

## Suggested weekly order after launch

124 tools remain after launch: 14 planned and 110 new. At 6 to 7 a week that is weeks 2 to 20, ending the week of 27 April 2027. Weeks 2 to 4 keep their planned tools and fill the slots freed by the launch picks.

Large tools land from week 9 onward and need work started several weeks before their week. If one isn't ready, ship a Small tool from a later week in its place, so the cadence holds without shipping something half done.

| Week | Starts | Theme | Tools |
|---|---|---|---|
| 2 | 22 Dec 2026 | Video editing | Burn in Subtitles, Merge Videos, Change Speed, Replace Audio, Fix Audio Sync, Loop Video, GIF to Video |
| 3 | 29 Dec 2026 | Privacy and automation | Zip & Unzip, Watched Folders, Optimise Copied Images, Blur Faces, Clean Up Audio, Upscale Image, Redact Image |
| 4 | 5 Jan 2027 | Subtitles and quick developer tools | Translate Subtitles, Extract Subtitles, QR Code Maker, Scan QR & Barcodes, JSON Formatter, Base64 Encode & Decode, UUID Generator |
| 5 | 12 Jan 2027 | Scans and printing | Scan Document, Clean Up Scans, Combine Odd & Even Pages, Change PDF Page Size, PDF Booklet & N-up, Batch Print |
| 6 | 19 Jan 2027 | Documents | Convert Documents, Markdown to PDF, Convert to Markdown, Compress PowerPoint & Word, Convert Pages, Numbers & Keynote, EPUB to PDF |
| 7 | 26 Jan 2027 | Spreadsheets and data | Convert Spreadsheets, Split CSV, Clean Up CSV, Convert Data Formats, Open Large CSV, Convert Contacts, Convert Calendar |
| 8 | 2 Feb 2027 | Audio | Normalise Loudness, Split Audio, Remove Silences, Edit Audio Tags, Ringtone Maker, Text to Speech, Make Audiobook |
| 9 | 9 Feb 2027 | PDF to Word | PDF to Word, Export PDF Highlights, Repair PDF, Edit PDF Bookmarks, Compare PDFs, Email to PDF |
| 10 | 16 Feb 2027 | Photos | Compress GIF, Split Image, Passport Photo, Print Photo Sheet, Auto Enhance Photos, Live Photo to Video, Compare Images |
| 11 | 23 Feb 2027 | Text and clipboard | Copy Text from Screen, Word Counter, Clean Up Text, Convert Text Encoding, Find & Replace in Files, Compare Text, Save Clipboard as File |
| 12 | 2 Mar 2027 | Files | Find Duplicate Files, Compare Folders, List Folder Contents, Fix File Extensions, Clean Up for Windows & USB, Make Disk Image |
| 13 | 9 Mar 2027 | Screenshots | Beautify Screenshot, Screenshot Settings, Tidy Screenshots, Code Screenshot, Annotate Screenshot, Device Frames |
| 14 | 16 Mar 2027 | Developer | JWT Decoder, Timestamp Converter, URL Encode & Decode, Regex Tester, App Icon Maker, Colour Picker & Converter |
| 15 | 23 Mar 2027 | Video and subtitles, part 2 | Photos to Video, Reverse Video, Fade In & Out, Audiogram Video, Add Subtitle Track, Merge Subtitles, Clean Up Subtitles |
| 16 | 30 Mar 2027 | Developer, part 2 | Format & Minify Code, Optimise SVG, Unicode Inspector, Hex Viewer, Check App Signature, SQLite to CSV, Clean Up Links |
| 17 | 6 Apr 2027 | Disk space and screen capture | Find Large Files, Clean Up Downloads, Clean Up Developer Caches, Disk Speed Test, Find Similar Photos, Record Screen, Scrolling Screenshot |
| 18 | 13 Apr 2027 | Data odds and ends | Mask Personal Data, Chart from CSV, Convert GPS Files, Extract Emails & Links, Extract Colour Palette, Make EPUB |
| 19 | 20 Apr 2027 | Bigger on-device models | Translate Documents, Summarise Document, Remove Object, Remove Vocals, Auto Sync Subtitles, Stabilise Video |
| 20 | 27 Apr 2027 | PDF pro | PDF to PDF/A, PDF Tables to Excel, Make PDF Fillable, Digitally Sign PDF, Office to PDF, Blur Faces in Video |

Why this order: weeks 2 and 3 finish the research's v1.1 list. Week 6 follows Zip & Unzip because the Office and EPUB tools reuse its ZIP code. PDF to Word gets its own week because it is the biggest search term in the research and the hardest to do well. Tools that need macOS 15 or 26, or a bundled model, sit late so the macOS 14 baseline stays solid first.

## Left out on purpose

These came up in the research or on competitor lists and are not in the catalog.

- **Clipboard History, Keep Awake**: Research cut them as Mac utilities "Raycast and Toolbox already own". Keeping the Mac awake is already part of the job pipeline.
- **Uninstall App**: free AppCleaner exists, it needs Full Disk Access, and deleting the wrong support files invites one-star reviews.
- **Fix "App Is Damaged"** (clearing quarantine): teaches people to bypass Gatekeeper. Check App Signature covers the safe half.
- **Secure Delete**: overwriting doesn't reliably erase data on SSDs and APFS, so the promise would be false.
- **Remove Watermark**: mostly used to strip other people's ownership marks.
- **MOBI and AZW3 conversion**: Kindle now takes EPUB, and the usual engine (Calibre) is GPL.
- **Battery Health, Display Control, Network Speed Test, Mouse Fixes, Hidden Settings**: not file tools.
- **Password Generator**: the Passwords app already does it.
- **Separate format-pair tools** (JPG to PNG, MOV to MP4 and so on): these stay search aliases inside the converters.
