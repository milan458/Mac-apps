# FileCaddy

A native macOS app with 51 file tools that people actually pay for: compress to a size limit,
convert, PDF work, OCR. **Fit any file under any limit. On your Mac, nothing uploaded, pay once.**

> Product name **FileCaddy**, website [filecaddy.app](https://filecaddy.app), bundle ID `app.filecaddy.mac`.
> The internal modules (`FitCore`, `FitTools`, `FitApp`) keep their original names; "fit under" is the size-limit feature.

## What's here

This repo holds the **tool engine** (every tool's processing code and the shared job pipeline),
the **SwiftUI app** built on it, and a command-line runner. It's sold directly from the website
(Dodo Payments licence keys, Sparkle updates, Developer ID + notarization), not on the Mac App Store.

| Module | What it is | Platforms |
|---|---|---|
| `FitCore` | Tool protocol, job pipeline, output policy, fit-under search, page ranges, time codes, subtitles, batch rename, search; tool schemas, the MCP server and the AI app catalog | macOS + Linux (plain Foundation) |
| `FitTools` | The tools themselves (ImageIO, PDFKit, AVFoundation, Vision) and the registry | macOS 14+ |
| `filecaddy` | CLI (`--json` everywhere) and MCP server for AI apps; shipped inside the app | macOS 14+ |
| `FitApp` | The app: screens, tool forms, job centre (Dock progress, keep-awake, notifications), licensing (every tool needs a licence) | macOS 14+ |
| `FileCaddyApp` + `project.yml` | App entry point; XcodeGen spec for the signed bundle with Sparkle | macOS 14+ |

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
swift run FileCaddyApp
```

The real app bundle with Sparkle, via XcodeGen (a developer tool; users install nothing):

```bash
brew install xcodegen
```

```bash
xcodegen generate && open FileCaddy.xcodeproj
```

Release steps (signing, notarization, DMG, appcast, Dodo setup) are in [docs/RELEASING.md](docs/RELEASING.md).

## Try the tools from Terminal

```bash
swift build
```

```bash
swift run filecaddy list
```

```bash
swift run filecaddy run compress-video --fit-under discord ~/Movies/clip.mov
```

```bash
swift run filecaddy run heic-to-jpg --out ~/Desktop/jpgs ~/Pictures/iPhone
```

```bash
swift run filecaddy run compress-pdf --fit-under 5mb contract.pdf
```

```bash
swift run filecaddy rename --template "{date}-{n:3}" ~/Pictures/trip
```

`filecaddy info <tool>` prints a tool's presets and default options; any option can be overridden with `--set key=value`.

## AI apps and scripts

Every tool works from AI apps over MCP and from scripts, with the same guarantees (see
[docs/AI.md](docs/AI.md)). Settings › AI apps, or `filecaddy connect`, adds FileCaddy to Claude,
ChatGPT/Codex, Cursor, VS Code + Copilot, Windsurf, Zed, Gemini CLI, Claude Code and about 20 more.

```bash
swift run filecaddy describe compress-video --json
```

```bash
swift run filecaddy connect
```

## Tests

```bash
swift test
```

`FitCoreTests` run on Linux and macOS. `FitToolsTests` generate their own sample images, PDFs,
audio and video on the fly (no binary fixtures) and run on macOS. CI runs both on every push.
