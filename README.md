# FitUnder (working name)

A native macOS app with 24 file tools that people actually pay for: compress to a size limit,
convert, PDF work, OCR. **Fit any file under any limit. On your Mac, nothing uploaded, pay once.**

> "FitUnder" is a codename. The product name, domain and bundle ID are still to be chosen.

## What's here

This repo holds the **tool engine** (every tool's processing code and the shared job pipeline),
the **SwiftUI app** built on it, and a command-line runner. It's sold directly from the website
(Dodo Payments licence keys, Sparkle updates, Developer ID + notarization), not on the Mac App Store.

| Module | What it is | Platforms |
|---|---|---|
| `FitCore` | Tool protocol, job pipeline, output policy, fit-under search, page ranges, time codes, subtitles, batch rename, search | macOS + Linux (plain Foundation) |
| `FitTools` | The tools themselves (ImageIO, PDFKit, AVFoundation, Vision) and the registry | macOS 14+ |
| `fitunder` | CLI that runs any tool through the same pipeline | macOS 14+ |
| `FitApp` | The app: screens, tool forms, job centre (Dock progress, keep-awake, notifications), licensing and trial | macOS 14+ |
| `FitUnderApp` + `project.yml` | App entry point; XcodeGen spec for the signed bundle with Sparkle | macOS 14+ |

See [docs/TOOLS.md](docs/TOOLS.md) for the per-tool status and [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for how it fits together.

## Guarantees every tool inherits

These come from the job pipeline (`JobRunner`), not from each tool, so a new tool can't forget them:

- **Never overwrite.** Results are saved next to the original (or a chosen folder) with a suffix and Finder-style `name 2.ext` collision handling.
- **Never larger.** Compress tools whose result isn't smaller save nothing and say "Already optimised".
- **Never silent.** Every file ends as Done, Skipped (with a reason) or Failed (with a reason and a next step). Empty outputs are failures, not successes.
- **Batch is normal.** Files run in parallel, one bad file doesn't stop the rest, and you get one summary at the end.
- **Zero installs.** Only Apple frameworks today; ffmpeg (LGPL build) and LAME will be bundled, never installed via Homebrew.

## Run the app (on a Mac with Xcode 16)

Quick look, unbundled (no notifications or updates):

```bash
swift run FitUnderApp
```

The real app bundle with Sparkle, via XcodeGen (a developer tool; users install nothing):

```bash
brew install xcodegen
```

```bash
xcodegen generate && open FitUnder.xcodeproj
```

Release steps (signing, notarization, DMG, appcast, Dodo setup) are in [docs/RELEASING.md](docs/RELEASING.md).

## Try the tools from Terminal

```bash
swift build
```

```bash
swift run fitunder list
```

```bash
swift run fitunder run compress-video --fit-under discord ~/Movies/clip.mov
```

```bash
swift run fitunder run heic-to-jpg --out ~/Desktop/jpgs ~/Pictures/iPhone
```

```bash
swift run fitunder run compress-pdf --fit-under 5mb contract.pdf
```

```bash
swift run fitunder rename --template "{date}-{n:3}" ~/Pictures/trip
```

`fitunder info <tool>` prints a tool's presets and default options; any option can be overridden with `--set key=value`.

## Tests

```bash
swift test
```

`FitCoreTests` run on Linux and macOS. `FitToolsTests` generate their own sample images, PDFs,
audio and video on the fly (no binary fixtures) and run on macOS. CI runs both on every push.
