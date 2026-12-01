# Launch plan: 51 tools on 15 December 2026

FileCaddy launches with 51 tools. That number is the pitch, so all 51 ship together, and every tool page is live and in the sitemap on launch day, before the first crawl.

## Where we are (1 December)

The app has 23 tool cards today: 22 tools in `ToolRegistry` plus the HEIC to JPG shortcut. Two tools that the site already lists are not built yet:

- **Transcribe**: on-device speech to text.
- **Batch Rename**: the logic exists in `FitCore/BatchRename.swift`, but there is no tool yet.

So the launch is 23 + 2 + the 26 picks from `TOOL_CATALOG.md` = **51**.

## The 28 tools to build, in five batches

Each batch is one branch (`claude/tools-<batch>`), built and tested by its own agent at the same time as the others. Every tool follows the same recipe (below), so the batches don't step on each other except at the registry and forms, which get merged by hand.

| Batch | Tools | Main framework | Notes |
|---|---|---|---|
| **A · Video** | Screen Recording to MP4, Split Video, Rotate & Flip Video, Extract Frames, Media Info, Images to GIF | AVFoundation, ImageIO | Screen Recording to MP4 reuses the Compress Video engine with a screen-tuned preset. Media Info writes a readable report and shows it in the results. |
| **B · Audio & subtitles** | Compress Audio, Merge Audio, Transcribe, Convert Subtitles, Shift Subtitle Timing | AVFoundation, Speech | Subtitles live under Video in the app. `FitCore/TimeCode.swift` already parses SRT/VTT. Transcribe uses the on-device recogniser and writes TXT and SRT. |
| **C · Images** | Watermark, Crop Images, Rotate & Flip Images, Combine Images | ImageIO, Core Graphics | Watermark takes text or a logo, with position and opacity. Combine Images places images side by side, stacked, or in a grid. |
| **D · PDF** | Redact PDF, Fill & Flatten Forms, Add Page Numbers, Crop PDF, Grayscale PDF, Web Page to PDF, Extract Images from PDF | PDFKit, Core Graphics, WebKit | Redact must remove the text under the box, not just cover it: rasterise the redacted pages and check that the text layer is gone. Web Page to PDF takes a URL or a saved .webloc/.html file. |
| **E · Files** | Batch Rename, File Checksums, Split & Join Files, Fix File & Photo Dates, Organize Files into Folders, Merge CSV Files | Foundation, CryptoKit, ImageIO | Files that aren't media are `FileKind.other`; each tool checks extensions itself and says clearly what it takes. |

## The recipe for one tool

1. `Sources/FitTools/<Category>/<Name>Tool.swift`: a `FileTool` with `Options: ToolOptions` (good defaults, a few presets named by destination) and a `ToolDescriptor` (id, name, summary, accepts, keywords).
2. One line in `ToolRegistry.all`, in category order.
3. Its form in `Sources/FitTools/ToolForms.swift`, so the app, the CLI and the AI apps (`AgentCatalog`) all get it.
4. An SF Symbol in `ToolIcon.symbol(for:)` (`FitApp/Views/Components.swift`).
5. Tests in `Tests/FitToolsTests`: the output exists, is valid, and isn't silently wrong. Generate fixtures in code (see `Fixtures.swift`); no binary fixtures in the repo.
6. Keep the pipeline's guarantees: never overwrite, never larger for compress tools (`outputMustBeSmaller`), never silent (throw `ToolFailure` or `ToolSkip` with a plain-English reason).

I handle these myself, after the batches merge:

- **Illustrations**: one per new tool in `tools/illustrations`, light and dark.
- **Website**: 28 entries in `site/content/tools.json`, the categories updated, every count changed from 24 to 51.

## Calendar

| Day | Work |
|---|---|
| Tue 1 Dec | New UI merged. Five batches start in parallel. |
| Wed 2 to Fri 4 Dec | Batches built; CI green on each branch; merged into `main` one by one. Illustrations drawn for all 28. |
| Sat 5 to Sun 6 Dec | Signed DMG with all 51. You test every tool on real files; I fix what you find. |
| Mon 7 to Wed 9 Dec | Website: 51 tool pages, each with a real test on a real file (the page spec in `site/CONTRACT.md`), screenshots from the app, sitemap with all 51. |
| Thu 10 to Fri 11 Dec | Second round of testing on a clean Mac. Release notes. Sparkle appcast. |
| Sat 12 to Sun 13 Dec | Freeze. Only crash or data-loss fixes. |
| Mon 14 Dec | Final signed build. Pages lose `noindex`; the sitemap is submitted in Search Console. |
| Tue 15 Dec | Launch. |

## Risks and how we handle them

- **51 tools in two weeks is a lot.** 22 of the 26 picks are small and reuse engines we already have (the transcoder, the GIF writer, the PDF page renderer, ImageIO). Nothing needs a third-party library.
- **Redact PDF must never leak.** It gets its own test: after redacting, the text in that area can't be found by PDFKit search or copy.
- **Transcribe** depends on the speech model being on the Mac. If it isn't, the first run explains the one-time download and asks first. Nothing is sent anywhere.
- **The website's review gate:** today, tool pages are `noindex` until each one has been tested by hand. Launching all 51 indexed before the first crawl means those tests happen between 7 and 11 December, not after launch.
