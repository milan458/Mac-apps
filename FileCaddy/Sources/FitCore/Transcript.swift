import Foundation

/// One recognised word with its time in the file.
public struct TranscriptWord: Sendable, Equatable, Codable {
    public var text: String
    public var start: Double
    public var duration: Double
    public var end: Double { start + duration }

    public init(text: String, start: Double, duration: Double) {
        self.text = text
        self.start = start
        self.duration = max(0, duration)
    }
}

/// Turns recognised words into subtitle cues and readable text (Transcribe). Plain Foundation,
/// so the layout rules are tested on every platform.
public enum Transcript {
    public struct Layout: Sendable, Equatable {
        /// Longest a cue stays on screen.
        public var maxDuration: Double = 6
        /// Most characters in a cue (two lines of at most 42).
        public var maxCharacters: Int = 80
        /// Characters per line before the cue is split over two lines.
        public var lineLength: Int = 42
        /// A silence this long starts a new cue.
        public var pause: Double = 0.8
        /// Shortest time a cue stays up (when the next one leaves room).
        public var minDuration: Double = 1.0
        /// Between words: " ", or "" for languages written without spaces.
        public var separator: String = " "

        public init() {}
    }

    /// Languages written without spaces between words.
    public static func separator(forLanguage code: String) -> String {
        let lang = code.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? ""
        return ["ja", "zh", "yue", "th", "lo", "km", "my"].contains(lang) ? "" : " "
    }

    public static func cues(from words: [TranscriptWord], layout: Layout = Layout()) -> [SubtitleCue] {
        let words = words.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.sorted { $0.start < $1.start }
        var groups: [[TranscriptWord]] = []
        var current: [TranscriptWord] = []
        func length(_ ws: [TranscriptWord]) -> Int { ws.map(\.text.count).reduce(0, +) + max(0, ws.count - 1) * layout.separator.count }

        for word in words {
            if let last = current.last, let first = current.first {
                let gap = word.start - last.end
                let tooLong = word.end - first.start > layout.maxDuration
                let tooWide = length(current + [word]) > layout.maxCharacters
                let sentenceEnded = endsSentence(last.text) && (last.end - first.start >= 1.5 || length(current) >= 30)
                if gap >= layout.pause || tooLong || tooWide || sentenceEnded {
                    groups.append(current)
                    current = []
                }
            }
            current.append(word)
        }
        if !current.isEmpty { groups.append(current) }

        var cues: [SubtitleCue] = groups.map { g in
            let text = g.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: layout.separator)
            return SubtitleCue(start: g[0].start, end: max(g[g.count - 1].end, g[0].start + 0.1), text: wrap(text, lineLength: layout.lineLength, separator: layout.separator))
        }
        // Give short cues time to be read, without running into the next one.
        for i in cues.indices where cues[i].end - cues[i].start < layout.minDuration {
            let limit = i + 1 < cues.count ? cues[i + 1].start : .infinity
            cues[i].end = max(cues[i].end, min(cues[i].start + layout.minDuration, limit))
        }
        return cues
    }

    static func endsSentence(_ word: String) -> Bool {
        guard let last = word.trimmingCharacters(in: .whitespaces).last else { return false }
        return ".?!。？！".contains(last)
    }

    /// Splits text over two lines at the space nearest the middle (preferring a split where both
    /// lines fit in `lineLength`), when it's longer than one line.
    public static func wrap(_ text: String, lineLength: Int = 42, separator: String = " ") -> String {
        guard text.count > lineLength, separator == " " else { return text }
        let chars = Array(text)
        let spaces = chars.indices.filter { $0 > 0 && $0 < chars.count - 1 && chars[$0] == " " }
        guard !spaces.isEmpty else { return text }
        let middle = Double(chars.count - 1) / 2
        func fits(_ i: Int) -> Bool { i <= lineLength && chars.count - i - 1 <= lineLength }
        let byMiddle = spaces.sorted { abs(Double($0) - middle) < abs(Double($1) - middle) }
        let cut = byMiddle.first(where: fits) ?? byMiddle[0]
        return String(chars[..<cut]) + "\n" + String(chars[(cut + 1)...])
    }

    /// The transcript as text: paragraphs split at long pauses, or one "[m:ss] text" line per cue.
    public static func text(_ cues: [SubtitleCue], timestamps: Bool, paragraphPause: Double = 2.0, separator: String = " ") -> String {
        func oneLine(_ s: String) -> String {
            s.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: separator)
        }
        if timestamps {
            return cues.map { "[\(TimeCode.format($0.start.rounded(.down)))] \(oneLine($0.text))" }.joined(separator: "\n") + (cues.isEmpty ? "" : "\n")
        }
        var paragraphs: [String] = []
        var current: [String] = []
        var lastEnd: Double?
        for cue in cues {
            if let end = lastEnd, cue.start - end >= paragraphPause, !current.isEmpty {
                paragraphs.append(current.joined(separator: separator))
                current = []
            }
            current.append(oneLine(cue.text))
            lastEnd = cue.end
        }
        if !current.isEmpty { paragraphs.append(current.joined(separator: separator)) }
        return paragraphs.joined(separator: "\n\n") + (paragraphs.isEmpty ? "" : "\n")
    }

    /// Where to cut long audio into pieces for the recogniser: the start of the quietest
    /// `window`-sample stretch between `lower` and `upper`, so cuts fall between words.
    public static func quietestPoint(in samples: [Float], lower: Int, upper: Int, window: Int) -> Int {
        let lo = max(0, lower), hi = min(samples.count, upper)
        let w = max(1, window)
        guard hi - lo > w else { return min(max(lo, hi), samples.count) }
        var best = lo
        var bestEnergy = Float.greatestFiniteMagnitude
        var i = lo
        while i + w <= hi {
            var energy: Float = 0
            for j in i..<(i + w) { energy += samples[j] * samples[j] }
            if energy < bestEnergy { bestEnergy = energy; best = i }
            i += w / 2 > 0 ? w / 2 : 1
        }
        return best + w / 2
    }

    /// Moves words from a piece's own clock onto the file's clock.
    public static func offset(_ words: [TranscriptWord], by seconds: Double) -> [TranscriptWord] {
        words.map { TranscriptWord(text: $0.text, start: $0.start + seconds, duration: $0.duration) }
    }
}
