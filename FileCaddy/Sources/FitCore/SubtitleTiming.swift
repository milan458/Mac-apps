import Foundation

/// Moving and stretching subtitle times (Shift Subtitle Timing).
public enum SubtitleTiming {
    /// A signed amount of time as people type it: "+1.5 s", "-2", "-00:00:02,500", "+250ms",
    /// "1m 5s", "−0:01.5". No sign means later.
    public static func parseOffset(_ text: String) -> Double? {
        var s = text.trimmingCharacters(in: .whitespaces).lowercased()
        var sign = 1.0
        if let first = s.first, first == "+" || first == "-" || first == "−" {
            if first != "+" { sign = -1 }
            s.removeFirst()
        }
        s = s.replacingOccurrences(of: " ", with: "")
        guard !s.isEmpty else { return nil }
        let value: Double?
        if s.hasSuffix("ms") {
            value = Double(s.dropLast(2).replacingOccurrences(of: ",", with: ".")).map { $0 / 1000 }
        } else if s.contains(":") {
            value = Subtitles.parseStamp(s)
        } else {
            var t = s.replacingOccurrences(of: ",", with: ".")
            if t.hasSuffix("sec") { t = String(t.dropLast(2)) }
            if t.hasSuffix("secs") { t = String(t.dropLast(3)) }
            value = TimeCode.parse(t)
        }
        guard let v = value, v.isFinite else { return nil }
        return sign * v
    }

    /// A point in the film ("00:01:02,500", "1:02.5", "62.5", "1m2.5s").
    public static func parseTime(_ text: String) -> Double? {
        let s = text.trimmingCharacters(in: .whitespaces)
        if s.contains(":") { return Subtitles.parseStamp(s) }
        return TimeCode.parse(s.replacingOccurrences(of: ",", with: "."))
    }

    /// The straight line through two sync points: cue at `fromA` should be at `toA`, and at `fromB` at `toB`.
    /// Returns nil when the points are the same moment or the result would run backwards.
    public static func linearMap(fromA: Double, toA: Double, fromB: Double, toB: Double) -> ((Double) -> Double)? {
        guard abs(fromB - fromA) > 0.001 else { return nil }
        let scale = (toB - toA) / (fromB - fromA)
        guard scale > 0, scale.isFinite else { return nil }
        return { t in toA + (t - fromA) * scale }
    }

    public struct Result: Sendable, Equatable {
        public var document: SubtitleDocument
        /// Cues that would have ended before 0:00 and were removed.
        public var removed: Int
        /// Cues whose start was pulled up to 0:00.
        public var clamped: Int
    }

    /// Applies `map` to cue times from cue number `fromCue` (1-based) onward. Cues that end up
    /// entirely before 0:00 are removed; cues that start before it start at 0:00.
    public static func apply(_ map: (Double) -> Double, to document: SubtitleDocument, fromCue: Int = 1) -> Result {
        var out = document
        var blocks: [SubtitleDocument.Block] = []
        var number = 0, removed = 0, clamped = 0
        for block in document.blocks {
            guard case .cue(var cue) = block else { blocks.append(block); continue }
            number += 1
            if number >= fromCue {
                let start = map(cue.start), end = map(cue.end)
                if end <= 0 { removed += 1; continue }
                if start < 0 { clamped += 1 }
                cue.start = max(0, start)
                cue.end = max(cue.start, end)
            }
            blocks.append(.cue(cue))
        }
        out.blocks = blocks
        return Result(document: out, removed: removed, clamped: clamped)
    }
}
