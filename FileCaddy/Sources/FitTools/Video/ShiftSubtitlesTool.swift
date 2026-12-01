import Foundation
import FitCore

/// Fix subtitles that are early or late: move every cue by a fixed time (optionally from one cue
/// onward), line them up with two sync points, or correct a frame-rate mismatch. The file keeps
/// its format, cue ids, styles and notes; only the times change.
public struct ShiftSubtitlesTool: FileTool {
    public struct Options: ToolOptions {
        public enum Mode: String, Codable, Sendable, CaseIterable {
            /// Move cues by `offset`.
            case shift
            /// Cue `firstCue` starts at `firstTime`; with `lastTime`, cue `lastCue` starts there and
            /// everything between is stretched to match.
            case sync
            /// Stretch every time for subtitles made for a different frame rate.
            case frameRate
        }

        /// "<made for> → <video>" frame rates.
        public enum FrameRateChange: String, Codable, Sendable, CaseIterable {
            case from25to23976 = "25-23.976"
            case from23976to25 = "23.976-25"
            case from25to24 = "25-24"
            case from24to25 = "24-25"
            case from24to23976 = "24-23.976"
            case from23976to24 = "23.976-24"
            case from30to29_97 = "30-29.97"
            case from29_97to30 = "29.97-30"

            var rates: (from: Double, to: Double) {
                let parts = rawValue.split(separator: "-").compactMap { Double($0) }
                return (parts[0], parts[1])
            }

            /// Times grow by this factor: video at a lower rate plays the same frames for longer.
            var factor: Double { rates.from / rates.to }
        }

        public var mode: Mode = .shift
        /// How far to move: "+1.5 s" (later), "-00:00:02,500" (earlier), "250ms".
        public var offset: String = ""
        /// Shift only this cue and the ones after it (1 = all).
        public var fromCue: Int = 1
        public var firstCue: Int = 1
        /// Where `firstCue` should start, e.g. "00:00:12,300".
        public var firstTime: String = ""
        /// 0 = the last cue.
        public var lastCue: Int = 0
        /// Where `lastCue` should start. Empty = only move, don't stretch.
        public var lastTime: String = ""
        public var frameRate: FrameRateChange = .from25to23976

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func shift(_ s: String) -> Options { var o = Options(); o.offset = s; return o }
            var pal = Options(); pal.mode = .frameRate; pal.frameRate = .from25to23976
            var film = Options(); film.mode = .frameRate; film.frameRate = .from23976to25
            return [
                ToolPreset("1 second later", detail: "Subtitles appear too early", shift("+1 s")),
                ToolPreset("1 second earlier", detail: "Subtitles appear too late", shift("-1 s")),
                ToolPreset("25 to 23.976 fps", detail: "Drift: made for a European release", pal),
                ToolPreset("23.976 to 25 fps", detail: "Drift: made for a film-rate release", film),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "shift-subtitles",
        name: "Shift Subtitle Timing",
        summary: "Move SRT or VTT subtitles earlier or later, or fix subtitles that drift out of sync.",
        categories: [.video],
        accepts: [.other],
        keywords: ["subtitle delay", "sync subtitles", "subtitles out of sync", "srt", "vtt", "offset", "frame rate", "drift", "captions"],
        pickerRank: 72
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let doc = try SubtitleFiles.open(input, toolName: descriptor.name)
        let starts = doc.cues.map(\.start)
        let count = starts.count

        func cueIndex(_ number: Int, _ what: String) throws -> Int {
            guard number >= 1 && number <= count else {
                throw ToolFailure("There's no subtitle number \(number) for the \(what): “\(input.lastPathComponent)” has \(count).",
                                  suggestion: "Use a number from 1 to \(count).")
            }
            return number - 1
        }

        let map: (Double) -> Double
        var fromCue = 1
        let detail: String
        let suffix: String
        switch o.mode {
        case .shift:
            guard let offset = SubtitleTiming.parseOffset(o.offset) else {
                throw ToolFailure(o.offset.trimmingCharacters(in: .whitespaces).isEmpty
                                  ? "Enter how far to move the subtitles."
                                  : "“\(o.offset)” isn't a time FileCaddy understands.",
                                  suggestion: "For example +1.5 s (later), -2 s (earlier) or -00:00:02,500.")
            }
            guard abs(offset) >= 0.0005 else { throw ToolSkip("A shift of 0 seconds changes nothing.") }
            fromCue = try cueIndex(o.fromCue, "starting point") + 1
            map = { $0 + offset }
            detail = "Moved \(Self.describe(offset))" + (fromCue > 1 ? " from subtitle \(fromCue)" : "")
            suffix = "-shifted"
        case .sync:
            let a = try cueIndex(o.firstCue, "first sync point")
            guard let toA = SubtitleTiming.parseTime(o.firstTime) else {
                throw ToolFailure(o.firstTime.trimmingCharacters(in: .whitespaces).isEmpty
                                  ? "Enter when subtitle \(o.firstCue) should appear."
                                  : "“\(o.firstTime)” isn't a time FileCaddy understands.",
                                  suggestion: "Use the time from your video player, like 00:01:23,450 or 1:23.45.")
            }
            if o.lastTime.trimmingCharacters(in: .whitespaces).isEmpty {
                let offset = toA - starts[a]
                guard abs(offset) >= 0.0005 else { throw ToolSkip("Subtitle \(o.firstCue) already starts there.") }
                map = { $0 + offset }
                detail = "Moved \(Self.describe(offset))"
            } else {
                let b = try cueIndex(o.lastCue == 0 ? count : o.lastCue, "second sync point")
                guard let toB = SubtitleTiming.parseTime(o.lastTime) else {
                    throw ToolFailure("“\(o.lastTime)” isn't a time FileCaddy understands.",
                                      suggestion: "Use the time from your video player, like 01:32:10,000.")
                }
                guard let line = SubtitleTiming.linearMap(fromA: starts[a], toA: toA, fromB: starts[b], toB: toB) else {
                    throw ToolFailure("The two sync points don't work together.",
                                      suggestion: "Pick two different subtitles far apart, with the later one at the later time.")
                }
                map = line
                let stretch = (toB - toA) / (starts[b] - starts[a])
                detail = "Lined up with 2 sync points (×\(String(format: "%.4f", stretch)))"
            }
            suffix = "-synced"
        case .frameRate:
            let factor = o.frameRate.factor
            let rates = o.frameRate.rates
            map = { $0 * factor }
            detail = "Retimed from \(Self.rate(rates.from)) to \(Self.rate(rates.to)) fps"
            suffix = "-synced"
        }
        job.progress(0.5)

        let result = SubtitleTiming.apply(map, to: doc, fromCue: fromCue)
        guard result.document.cueCount > 0 else {
            throw ToolFailure("Every subtitle would end before the video starts, so nothing was saved.",
                              suggestion: "Check the direction: a minus sign makes subtitles earlier.")
        }
        var notes: [String] = []
        if result.removed > 0 {
            notes.append("\(result.removed) subtitle\(result.removed == 1 ? "" : "s") would have ended before 0:00 and \(result.removed == 1 ? "was" : "were") removed.")
        }
        if result.clamped > 0 {
            notes.append("\(result.clamped) subtitle\(result.clamped == 1 ? " now starts" : "s now start") at 0:00.")
        }
        let output = job.output(for: input, suffix: suffix)
        try SubtitleFiles.write(result.document.rendered(), to: output)
        return ToolProduct(file: output, notes: notes, detail: detail)
    }

    /// "1.5 s later", "2.25 s earlier".
    static func describe(_ offset: Double) -> String {
        let amount = abs(offset)
        let text = amount >= 60 ? TimeCode.format(amount) : String(format: "%g s", (amount * 1000).rounded() / 1000)
        return "\(text) \(offset > 0 ? "later" : "earlier")"
    }

    static func rate(_ r: Double) -> String { String(format: "%g", r) }
}
