import Foundation

/// A stretch of a recording, in seconds from its start.
public struct AudioSpan: Sendable, Equatable, Codable {
    public var start: Double
    public var end: Double
    public var duration: Double { end - start }

    public init(start: Double, end: Double) {
        self.start = start
        self.end = end
    }
}

/// Finds pauses: runs of 20 ms windows whose level (the loudest channel's RMS) stays under a
/// threshold for at least `minimumLength`. Feed blocks of samples, then call `finish()`.
public struct SilenceDetector: Sendable {
    public let sampleRate: Double
    public let threshold: Double
    public let minimumLength: Double
    private let windowLength: Int
    private let limit: Double
    private var sums: [Double] = []
    private var filled = 0
    private var windowIndex = 0
    private var runStart: Int?
    public private(set) var silences: [AudioSpan] = []
    private var frames = 0

    /// `threshold` in dBFS (−40 is a quiet room), `minimumLength` in seconds.
    public init(sampleRate: Double, threshold: Double, minimumLength: Double, window: Double = 0.02) {
        self.sampleRate = sampleRate
        self.threshold = threshold
        self.minimumLength = minimumLength
        windowLength = max(1, Int((sampleRate * window).rounded()))
        // Mean square of a window at the threshold.
        limit = pow(10, threshold / 10)
    }

    public mutating func process(_ input: [[Float]]) {
        guard let length = input.first?.count, length > 0 else { return }
        if sums.count != input.count { sums = [Double](repeating: 0, count: input.count) }
        var index = 0
        while index < length {
            let take = min(windowLength - filled, length - index)
            for c in 0..<input.count {
                var sum = 0.0
                input[c].withUnsafeBufferPointer { b in
                    for i in index..<(index + take) { sum += Double(b[i]) * Double(b[i]) }
                }
                sums[c] += sum
            }
            filled += take
            index += take
            frames += take
            if filled == windowLength { closeWindow(length: windowLength) }
        }
    }

    private mutating func closeWindow(length: Int) {
        let loudest = (sums.max() ?? 0) / Double(max(1, length))
        if loudest < limit {
            if runStart == nil { runStart = windowIndex }
        } else {
            endRun(at: windowIndex)
        }
        windowIndex += 1
        for c in 0..<sums.count { sums[c] = 0 }
        filled = 0
    }

    private mutating func endRun(at window: Int) {
        guard let start = runStart else { return }
        runStart = nil
        let a = Double(start * windowLength) / sampleRate
        let b = min(Double(window * windowLength), Double(frames)) / sampleRate
        if b - a >= minimumLength - 1e-9 { silences.append(AudioSpan(start: a, end: b)) }
    }

    /// Closes the last pause and returns every pause found, in order.
    public mutating func finish() -> [AudioSpan] {
        if filled > 0 { closeWindow(length: filled) }
        endRun(at: windowIndex)
        return silences
    }
}

/// What Remove Silences keeps and where Split Audio cuts.
public enum SilencePlan {
    /// Shortest piece worth keeping or removing.
    static let sliver = 0.01

    /// The parts to keep when every pause is cut down so that only `padding` seconds remain on each
    /// side of the cut. Pauses at the very start or end are trimmed to `padding`.
    public static func keptRanges(duration: Double, silences: [AudioSpan], padding: Double) -> [AudioSpan] {
        let pad = max(0, padding)
        var removed: [AudioSpan] = []
        for s in silences {
            let atStart = s.start <= sliver
            let atEnd = s.end >= duration - sliver
            let span: AudioSpan
            switch (atStart, atEnd) {
            case (true, true): span = AudioSpan(start: 0, end: duration)
            case (true, false): span = AudioSpan(start: 0, end: s.end - pad)
            case (false, true): span = AudioSpan(start: s.start + pad, end: duration)
            case (false, false): span = AudioSpan(start: s.start + pad, end: s.end - pad)
            }
            if span.duration > sliver { removed.append(span) }
        }
        var kept: [AudioSpan] = []
        var cursor = 0.0
        for r in removed.sorted(by: { $0.start < $1.start }) {
            if r.start - cursor > sliver { kept.append(AudioSpan(start: cursor, end: r.start)) }
            cursor = max(cursor, r.end)
        }
        if duration - cursor > sliver { kept.append(AudioSpan(start: cursor, end: duration)) }
        return kept
    }

    /// Cut points in the middle of each pause, skipping pauses at the very start or end and any cut
    /// that would leave a part shorter than `minimumPart` seconds.
    public static func cuts(duration: Double, silences: [AudioSpan], minimumPart: Double) -> [Double] {
        var out: [Double] = []
        var last = 0.0
        for s in silences where s.start > sliver && s.end < duration - sliver {
            let c = (s.start + s.end) / 2
            if c - last >= minimumPart && duration - c >= minimumPart {
                out.append(c)
                last = c
            }
        }
        return out
    }
}

/// Part boundaries for Split Audio.
public enum SplitPlan {
    /// More parts than this is almost certainly a typo ("every 1 second").
    public static let maxParts = 500
    /// A remainder shorter than this joins the previous part instead of becoming its own file.
    public static let minTail = 2.0

    /// Parts of `partLength` seconds; a remainder under `minTail` joins the last part.
    public static func byLength(duration: Double, partLength: Double) -> [AudioSpan] {
        guard partLength > 0, duration > 0 else { return [] }
        var out: [AudioSpan] = []
        var start = 0.0
        while start < duration - 0.001 {
            var end = min(duration, start + partLength)
            if duration - end < minTail { end = duration }
            out.append(AudioSpan(start: start, end: end))
            start = end
        }
        return out
    }

    /// `parts` equal parts, with exact boundaries so nothing is lost to rounding.
    public static func equal(duration: Double, parts: Int) -> [AudioSpan] {
        guard parts > 0, duration > 0 else { return [] }
        let n = Double(parts)
        return (0..<parts).map { i -> AudioSpan in
            let start: Double = duration * Double(i) / n
            let end: Double = i == parts - 1 ? duration : duration * Double(i + 1) / n
            return AudioSpan(start: start, end: end)
        }
    }

    /// Parts between the cut points.
    public static func between(cuts: [Double], duration: Double) -> [AudioSpan] {
        var out: [AudioSpan] = []
        var start = 0.0
        for c in cuts.sorted() where c > start && c < duration {
            out.append(AudioSpan(start: start, end: c))
            start = c
        }
        if duration > start { out.append(AudioSpan(start: start, end: duration)) }
        return out
    }
}
