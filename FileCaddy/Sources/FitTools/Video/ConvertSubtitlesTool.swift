import Foundation
import FitCore

/// SRT ↔ WebVTT, or subtitles to plain text. Subtitle files aren't media, so they arrive as
/// `FileKind.other`; anything that isn't .srt or .vtt is skipped with a reason.
public struct ConvertSubtitlesTool: FileTool {
    public struct Options: ToolOptions {
        public enum Target: String, Codable, Sendable, CaseIterable {
            /// SRT becomes WebVTT, WebVTT becomes SRT.
            case auto
            case srt, vtt, txt
        }

        public var format: Target = .auto

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func f(_ t: Target) -> Options { var o = Options(); o.format = t; return o }
            return [
                ToolPreset("SRT", detail: "Plays in most video players and editors", f(.srt)),
                ToolPreset("WebVTT", detail: "For web video and HTML5 players", f(.vtt)),
                ToolPreset("Plain text", detail: "Just the words, no times", f(.txt)),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "convert-subtitles",
        name: "Convert Subtitles",
        summary: "Turn SRT subtitles into WebVTT and back, or into plain text.",
        categories: [.video],
        accepts: [.other],
        keywords: ["srt", "vtt", "webvtt", "captions", "srt to vtt", "vtt to srt", "subtitles to text", "closed captions"],
        pickerRank: 70
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let input = job.input
        let doc = try SubtitleFiles.open(input, toolName: descriptor.name)
        job.progress(0.5)

        let text: String
        let ext: String
        let targetTitle: String
        var notes: [String] = []
        switch job.options.format {
        case .txt:
            text = doc.plainText()
            ext = "txt"
            targetTitle = "plain text"
        case .auto, .srt, .vtt:
            let target: SubtitleFormat
            switch job.options.format {
            case .srt: target = .srt
            case .vtt: target = .vtt
            default: target = doc.format == .srt ? .vtt : .srt
            }
            if target == doc.format {
                throw ToolSkip("Already \(target.title), so nothing needed doing.")
            }
            text = doc.converted(to: target)
            ext = target.fileExtension
            targetTitle = target.title
            let extras = doc.blocks.contains { block in
                if case .other(let raw) = block { return !raw.hasPrefix("WEBVTT") }
                return false
            }
            if target == .srt && extras {
                notes.append("Styles and notes were left out: SRT can't hold them.")
            }
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ToolFailure("“\(input.lastPathComponent)” has subtitles but no words in them.")
        }
        let output = job.output(for: input, suffix: "", ext: ext)
        try SubtitleFiles.write(text, to: output)
        let count = doc.cueCount
        return ToolProduct(file: output, notes: notes,
                           detail: "\(doc.format.title) → \(targetTitle) · \(count) subtitle\(count == 1 ? "" : "s")")
    }
}

/// Reading and writing subtitle files for the subtitle tools.
enum SubtitleFiles {
    static let extensions: Set<String> = ["srt", "vtt"]

    /// Opens an .srt or .vtt file, or skips anything else with a reason that says what works.
    static func open(_ url: URL, toolName: String) throws -> SubtitleDocument {
        guard extensions.contains(url.pathExtension.lowercased()) else {
            throw ToolSkip("“\(url.lastPathComponent)” isn't a subtitle file. \(toolName) works on .srt and .vtt files.")
        }
        return try SubtitleDocument.read(url)
    }

    /// UTF-8, which every player reads.
    static func write(_ text: String, to url: URL) throws {
        do {
            try Data(text.utf8).write(to: url, options: .atomic)
        } catch {
            throw ToolFailure("Couldn't write “\(url.lastPathComponent)”: \(error.localizedDescription)")
        }
    }
}
