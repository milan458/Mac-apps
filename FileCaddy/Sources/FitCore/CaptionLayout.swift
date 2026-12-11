import Foundation

/// A few words shown together as a burned-in caption (Make Clips), on one to three short lines.
public struct CaptionChunk: Sendable, Equatable {
    public var start: Double
    public var end: Double
    public var words: [TranscriptWord]
    /// How many words go on each line, top to bottom (adds up to `words.count`).
    public var lineWordCounts: [Int]

    public init(start: Double, end: Double, words: [TranscriptWord], lineWordCounts: [Int]) {
        self.start = start
        self.end = end
        self.words = words
        self.lineWordCounts = lineWordCounts
    }

    /// The words of each line, trimmed.
    public var lines: [[String]] {
        var out: [[String]] = []
        var i = 0
        for count in lineWordCounts {
            out.append(words[i..<min(words.count, i + count)].map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) })
            i += count
        }
        return out
    }

    public func text(separator: String = " ") -> String {
        lines.map { $0.joined(separator: separator) }.joined(separator: "\n")
    }

    /// Which word is being spoken at `time`: the last one that has started (nil before the first).
    public func activeWord(at time: Double) -> Int? {
        words.lastIndex { $0.start <= time + 0.01 }
    }
}

/// Short-video captions: a few words at a time, big, timed to the speech. Plain Foundation, so
/// the grouping rules are tested on every platform.
public enum CaptionLayout {
    public struct Style: Sendable, Equatable {
        /// Most words on screen at once.
        public var maxWords: Int = 6
        /// Characters per line before wrapping.
        public var lineLength: Int = 16
        /// Most lines in one caption.
        public var maxLines: Int = 2
        /// Longest one caption stays up.
        public var maxDuration: Double = 3.0
        /// A silence this long starts a new caption.
        public var pause: Double = 0.6
        /// Shortest time a caption stays up (when the next one leaves room).
        public var minDuration: Double = 0.6
        /// Gaps shorter than this between captions are closed, so captions don't flicker off and on.
        public var bridge: Double = 0.4
        /// Between words: " ", or "" for languages written without spaces.
        public var separator: String = " "

        public init() {}
    }

    /// Groups recognised words into captions.
    public static func chunks(_ words: [TranscriptWord], style: Style = Style()) -> [CaptionChunk] {
        let words = words.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.sorted { $0.start < $1.start }
        var groups: [[TranscriptWord]] = []
        var current: [TranscriptWord] = []
        for word in words {
            if let first = current.first, let last = current.last {
                let gap = word.start - last.end
                let tooMany = current.count + 1 > style.maxWords
                let tooLong = word.end - first.start > style.maxDuration
                let tooWide = wrap((current + [word]).map(\.text), lineLength: style.lineLength, separator: style.separator).count > style.maxLines
                let sentenceEnded = endsPhrase(last.text, strong: true)
                let pauseMark = endsPhrase(last.text, strong: false) && current.count >= 3
                if gap >= style.pause || tooMany || tooLong || tooWide || sentenceEnded || pauseMark {
                    groups.append(current)
                    current = []
                }
            }
            current.append(word)
        }
        if !current.isEmpty { groups.append(current) }

        var out: [CaptionChunk] = groups.map { g in
            CaptionChunk(start: g[0].start, end: max(g[g.count - 1].end, g[0].start + 0.1), words: g,
                         lineWordCounts: wrap(g.map(\.text), lineLength: style.lineLength, separator: style.separator))
        }
        for i in out.indices {
            let next = i + 1 < out.count ? out[i + 1].start : .infinity
            if next - out[i].end < style.bridge { out[i].end = max(out[i].end, next) }
            if out[i].end - out[i].start < style.minDuration {
                out[i].end = max(out[i].end, min(out[i].start + style.minDuration, next))
            }
        }
        return out
    }

    /// Words per line when `words` are wrapped greedily at `lineLength` characters. A word longer
    /// than a line gets a line of its own.
    public static func wrap(_ words: [String], lineLength: Int, separator: String = " ") -> [Int] {
        var counts: [Int] = []
        var count = 0
        var length = 0
        for word in words {
            let w = word.trimmingCharacters(in: .whitespacesAndNewlines).count
            if count > 0 && length + separator.count + w > lineLength {
                counts.append(count)
                count = 0
                length = 0
            }
            length += (count > 0 ? separator.count : 0) + w
            count += 1
        }
        if count > 0 { counts.append(count) }
        return counts
    }

    static func endsPhrase(_ word: String, strong: Bool) -> Bool {
        guard let last = word.trimmingCharacters(in: .whitespaces).last else { return false }
        return (strong ? ".?!。？！" : ",;:，、；").contains(last)
    }

    /// The words of a clip, moved onto the clip's own clock (0 = the clip's start). Words that
    /// overlap the clip's edges are kept and trimmed to fit.
    public static func words(_ words: [TranscriptWord], in range: ClipRange) -> [TranscriptWord] {
        words.compactMap { w in
            guard w.end > range.start + 0.05, w.start < range.end - 0.05 else { return nil }
            let start = max(w.start, range.start)
            let end = min(w.end, range.end)
            return TranscriptWord(text: w.text, start: start - range.start, duration: max(0.05, end - start))
        }
    }

    /// Words from subtitle cues (an .srt next to the video), each cue's time shared among its words
    /// by their length, so captions can be grouped the same way as recognised speech.
    public static func words(fromCues cues: [SubtitleCue], separator: String = " ") -> [TranscriptWord] {
        var out: [TranscriptWord] = []
        for cue in cues {
            let text = cue.text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            let pieces: [String]
            if separator.isEmpty {
                pieces = text.filter { !$0.isWhitespace }.map(String.init)
            } else {
                pieces = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            }
            guard !pieces.isEmpty, cue.end > cue.start else { continue }
            let total = Double(pieces.map { $0.count + 1 }.reduce(0, +))
            var t = cue.start
            for piece in pieces {
                let d = (cue.end - cue.start) * Double(piece.count + 1) / total
                out.append(TranscriptWord(text: piece, start: t, duration: d))
                t += d
            }
        }
        return out
    }
}
