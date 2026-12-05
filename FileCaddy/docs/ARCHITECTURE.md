# Architecture

## One engine, many entry points

```
 Window / Dock / Finder Services / Shortcuts / CLI / (later) MCP
                         │
                         ▼
                 ToolRegistry (FitTools)        ← list of AnyTool + shortcuts ("HEIC to JPG")
                         │
                         ▼
                  JobRunner (FitCore)           ← queue, parallel workers, cancel, events
                         │  per item
                         ▼
        tool.run(ToolJob) → ToolProduct         ← writes into a private scratch folder
                         │
                         ▼
   verify (non-empty) → never-larger check → OutputFinalizer (unique names, move into place)
```

Every entry point calls the same `JobRunner.run(tool:inputs:options:location:)`, so results are
identical whichever way a file comes in.

## Adding a tool

1. Create `Sources/FitTools/<Category>/<Name>Tool.swift` with a struct conforming to `FileTool`:
   - `descriptor`: id, name, summary, categories, accepted `FileKind`s, `mode` (`.eachFile` or
     `.combine`), `outputMustBeSmaller`, search keywords, picker rank.
   - `Options`: a `ToolOptions` struct whose `init()` holds good defaults, plus `presets` named by
     destination ("Discord 20 MB", "Web 1600"), not codec.
   - `run(_ job:)`: read `job.inputs`, write results to `job.output(for:suffix:ext:)`, report
     `job.progress(0…1)`, throw `ToolFailure` (plain language + next step) or `ToolSkip`.
2. Add one line to `ToolRegistry.all`.
3. Add tests in `Tests/FitToolsTests` using `Fixtures` and `runTool`, including a broken-file case.

Tools never decide where files end up, never overwrite, and never compare sizes themselves; the
runner does that.

## Fit under X MB

`FitUnderSearch.run(limit:range:initialGuess:encode:)` is shared by video, PDF, images and GIF.
Each attempt encodes from the original (quality loss never stacks), the search brackets the limit
and interpolates in log-size, keeps the highest-quality result that fits, stops early within ~10%
of the limit, and deletes every attempt it doesn't return. Limits get 2% headroom
(`SizeTarget.budget`) so MB/MiB and container overhead never push a file over.

## Options

Options are `Codable` so they can be remembered per tool, passed as JSON (`--options`,
`--set key=value`) and exposed to Shortcuts later. `AnyTool` erases the type to JSON.

## Platform split

`FitCore` is plain Foundation and is tested on Linux in CI. Everything touching Apple frameworks
lives in `FitTools`, which `Package.swift` only defines on macOS.

## Licences

Zip & Unzip links macOS's own **libarchive** (`/usr/lib/libarchive.dylib`, BSD 2-clause) dynamically,
through `libarchive.tbd` in the SDK. The SDK has no libarchive headers, so `Sources/CArchive`
declares just the functions FileCaddy calls (written from libarchive 3.7's public API), plus a small
helper that sets a UTF-8 locale on the working thread so non-ASCII names survive. Nothing from
libarchive is bundled. The RAR samples in `FitToolsTests` come from libarchive's own test suite (BSD).

Apple frameworks, plus Mozilla Readability (Apache-2.0) for Web Clipper, embedded unmodified with
its licence header in `Sources/FitTools/Support/ReadabilityScript.swift`. Download Video uses **yt-dlp** (public domain,
The Unlicense), which is **not bundled**: on first use FileCaddy downloads the official `yt-dlp_macos`
build from yt-dlp's GitHub releases, checks it against the release's `SHA2-256SUMS`, and keeps it
in `~/Library/Application Support/FileCaddy/Components/yt-dlp/` (`ManagedComponent` in FitTools).
That build carries its own Python and libraries under their licences; FileCaddy runs it as a
separate program and doesn't link it. YouTube also needs a JavaScript runtime: FileCaddy uses a
Deno or Node.js already on the Mac, else fetches **Deno** (MIT) the same way, only for a YouTube
link or when yt-dlp asks for one: the official `deno-<arch>-apple-darwin.zip`, checked against the
release's `<zip>.sha256sum`, unpacked with `ditto` into `Components/deno/`. When ffmpeg is bundled for MKV/WebM/AVI it must be an LGPL,
dynamically linked build without x264/x265 (VideoToolbox does H.264/HEVC). No Ghostscript (AGPL):
Compress PDF uses PDFKit's image re-encoding plus our own rasterising of scanned pages. That work runs
in the bundled `filecaddy` helper (`filecaddy _pdf-engine`, see `PDFEngineProcess`): on macOS 27,
freeing a document written with PDFKit's "optimise images for screen" option can crash in
CoreGraphics on some image-heavy PDFs, so the helper verifies the file and exits without freeing it.
A crash in Apple's code then ends one job with a message instead of quitting the app.

The document tools use no outside code. Markdown is read by our own parser (`MarkdownHTML` in
FitCore) rather than swift-markdown, so FitCore stays dependency-free and builds on Linux; Word,
PowerPoint, Excel, OpenDocument and EPUB packages are read and written by `PackageZip` in FitCore
(DEFLATE through Apple's Compression framework, so on Linux only stored entries unpack). Zip &
Unzip has its own archive engine; the two can be merged later. Convert Pages, Numbers & Keynote
drives Apple's own apps through Apple Events (`osascript`), which needs the Automation permission.

The spreadsheet and data tools use no third-party code: Excel files are read and written by our own
ZIP, inflate and SpreadsheetML code (`Sources/FitCore/XLSXPackage.swift`), and JSON, YAML and vCard
by our own parsers in FitCore. Apple's Compression framework does deflate on macOS; elsewhere (the
Linux tests) a pure Swift inflate stands in.

The audio tools (Clean Up Audio, Normalise Loudness, Split Audio, Remove Silences) add no third-party
code: noise reduction is Apple's voice isolation audio unit where macOS has it, else our own spectral
gate on Accelerate's FFT; the loudness meter, limiter, filters and silence detection are our own Swift
in FitCore. RNNoise (BSD) was considered and not bundled.
