import Foundation

/// One part of a video to turn into a clip, in seconds from the start of the file.
public struct ClipRange: Sendable, Equatable, Codable {
    public var start: Double
    public var end: Double
    public var duration: Double { end - start }

    public init(start: Double, end: Double) {
        self.start = start
        self.end = end
    }
}

/// Which parts of a video Make Clips cuts out: typed ranges ("0:12-0:45, 1:30-2:10"), equal
/// chunks, or a default. Plain Foundation, so the rules are tested on every platform.
public enum ClipPlan {
    /// More clips than this from one video is almost certainly a typo ("every 1 second").
    public static let maxClips = 100
    /// Clips shorter than this aren't worth posting (and are usually a typo).
    public static let minLength = 1.0
    /// With nothing marked and no chunk length, the first this-many seconds become one clip.
    public static let defaultLength = 60.0
    /// A chunk remainder shorter than this joins the previous clip instead of becoming its own.
    public static let minTail = 3.0

    /// Parses "0:12-0:45, 1:30-2:10" (also "–", "—" or " to " between the times, and ";" or new
    /// lines between ranges). Times are anything `TimeCode` reads: "75", "1:15", "1m15s".
    public static func parse(_ text: String) throws -> [ClipRange] {
        let separators = CharacterSet(charactersIn: ",;\n")
        let pieces = text.components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var out: [ClipRange] = []
        for piece in pieces {
            let normalised = piece.replacingOccurrences(of: "–", with: "-")
                .replacingOccurrences(of: "—", with: "-")
                .replacingOccurrences(of: " to ", with: "-", options: .caseInsensitive)
            let parts = normalised.split(separator: "-", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else {
                throw ToolFailure("“\(piece)” isn't a clip.",
                                  suggestion: "Write each clip as start-end, like 0:12-0:45, and separate clips with commas.")
            }
            guard let start = TimeCode.parse(parts[0]) else {
                throw ToolFailure("“\(parts[0])” isn't a time.", suggestion: "Use seconds (75) or minutes:seconds (1:15).")
            }
            guard let end = TimeCode.parse(parts[1]) else {
                throw ToolFailure("“\(parts[1])” isn't a time.", suggestion: "Use seconds (75) or minutes:seconds (1:15).")
            }
            guard end > start else {
                throw ToolFailure("The clip “\(piece)” ends before it starts.", suggestion: "Write the earlier time first, like 0:12-0:45.")
            }
            guard end - start >= minLength else {
                throw ToolFailure("The clip “\(piece)” is shorter than a second.")
            }
            out.append(ClipRange(start: start, end: end))
        }
        guard out.count <= maxClips else {
            throw ToolFailure("That's \(out.count) clips; at most \(maxClips) can be made from one video.")
        }
        return out
    }

    /// The text form of ranges, as `parse` reads it back: "0:12-0:45, 1:30-2:10".
    public static func format(_ ranges: [ClipRange]) -> String {
        ranges.map { "\(TimeCode.format($0.start))-\(TimeCode.format($0.end))" }.joined(separator: ", ")
    }

    /// The whole video in clips of `length` seconds; a last piece under `minTail` joins the one before.
    public static func chunks(duration: Double, length: Double) -> [ClipRange] {
        guard duration > 0, length > 0 else { return [] }
        var out: [ClipRange] = []
        var start = 0.0
        while start < duration - 0.001 {
            var end = min(duration, start + length)
            if duration - end < minTail { end = duration }
            out.append(ClipRange(start: start, end: end))
            start = end
        }
        return out
    }

    /// The clips to make from a video of `duration` seconds: the typed `clips` when there are any,
    /// else `chunkSeconds`-long chunks of the whole video, else the first minute. Clips running past
    /// the end are shortened, and ones starting after it are left out, each with a note.
    public static func resolve(clips text: String, chunkSeconds: Int, duration: Double) throws -> (clips: [ClipRange], notes: [String]) {
        guard duration > 0.05 else { throw ToolFailure("This video has no playable length.") }
        let typed = try parse(text)
        var notes: [String] = []
        if typed.isEmpty {
            if chunkSeconds > 0 {
                guard Double(chunkSeconds) >= minLength else { throw ToolFailure("Each clip must be at least 1 second long.") }
                let made = chunks(duration: duration, length: Double(chunkSeconds))
                guard made.count <= maxClips else {
                    throw ToolFailure("That would make \(made.count) clips.", suggestion: "Choose a longer length for each clip.")
                }
                return (made, notes)
            }
            let end = min(duration, defaultLength)
            if duration > defaultLength + 0.5 {
                notes.append("No clips were marked, so this is the first \(TimeCode.format(end)). Mark clips on the timeline, or cut the whole video into parts.")
            }
            return ([ClipRange(start: 0, end: end)], notes)
        }
        var kept: [ClipRange] = []
        for (i, clip) in typed.enumerated() {
            let label = "Clip \(i + 1) (\(TimeCode.format(clip.start))-\(TimeCode.format(clip.end)))"
            if clip.start >= duration - 0.25 {
                notes.append("\(label) starts after the video ends (\(TimeCode.format(duration))), so it was left out.")
                continue
            }
            if clip.end > duration + 0.05 {
                notes.append("\(label) ran past the end of the video, so it stops at \(TimeCode.format(duration)).")
            }
            kept.append(ClipRange(start: clip.start, end: min(clip.end, duration)))
        }
        guard !kept.isEmpty else {
            throw ToolFailure("All the clips start after the end of the video (\(TimeCode.format(duration))).",
                              suggestion: "Mark clips within the video's length, or clear them to use the first minute.")
        }
        return (kept, notes)
    }
}

/// Where a vertical crop sits as a video plays when Make Clips follows faces: from face positions
/// sampled a few times a second to a smooth camera path. Each axis is handled on its own, in
/// fractions of the frame (0 = left/top, 1 = right/bottom). Pure, so the motion rules are unit-tested.
public enum ReframePath {
    /// A face (or other subject) box, in fractions of the frame, origin top-left.
    public struct Box: Sendable, Equatable {
        public var x: Double, y: Double, width: Double, height: Double
        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x; self.y = y; self.width = width; self.height = height
        }
        public var area: Double { width * height }
        public var centerX: Double { x + width / 2 }
        public var centerY: Double { y + height / 2 }
    }

    /// The subject's centre along one axis at a moment; nil when no face was found.
    public struct Sample: Sendable, Equatable {
        public var time: Double
        public var center: Double?
        public init(time: Double, center: Double?) {
            self.time = time
            self.center = center
        }
    }

    /// The crop window's centre along one axis at a moment.
    public struct Keyframe: Sendable, Equatable {
        public var time: Double
        public var center: Double
        public init(time: Double, center: Double) {
            self.time = time
            self.center = center
        }
    }

    public struct Motion: Sendable, Equatable {
        /// Movements of the subject smaller than this (fraction of the frame) don't move the crop.
        public var deadZone: Double = 0.06
        /// Seconds of positions averaged together, so the crop glides instead of twitching.
        public var smoothing: Double = 1.2
        /// Fastest the crop may pan, in frames per second (0.3 = a third of the frame width a second).
        public var maxSpeed: Double = 0.3
        public init() {}
    }

    /// Which face to follow: the biggest, unless the one followed until now is still nearly as big
    /// (so two people of similar size don't make the crop jump back and forth).
    public static func primary(_ faces: [Box], previous: (x: Double, y: Double)?) -> Box? {
        guard let largest = faces.max(by: { $0.area < $1.area }) else { return nil }
        guard let previous else { return largest }
        let nearest = faces.min { a, b in
            hypot(a.centerX - previous.x, a.centerY - previous.y) < hypot(b.centerX - previous.x, b.centerY - previous.y)
        }
        if let nearest, nearest.area >= largest.area * 0.6,
           hypot(nearest.centerX - previous.x, nearest.centerY - previous.y) < 0.2 {
            return nearest
        }
        return largest
    }

    /// A smooth path for a crop window `window` wide (fraction of the frame along this axis):
    /// gaps hold the last position (the first face found, or the middle, before any is seen), small
    /// movements are ignored, positions are averaged over `smoothing` seconds, panning is limited to
    /// `maxSpeed`, and the window never leaves the frame.
    public static func smooth(_ samples: [Sample], window: Double, motion: Motion = Motion()) -> [Keyframe] {
        let samples = samples.sorted { $0.time < $1.time }
        guard !samples.isEmpty else { return [] }
        let half = min(0.5, max(0, window) / 2)
        func clamp(_ v: Double) -> Double { min(1 - half, max(half, v)) }
        if window >= 0.999 || !samples.contains(where: { $0.center != nil }) {
            return samples.map { Keyframe(time: $0.time, center: clamp(0.5)) }
        }

        // 1. Fill gaps: hold the last seen position; before the first face, use the first one.
        let first = samples.first(where: { $0.center != nil })!.center!
        var filled: [Double] = []
        var last = first
        for s in samples {
            if let c = s.center { last = c }
            filled.append(clamp(last))
        }

        // 2. Dead zone: only move the target once the subject has moved far enough.
        var held: [Double] = []
        var anchor = filled[0]
        for v in filled {
            if abs(v - anchor) > motion.deadZone { anchor = v }
            held.append(anchor)
        }

        // 3. Average over a time window centred on each sample.
        let radius = max(0, motion.smoothing) / 2
        var averaged: [Double] = []
        var lo = 0, hi = 0
        var sum = 0.0
        for i in samples.indices {
            let t = samples[i].time
            while hi < samples.count && samples[hi].time <= t + radius { sum += held[hi]; hi += 1 }
            while lo < hi && samples[lo].time < t - radius { sum -= held[lo]; lo += 1 }
            averaged.append(hi > lo ? sum / Double(hi - lo) : held[i])
        }

        // 4. Limit how fast the crop pans, and keep it inside the frame.
        var out: [Keyframe] = []
        var position = clamp(averaged[0])
        for i in samples.indices {
            if i > 0 {
                let dt = max(0, samples[i].time - samples[i - 1].time)
                let step = motion.maxSpeed * dt
                position += min(step, max(-step, averaged[i] - position))
            }
            position = clamp(position)
            out.append(Keyframe(time: samples[i].time, center: position))
        }
        return out
    }

    /// The crop centre at `time`, straight-line between keyframes (held before the first and after the last).
    public static func value(at time: Double, in keyframes: [Keyframe]) -> Double {
        guard let first = keyframes.first, let lastFrame = keyframes.last else { return 0.5 }
        if time <= first.time { return first.center }
        if time >= lastFrame.time { return lastFrame.center }
        var lo = 0, hi = keyframes.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if keyframes[mid].time <= time { lo = mid } else { hi = mid }
        }
        let a = keyframes[lo], b = keyframes[hi]
        let span = b.time - a.time
        guard span > 0 else { return b.center }
        return a.center + (b.center - a.center) * (time - a.time) / span
    }
}
