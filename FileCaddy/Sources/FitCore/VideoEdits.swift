import Foundation

/// Repeating a clip (Loop Video).
public enum LoopPlan {
    /// The lengths of the pieces to put one after another: whole copies of the clip, then the part
    /// of one more copy needed to reach `target`. With `times`, that many whole copies.
    /// Returns nil when there's nothing sensible to make.
    public static func pieces(clipLength: Double, times: Int? = nil, target: Double? = nil) -> [Double]? {
        guard clipLength > 0.01, clipLength.isFinite else { return nil }
        if let target {
            guard target > clipLength + 0.01, target.isFinite else { return nil }
            let whole = Int((target / clipLength).rounded(.down))
            var out = Array(repeating: clipLength, count: whole)
            let rest = target - Double(whole) * clipLength
            if rest > 0.05 { out.append(rest) }
            return out
        }
        guard let times, times >= 2 else { return nil }
        return Array(repeating: clipLength, count: times)
    }
}

/// Moving a video's sound against its picture (Fix Audio Sync).
public enum AudioSyncPlan {
    public struct Placement: Sendable, Equatable {
        /// Where in the original sound to start reading.
        public var sourceStart: Double
        /// Where in the result that sound begins (silence before it).
        public var outputStart: Double
        /// How much sound is used.
        public var duration: Double

        public init(sourceStart: Double, outputStart: Double, duration: Double) {
            self.sourceStart = sourceStart
            self.outputStart = outputStart
            self.duration = duration
        }
    }

    /// `offset` > 0 makes the sound play later (it was early), < 0 earlier. The result keeps the
    /// picture's length: sound pushed past the end is cut off, and the gap left at one end is silent.
    public static func placement(offset: Double, audioLength: Double, videoLength: Double) -> Placement? {
        guard audioLength > 0, videoLength > 0, offset.isFinite else { return nil }
        if offset >= 0 {
            let duration = min(audioLength, videoLength - offset)
            guard duration > 0.01 else { return nil }
            return Placement(sourceStart: 0, outputStart: offset, duration: duration)
        }
        let skip = -offset
        let duration = min(audioLength - skip, videoLength)
        guard duration > 0.01 else { return nil }
        return Placement(sourceStart: skip, outputStart: 0, duration: duration)
    }

    /// "0.2 s earlier", "1.5 s later", "250 ms later".
    public static func describe(_ offset: Double) -> String {
        let amount = abs(offset)
        let text: String
        if amount < 1 {
            text = "\(Int((amount * 1000).rounded())) ms"
        } else {
            text = String(format: "%g s", (amount * 1000).rounded() / 1000)
        }
        return "\(text) \(offset > 0 ? "later" : "earlier")"
    }
}
