# The next 50 tools

FileCaddy 1.2 has 101 tools. This plan adds 50 more, chosen by how often people do the job and how often they search for it. No existing tool is dropped, replaced or renamed, and the most-used tools stay where they are.

Sources:

- **Demand**: Semrush keyword data, US database, December 2026, pulled for this plan (about 270 phrases). "Volume" is monthly US searches for that exact phrase; "KD" is keyword difficulty (0–100, under ~40 is realistic for filecaddy.app). A tool's page also ranks for close variants and other countries, so real reach is larger; `WEBSITE.md` has the country split for some jobs. Anything not measured is marked **estimate** or **not measured**.
- **What exists**: `Sources/FitTools/ToolRegistry.swift`, every `*Tool.swift` (ids, summaries, keywords, presets), `Views/ToolCatalog.swift`, `site/content/tools.json` and `roadmap.json`.
- **Earlier planning**: `TOOL_CATALOG.md` (150 ideas), `LAUNCH_51_PLAN.md`, `WEBSITE.md`.

## The short version

1. **PDF to Word is the biggest file job we don't do**: "pdf to word" 450,000 a month. It leads week 1.
2. **Word to PDF already works** (Convert Documents, preset "PDF"). Give it its own shortcut card and site page, the way HEIC to JPG works, but don't count it as a new tool. Details in [Word to PDF](#word-to-pdf-recommendation).
3. **The biggest single gap isn't a new tool: it's MP3.** Extract Audio and Convert Audio can't write MP3 yet, and "mp4 to mp3", "video to mp3", "m4a to mp3", "wav to mp3" and "mov to mp3" add up to about 305,000 searches. Bundle LAME (LGPL, as a dynamic library) in week 1 and add a "Video to MP3" shortcut.
4. Week 1 also delivers the two tools the roadmap still promises: **Base64 Encode & Decode** and **UUID Generator**.

## Word to PDF: recommendation

**Give it its own catalogue entry and site page, as a shortcut onto Convert Documents. Don't build a second engine, and don't count it among the 50.**

Why:

- People look for the job by name, not for "Convert Documents". In the app's search and on the Tools screen, "Word to PDF" should be a card of its own, like HEIC to JPG (`heic-to-jpg` is a shortcut onto Convert Images, with the "Most used" badge).
- The search demand is real, but not where the brief put it. **"word to pdf mac" gets about 30 searches a month** (KD 0). The volume is in the phrases without "mac":

  | Search | Volume | KD |
  |---|---|---|
  | word to pdf | 110,000 | 78 |
  | docx to pdf | 40,500 | 46 |
  | convert word to pdf | 27,100 | 77 |
  | doc to pdf | 18,100 | 50 |
  | word to pdf mac | 30 | 0 |

  So the site page should target **"docx to pdf"** (KD 46, winnable over time) in its title, with "word to pdf" and "word to pdf mac" in its text and `searchTerms`. Path: `word-to-pdf-mac`, matching the other tool pages.
- Two fixes make the shortcut worth featuring. Both are small changes to Convert Documents, not new tools:
  1. **Accept old `.doc` files.** `DocumentSupport.wordExtensions` is `docx, docm, dotx`, so a `.doc` is refused today, yet "doc to pdf" gets 18,100 searches. NSAttributedString reads `.doc` (`.docFormat`) and can write it too, which also answers "docx to doc" (2,400).
  2. **A "Same as Word" preset that uses Pages.** NSAttributedString drops headers, footers, complex tables and some pictures. When Pages is installed, open the file in Pages and export the PDF through Apple Events, exactly as Convert iWork already does (Automation permission). Keep the current engine as the default so it works with nothing else installed.

The same shortcut pattern suits **Video to MP3** (once LAME ships, onto Extract Audio), **Rotate PDF** (8,100, onto Organize Pages) and **Unlock PDF** (12,100, onto Add / Remove Password). None of these is counted as a new tool.

## 1. The 50 tools, ranked

Ranked by demand, with fit for a Mac file-tools app as a tiebreaker. The id is the proposed `ToolDescriptor` id; none clashes with an existing id. Effort: **S** about a day on Apple frameworks or existing engines; **M** a few days or new UI; **L** a week or more, a model, or hard output quality.

| # | Tool | id | Cat. | The user's job | Searches (US volume / KD) | Engine | Effort | Needs network, other apps or permission |
|---|---|---|---|---|---|---|---|---|
| 1 | PDF to Word | `pdf-to-word` | pdf | Turn a PDF into a Word file I can edit | pdf to word 450,000 / 47; pdf to word mac 140 / 32 | PDFKit text runs and fonts, our `PDFTextLayout` for paragraphs and headings, the Extract PDF Images engine for pictures, Vision OCR for scanned pages, Vision document recognition for tables on macOS 26; our own DOCX writer on `PackageZip`/`OfficePackage` (NSAttributedString's DOCX writer drops pictures) | L | None |
| 2 | Barcode Maker | `barcode-maker` | images | Make a barcode for a product, label or ticket | barcode generator 1,830,000 / 66 | Core Image (Code 128, PDF417, Aztec); our own Swift encoders for EAN-13, UPC-A, EAN-8 and Code 39; PNG, SVG and PDF out, from a CSV list too | S | None |
| 3 | Word & Character Counter | `word-counter` | files | Count the words in my essay or document | word counter 1,000,000 / 86; character counter 201,000 / 71; word count pdf 1,000 / 40 | NaturalLanguage (`NLTokenizer` for words and sentences, any language), PDFKit, NSAttributedString for Word, RTF, Pages export | S | None |
| 4 | Edit PDF (add text and images) | `edit-pdf` | pdf | Type on a PDF, add a picture, or white out a mistake | edit pdf 74,000 / 83; add text to pdf 2,400 / 71; add image to pdf 2,400 / 25; edit pdf mac 1,300 / 40 | PDFKit annotations (free text, image stamp, shapes, white-out box), flattened on save with the Fill & Flatten engine; page-placement UI from Sign PDF | M | None |
| 5 | Vocal Remover | `vocal-remover` | audio | Get the music without the singing, or the vocals alone | vocal remover 60,500 / 74; remove vocals from song 2,400 / 70; instrumental maker 2,400 / 48; karaoke maker 1,000 / 25 | Core ML source separation: Demucs or Open-Unmix (both MIT code) converted to Core ML; AVFoundation in and out. Check the pretrained weights' licence before shipping | L | Network once: downloads the model (~80–300 MB, **estimate**) on first use, after asking |
| 6 | Remove Video Background | `remove-video-background` | video | Cut a person out of a video, or put them on a new background | remove background from video 49,500 / 41; video background remover 12,100 / 75; green screen video 1,300 / 54 | Vision person segmentation per frame (`VNGeneratePersonSegmentationRequest`), Core Image compositing; HEVC with alpha (AVFoundation), green screen, blurred or picture background | L | None |
| 7 | BPM & Key Finder | `bpm-key-finder` | audio | Find a song's tempo and key | bpm finder 49,500 / 54; song key finder 6,600 / 42 | Our own Swift on Accelerate: onset detection and autocorrelation for BPM, chroma vectors and key profiles for key; batch to CSV; can write BPM into the tags (Edit Audio Tags engine) | M | None |
| 8 | Signature Maker | `signature-maker` | images | Turn a photo of my signature into a clean transparent PNG | signature generator 49,500 / 52; signature resize (India) 14,800 / 6 | Vision foreground mask and Core Image threshold to lift ink off paper; presets for form uploads (e.g. 140×60 px, under 20 KB); saves to Sign PDF's signatures | S | None |
| 9 | Passport Photo | `passport-photo` | images | Make a passport or visa photo at the right size | passport photo 49,500 / 92; passport photo maker 4,400 / 81 | Vision face landmarks for head size and eye line, Remove Background engine for a plain background, Core Graphics for a print sheet; presets for US, UK, EU, India, Canada, Schengen visa | M | None |
| 10 | Colour Picker & Palette | `colour-picker` | images | Get the exact colour from my screen or an image | color picker from image 40,500 / 75; hex to rgb 6,600 / 13; color palette from image 4,400 / 24 | `NSColorSampler` (system loupe, no permission), Core Image k-means for palettes; hex, RGB, HSL, Display P3, SwiftUI and CSS out | S | None |
| 11 | Base64 Encode & Decode | `base64` | files | Turn a file or text into Base64 and back | base64 decode 40,500 / 66; base64 encode 9,900 / 48; image to base64 1,900 / 37 | Foundation; data URIs for images (code exists in `DocumentSupport`) | S | None. **Already promised in `roadmap.json`** |
| 12 | Image to SVG | `image-to-svg` | images | Turn a logo or drawing into a scalable SVG | png to svg 40,500 / 69; image to svg 5,400 / 58 | Vision contour detection (`VNDetectContoursRequest`), our own curve fitting and colour quantiser; potrace is GPL, so not used | M | None |
| 13 | Lorem Ipsum & Placeholders | `placeholder-maker` | files | Get dummy text or placeholder images for a mock-up | lorem ipsum generator 40,500 / 73 | Foundation (text, Word, HTML out), Core Graphics placeholder images at any size | S | None |
| 14 | Compare Documents | `compare-documents` | files | See what changed between two versions | text compare 27,100 / 2; compare pdf 6,600 / 41; pdf compare 3,600 / 36 | Swift `CollectionDifference` on text from TXT, Word and PDF (PDFKit); a visual mode renders PDF pages and highlights changed areas with Core Image | M | None |
| 15 | Edit GIF | `edit-gif` | images | Crop, resize, speed up, reverse or split a GIF | webp to gif 18,100 / 45; crop gif 8,100 / 32; gif to png 8,100 / 36; resize gif 5,400 / 44; reverse gif 2,400 / 24; gif speed changer 1,900 / 5; gif splitter 1,300 / 12 | ImageIO read and write (the GIF writer from Video to GIF), animated WebP and PNG in | M | None |
| 16 | Enhance Photos | `enhance-photos` | images | Fix dull photos, or make them black and white | photo enhancer 27,100 / 83; black and white photo 6,600 / 49; grayscale image 2,400 / 58; invert image colors 1,900 / 27 | Core Image `autoAdjustmentFilters`, noir, mono, sepia and invert filters; batch, metadata kept | S | None |
| 17 | Icon & Favicon Maker | `icon-maker` | images | Make a favicon, .ico or Mac app icon from one image | png to ico 18,100 / 41; favicon generator 12,100 / 44; icon generator 2,400 / 65; ico to png 1,900 / 25; png to icns 480 / 21 | ImageIO (ICO and ICNS writers; check at runtime with `CGImageDestinationCopyTypeIdentifiers`, else our own ICO container), Core Graphics; web favicon set with `site.webmanifest` | S | None |
| 18 | PowerPoint to PDF | `powerpoint-to-pdf` | pdf | Turn slides into a PDF to send or print | ppt to pdf 18,100 / 65; pptx to pdf 18,100 / 63; powerpoint to pdf 12,100 / 65 | Keynote through Apple Events (opens PPTX, exports PDF, handouts and notes options), the Convert iWork engine | S | Keynote (free from the App Store); Automation permission |
| 19 | PDF to Excel | `pdf-to-excel` | pdf | Get the tables out of a PDF into a spreadsheet | pdf to excel 27,100 / 83; pdf to csv 3,600 / 39 | Vision document recognition for tables on macOS 26; on 14 and 15, PDFKit word positions clustered into rows and columns; our `XLSXPackage` writer | L | None |
| 20 | Clean Up Text | `clean-up-text` | files | Fix capitals, extra spaces and line breaks in text | case converter 22,200 / 62 | Foundation: case changes, join broken lines, remove extra spaces, sort and dedupe lines, smart quotes | S | None |
| 21 | Timestamp Converter | `timestamp-converter` | files | Turn a Unix timestamp into a date and back | unix timestamp converter 18,100 / 0; timestamp converter 4,400 / 69 | Foundation; logic from the site's `/unix-timestamp-converter/` | S | None |
| 22 | PDF to PowerPoint | `pdf-to-powerpoint` | pdf | Turn a PDF into slides I can present and edit | pdf to ppt 18,100 / 67 | PDFKit page render as each slide's background plus positioned text boxes from `PDFTextLayout`; our own PPTX writer on `PackageZip` | M | None |
| 23 | Record Screen | `record-screen` | video | Record my screen or a window to a small MP4 | how to screen record on mac 165,000 / 53; screen recorder mac 6,600 / 63 | ScreenCaptureKit (`SCRecordingOutput` on macOS 15, `SCStream` into AVAssetWriter on 14); size-target presets from Compress Video; optional mic and system audio | M | Screen Recording permission; Microphone permission for the mic |
| 24 | UUID Generator | `uuid-generator` | files | Get UUIDs for code or a spreadsheet | uuid generator 14,800 / 39; guid generator 6,600 / 39 (`WEBSITE.md`) | Foundation (v4), our own v7; logic from the site's `/uuid-generator/` | S | None. **Already promised in `roadmap.json`** |
| 25 | PDF to EPUB | `pdf-to-epub` | pdf | Read a PDF on an e-reader with text that reflows | pdf to epub 14,800 / 40; epub converter 1,900 / 43 | `PDFTextLayout` into XHTML chapters, Extract PDF Images for pictures, our own EPUB writer (ZIP plus OPF; `EPUBBook` already reads them) | M | None |
| 26 | Split Image | `split-image` | images | Cut an image into tiles for an Instagram grid or a big print | image splitter 9,900 / 36; split image 3,600 / 35 | Core Graphics, ImageIO; 3×1, 3×3, custom grid, A4 tiles with overlap | S | None |
| 27 | Reverse Video & Audio | `reverse-media` | video | Play a clip or sound backwards | reverse video 6,600 / 36; reverse audio 6,600 / 19 | AVAssetReader and AVAssetWriter with a temporary frame cache; audio buffers reversed with Accelerate | M | None |
| 28 | Bass Boost & EQ | `audio-eq` | audio | Make music punchier, or speech clearer | bass booster 12,100 / 40 | `AVAudioUnitEQ` in offline manual rendering; presets Bass boost, Treble, Voice clarity, Phone speaker; works on video soundtracks too | S | None |
| 29 | URL Encode & Decode | `url-encode` | files | Read or make a link with %20s in it | url decode 12,100 / 68 | Foundation (`URLComponents`, percent encoding), HTML entities | S | None |
| 30 | Regex Tester | `regex-tester` | files | Check a regular expression against sample text | regex tester 12,100 / 78 | `NSRegularExpression`, live matches and groups; the same flavour Batch Rename uses | S | None |
| 31 | Excel to PDF | `excel-to-pdf` | pdf | Turn a spreadsheet into a PDF that fits the page | excel to pdf 9,900 / 53; xlsx to pdf 2,900 / 37; csv to pdf 2,900 / 24 | Numbers through Apple Events (opens XLSX and CSV, fit-to-width export), the Convert iWork engine; CSV without Numbers via our own table layout | S | Numbers (free from the App Store) for XLSX; Automation permission |
| 32 | Change Pitch | `change-pitch` | audio | Change a song's key without changing its speed | pitch changer 9,900 / 14; tempo changer 1,300 / 29; transpose audio 140 / 38 | `AVAudioUnitTimePitch` in offline manual rendering; semitone presets | S | None |
| 33 | Audiogram | `audiogram` | video | Turn a podcast clip into a video for social posts | audiogram 9,900 / 34 (CPC $7.79) | AVAssetWriter, Core Graphics waveform from Accelerate, captions from Transcribe; 9:16, 1:1, 16:9 | M | None |
| 34 | Photos to Video | `photos-to-video` | video | Make a slideshow video from my photos, with music | slideshow maker 9,900 / 71; photos to video 590 / 66 | AVAssetWriter, Core Image transitions and slow zoom, music from the Replace Audio engine | M | None |
| 35 | Make PDF Fillable | `make-pdf-fillable` | pdf | Turn a flat form into one people can type into | make pdf fillable 5,400 / 48; fillable pdf 2,900 / 43 | Vision rectangle and line detection to find blanks and boxes, PDFKit text-field and checkbox widgets, a review step before saving | L | None |
| 36 | Blur Background | `blur-background` | images | Blur the background of a photo like Portrait mode | blur background 6,600 / 65; blur background photo 480 / 62 | Vision person and foreground masks (the Remove Background engine), Core Image masked blur | S | None |
| 37 | JWT Decoder | `jwt-decoder` | files | See what's inside a login token | jwt decoder 6,600 / 54 | Foundation, CryptoKit for HS256 checks; logic from the site's `/jwt-decoder/` | S | None |
| 38 | Remove Object | `remove-object` | images | Erase a person or thing from a photo | remove object from photo 6,600 / 78 | Core ML inpainting (LaMa, Apache 2.0 code; check the weights' training-data terms) | L | Network once: downloads the model on first use, after asking |
| 39 | Translate Documents | `translate-documents` | files | Read a Word file or PDF in my language | translate pdf 5,400 / 67 | Apple's Translation framework (macOS 15+, same engine as Translate Subtitles); Word and text keep their styling, PDF comes out as Word or text | M | macOS downloads language packs once (system-managed) |
| 40 | Merge Word Documents | `merge-word-documents` | files | Combine several Word files into one | merge word documents 2,400 / 31; combine word documents 1,900 / 31 | Our own DOCX merge on `OfficePackage` (bodies, styles, numbering, pictures, section breaks) | M | None |
| 41 | Email to PDF | `email-to-pdf` | pdf | Save emails as PDFs for records or a case file | eml to pdf 2,900 / 31; msg to pdf 1,300 / 20 | Our own MIME parser, our own Outlook .msg reader (OLE compound file), WebKit to PDF; attachments listed or saved beside it | M | None |
| 42 | Open Winmail.dat | `open-winmail-dat` | files | Get the attachments out of a winmail.dat from Outlook | winmail.dat 1,900 / 22 | Our own TNEF reader (Foundation) | S | None |
| 43 | Convert Fonts | `convert-fonts` | files | Turn web fonts into fonts I can install, and back | woff2 to ttf 1,000 / 7; ttf to otf 720 / 24; font converter 2,400 / 45 | Our own sfnt and WOFF container code; WOFF2 with Brotli (MIT). TTF to OTF outline conversion is out of scope for v1 and the tool says so | M | None |
| 44 | Open SQLite Database | `open-sqlite` | files | Look inside a .db file and export its tables | sqlite viewer 1,900 / 24 (CPC $3.74) | libsqlite3 (part of macOS), read-only; tables to CSV, JSON or Excel with the Convert Spreadsheets writers | M | None |
| 45 | Add Subtitle Track | `add-subtitle-track` | video | Add subtitles viewers can switch on and off | add subtitles to video 1,900 / 66 | AVAssetWriter text tracks (tx3g and WebVTT), several languages, no re-encode; MKV needs the planned ffmpeg | M | None |
| 46 | Watermark Video | `watermark-video` | video | Put my logo or text on a video | add text to video 1,600 / 39; watermark video 320 / 48; add logo to video 170 / 23 | `AVVideoCompositionCoreAnimationTool` (the Burn Subtitles engine), the Watermark tool's presets and settings | M | None |
| 47 | Frame & Beautify Images | `beautify-images` | images | Add a border, rounded corners or a backdrop to screenshots | add border to image 1,600 / 44; round corners image 170 / 36; screenshot beautifier 20 | Core Graphics, Core Image shadows; batch | S | None |
| 48 | Side by Side Video | `side-by-side-video` | video | Put two videos next to each other | video collage 1,600 / 62; side by side video 320 / 28 | `AVMutableVideoComposition` layer instructions; side by side, stacked, 2×2, picture in picture | M | None |
| 49 | Live Photo to Video | `live-photo-to-video` | video | Turn Live Photos into videos or GIFs to share | live photo to video 590 / 34 | AVFoundation and ImageIO on the HEIC and MOV pair; Photos picker for photos still in the library | S | Photos access only if the user picks from the library |
| 50 | Find Large Files | `find-large-files` | files | See what's filling my Mac and clear it | find large files mac 110 / 24; "how to free up space on mac" **not measured** (likely larger) | Foundation directory walk, known space hogs (old iPhone backups, installers, Xcode caches); moves to the Trash only after review | M | Full Disk Access for some folders (optional; it says what it couldn't see) |

Totals: 50 tools: 9 PDF, 12 images, 9 video, 4 audio, 16 files. 23 S, 21 M, 6 L. Four need a free Apple app or a one-time model download; none sends a user's files anywhere.

**Considered and left out**: meme generator (1.83M) and GIF maker (1.5M) are web-tool searches dominated by sites with huge template libraries, and GIF making is already Video to GIF and Images to GIF; metronome (1.22M) and tuner (135,000) aren't file tools; YouTube thumbnail size (27,100) and photo collage maker (14,800) are presets of existing tools (below); summarise PDF (880) needs macOS 26 and an Apple Intelligence Mac; PDF/A (260), video stabiliser (2,400, and iMovie does it free) and image to ASCII (2,400) have weaker demand than the tools above. The exclusions in `TOOL_CATALOG.md` ("Left out on purpose") still stand.

## 2. Duplicate check

Every candidate was checked against the 101 tools' ids, summaries, keywords and presets in `Sources/FitTools`, the catalogue in `ToolCatalog.swift`, and the 55 pages in `tools.json`. None of the 50 repeats an existing tool or preset. Where an existing tool comes close, the difference:

| New tool | Closest existing | Why it's a separate tool |
|---|---|---|
| PDF to Word | Convert to Markdown (reads PDF), Convert Documents | Convert to Markdown writes Markdown; Convert Documents only goes *into* PDF. Nothing writes an editable DOCX from a PDF. |
| Barcode Maker | QR Code Maker | QR Code Maker makes QR codes only (`QRCode.swift` has no 1D symbologies). |
| Word & Character Counter | None | Media Info and Open Large CSV count rows or bytes, not words. |
| Edit PDF | Sign PDF, Fill & Flatten Forms, Watermark, Add Page Numbers | Those place a signature, fill existing fields, or stamp every page the same. None lets you type or place an image anywhere on one page. |
| Vocal Remover | Clean Up Audio | Clean Up Audio's voice isolation keeps speech and *drops* music; it can't give the backing track. |
| Remove Video Background | Remove Background, Blur Faces | Remove Background takes images only; Blur Faces blurs faces, not backgrounds. |
| BPM & Key Finder | Media Info, Edit Audio Tags | They show or edit tags; neither analyses the audio. |
| Signature Maker | Sign PDF | Sign PDF places a signature; it doesn't turn a photo of ink on paper into a clean PNG or resize it for forms. |
| Passport Photo | Remove Background, Crop Images | Neither sizes the head to a country's rules or lays out a print sheet. |
| Colour Picker & Palette | None | |
| Base64, UUID | None | Promised in `roadmap.json`, not yet built (the only Base64 code is an internal data-URI helper). |
| Image to SVG | Convert Images | Convert Images writes raster formats; QR Code Maker's SVG is QR only. |
| Lorem Ipsum & Placeholders | None | |
| Compare Documents | None | The site's `/text-compare/` web tool exists, but not in the app. |
| Edit GIF | Compress GIF, GIF to Video, Crop Images, Resize Images | Compress GIF only shrinks; GIF to Video changes format; Crop and Resize Images write one frame, losing the animation. |
| Enhance Photos | Upscale Image, Grayscale PDF | Upscale changes size, not colour or exposure; Grayscale PDF is for PDFs. |
| Icon & Favicon Maker | Convert Images | Convert Images doesn't write ICO or ICNS, or a set of sizes. |
| PowerPoint to PDF, Excel to PDF | Convert iWork, Convert Documents | Convert iWork takes Pages, Numbers and Keynote files; Convert Documents takes Word, RTF, ODT, HTML, text and Markdown. Neither takes PPTX or XLSX. Same Apple Events engine as Convert iWork. |
| PDF to Excel | Convert Spreadsheets | Convert Spreadsheets reads CSV, TSV, XLSX and JSON, not PDF. |
| Clean Up Text | Clean Up CSV | Clean Up CSV fixes rows and encodings in tables; it doesn't change case or join lines in prose. |
| Timestamp Converter, JWT Decoder | None in the app | Web tools on the site; the app tools reuse their logic. |
| PDF to PowerPoint, PDF to EPUB | PDF to Images, EPUB to PDF | Those go the other way or give pictures only. |
| Record Screen | Snip Screen, Screen Recording to MP4 | Snip takes still images; Screen Recording to MP4 converts a recording you already have. |
| Split Image | Split / Extract Pages, Crop Images | Those split PDFs or crop to one shape; none cuts one image into a grid. |
| Reverse Video & Audio | Loop Video | Loop repeats forward; the catalogue noted the back-and-forth option waited for this tool. |
| Bass Boost & EQ, Change Pitch | Normalise Loudness, Change Speed | Normalise changes overall level only; Change Speed keeps pitch fixed and changes tempo. |
| URL Encode, Regex Tester | Batch Rename (uses regex) | Batch Rename applies a pattern to file names; it doesn't test one. |
| Audiogram, Photos to Video | Images to GIF, Replace Audio | Images to GIF makes a GIF with no sound; Replace Audio needs a video to start with. |
| Make PDF Fillable | Fill & Flatten Forms | Fill & Flatten works on forms that already have fields. |
| Blur Background | Blur Faces, Remove Background | Blur Faces blurs faces; Remove Background's presets give transparent, white or sticker, not a blurred scene. |
| Remove Object | Redact Image | Redact covers an area with a box or pixels; it doesn't fill it in. |
| Translate Documents | Translate Subtitles | Subtitles only (SRT, VTT). |
| Merge Word Documents | Merge PDFs, Markdown to PDF | Merge PDFs outputs PDF. |
| Email to PDF, Open Winmail.dat | Web Page to PDF | Web Page to PDF takes URLs and HTML, not .eml, .msg or TNEF. |
| Convert Fonts, Open SQLite Database | None | |
| Add Subtitle Track | Burn Subtitles, Extract Subtitles | Burn draws them into the picture for good; Extract takes them out. |
| Watermark Video | Watermark | Watermark accepts images and PDFs only (`accepts: [.image, .pdf]`). |
| Frame & Beautify Images | Crop Images, Combine Images | Those crop or join; neither adds borders, corners or a backdrop. |
| Side by Side Video | Merge Videos, Combine Images | Merge Videos plays clips one after another; Combine Images is for stills. |
| Live Photo to Video | GIF to Video, Convert Video | Neither pairs a Live Photo's HEIC and MOV. |
| Find Large Files | Find Duplicate Files, Organize Files | Those find copies or sort folders; neither ranks what takes the space. |

To re-run the id check: every id in the table above is absent from `grep -rhoE 'id: "[a-z0-9-]+"' Sources/FitTools` and from `ToolCatalog.entries`.

## 3. Keep the most-used tools featured

**Keep `ToolCatalog.popularity` exactly as it is** (Compress Video, HEIC to JPG, Compress PDF, Trim, Extract Text, Transcribe, Merge PDFs, Remove Background, Convert Video, Convert Images, Screen Recording to MP4, Compress Images, Video to GIF, Resize Images, PDF to Images, Images to PDF, Sign PDF, Extract Audio), and the "Most used" badges on Compress Video, HEIC to JPG and Compress PDF. New tools get the "New" badge and lead `ToolCatalog.newest`; they earn a place in "Most used" from this Mac's real use, not by default.

Two additions at the **end** of the fallback list, so nothing above them moves: `pdf-to-word` and the `word-to-pdf` shortcut. They are the most-searched document jobs, and a new user's "Most used" should show them before they've run anything.

### Gaps in the featured tools, to fill as presets or inputs, not new tools

Ordered by the search demand they unlock.

| Existing tool | Gap | Demand it unlocks (US volume / KD) | How |
|---|---|---|---|
| Extract Audio, Convert Audio, Trim (+ a **Video to MP3** shortcut) | MP3 output (fails today with "needs the bundled LAME encoder") | mp4 to mp3 135,000 / 47; video to mp3 74,000 / 53; m4a to mp3 40,500 / 42; wav to mp3 33,100 / 36; mov to mp3 22,200 / 9; mp3 cutter 14,800 / 61; audio cutter 8,100 / 50 | LAME as an LGPL dynamic library (MP3 patents have expired). Week 1. |
| Convert Images (+ shortcut pages) | SVG input; pages for formats it already reads | webp to png 201,000 / 58; png to jpg 49,500 / 72; svg to png 33,100 / 54; avif to jpg 33,100 / 46; jpg to png 33,100 / 63 | SVG rendered with WebKit or `NSImage`; AVIF and WebP are already read by ImageIO, so those need only site pages and catalogue keywords. |
| Images to PDF | A page for HEIC | heic to pdf 40,500 / 38 | Already works; give it its own site page (today it's a search term on `jpg-to-pdf-mac`). |
| Convert Video, Compress Video | MKV, WebM and AVI input (fails today with "needs the bundled ffmpeg engine") | mkv to mp4 22,200 / 27; webm to mp4 18,100 / 63 | ffmpeg built LGPL-only (no x264/x265), as `TOOLS.md` already plans. |
| Convert Documents (+ `word-to-pdf` shortcut) | `.doc` input and output; Pages high-fidelity preset | doc to pdf 18,100 / 50; docx to doc 2,400 / 27 | See [Word to PDF](#word-to-pdf-recommendation). |
| Combine Images | A collage page | photo collage maker 14,800 / 40 | The Grid preset already does it; add a page and keywords. |
| Add / Remove Password, Organize Pages | Shortcut cards and pages | unlock pdf 12,100 / 46; rotate pdf 8,100 / 51; pdf password remover 3,600 / 42 | Already work; give them cards like HEIC to JPG. |
| Convert to Markdown | Plain text output | pdf to text 8,100 / 50 | Add a "Plain text" preset. |
| Transcribe | A page for video | video to text 6,600 / 57 | Already works on video; add a page. |
| Extract Frames | YouTube thumbnail and contact sheet presets | youtube thumbnail size 27,100 / 34 (a question, so a guide plus preset); contact sheet 1,900 / 24 | A 1280×720 JPG preset under 2 MB, and a one-image grid preset. |
| Replace Audio | A page for adding music | add music to video 4,400 / 50 | The Background music preset already does it. |
| Compress Images, Compress PDF | Smaller fit-under targets | compress image to 100kb 320 US, but India: compress image to 50kb 74,000, compress pdf to 200kb 165,000, compress pdf to 100kb 110,000 (`WEBSITE.md`) | Add 200 KB, 100 KB, 50 KB and 20 KB to `SizeTarget`; the smallest today is 500 KB. |
| Media Info | Images | exif viewer 1,900 / 0 | Accept images (it takes `[.video, .audio]` today) and show EXIF, GPS and camera. |
| Blur Faces | Blur any area in a video | blur video 1,000 / 42; blur part of video 110 / 35 | A "Blur an area" mode that tracks a drawn box with Vision. |
| Loop Video | Audio | loop audio 880 / 16 | Accept audio as well as video. |
| Split / Extract Pages | Split by size | **not measured**; fits the "fit under a limit" promise | From `TOOL_CATALOG.md`'s "folded in" list. |

The first two rows unlock more search demand than any ten of the new tools together. Do the MP3 row in week 1 whatever else slips.

## 4. Weekly drops

Seven drops of about 7 tools, highest demand first. Each week has at most one L tool, and every L tool must be started two to three weeks before its drop (PDF to Word starts now). If an L tool isn't ready, swap in an S tool from a later week so the drop still ships; never ship a half-done one.

| Week | Theme | Tools | Also ships |
|---|---|---|---|
| 1 | Documents people search for most | **PDF to Word** (L), Word & Character Counter, Barcode Maker, PowerPoint to PDF, Excel to PDF, Base64 Encode & Decode, UUID Generator | `word-to-pdf` shortcut with `.doc` support and the Pages preset; MP3 output and the Video to MP3 shortcut |
| 2 | Music and PDFs | **Vocal Remover** (L), BPM & Key Finder, Edit PDF, Signature Maker, Colour Picker & Palette, Timestamp Converter, Lorem Ipsum & Placeholders | Unlock PDF and Rotate PDF shortcuts |
| 3 | Creators | **Remove Video Background** (L), Record Screen, Image to SVG, Icon & Favicon Maker, Compare Documents, Clean Up Text, Edit GIF | SVG input in Convert Images |
| 4 | PDF out, photos in | **PDF to Excel** (L), Passport Photo, Enhance Photos, PDF to PowerPoint, PDF to EPUB, Split Image, JWT Decoder | Smaller fit-under targets |
| 5 | Audio and video effects | Reverse Video & Audio, Bass Boost & EQ, Change Pitch, Audiogram, Photos to Video, URL Encode & Decode, Regex Tester | YouTube thumbnail and contact sheet presets |
| 6 | Office and email | **Make PDF Fillable** (L), Blur Background, Translate Documents, Email to PDF, Open Winmail.dat, Merge Word Documents, Open SQLite Database | MKV and WebM input (ffmpeg) |
| 7 | Finishing touches | **Remove Object** (L), Watermark Video, Add Subtitle Track, Convert Fonts, Frame & Beautify Images, Side by Side Video, Live Photo to Video, Find Large Files | Media Info for images; Blur an area in video |

Weeks 1 to 4 carry 28 tools, including all of the top 26 in the ranking, and four of the six L tools. Week 1 alone covers the three biggest searches in the plan (barcode generator, word counter, pdf to word) and the two promised roadmap tools.

### For each drop

The recipe in `LAUNCH_51_PLAN.md` still applies: one `FileTool` file, one registry line, its form in `ToolForms.swift`, an SF Symbol, tests with generated fixtures, and the pipeline's guarantees (never overwrite, never silent). Then:

- a `ToolCatalog` entry (job line, formats, "New" badge, filter chips) and the id at the front of `newest`;
- a `tools.json` page with `searchTerms` from the table above, the higher-volume phrase in the title;
- `roadmap.json` updated with the coming weeks;
- the counts on the site changed (101, then 108, 115 and so on, to 151).

### Quality risks to watch

- **PDF to Word** sets expectations: people compare it with Word's own PDF import. Ship with an honest note ("layout is rebuilt, not copied; complex pages may need tidying") and test on invoices, papers, scanned letters and slides.
- **Vocal Remover** and **Remove Object** depend on model weights with their own terms. Confirm the weights' licence allows a paid closed-source app before week 2 and week 7; if not, train or pick another model, or move the tool later.
- **PowerPoint and Excel to PDF** need Keynote and Numbers. If they're missing, the tool says so and links to the App Store, as Convert iWork does.
- **Make PDF Fillable** guesses where the blanks are. Always show the found fields for review before saving.
