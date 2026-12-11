import Foundation

/// Reverse Video & Audio: the plain arithmetic of playing something backwards without holding it
/// all in memory. The picture is decoded a chunk at a time from the end (each chunk's frames go to
/// a temporary file on disk, then come back out last to first); the sound is read back from a
/// temporary file in blocks, from the end.
public enum ReversePlan {
    /// How much decoded picture a chunk may hold on disk at once.
    public static let chunkBudgetBytes = 512 * 1_024 * 1_024
    public static let minChunkFrames = 8
    public static let maxChunkFrames = 300

    /// Frames per chunk for frames of `frameBytes` each: as many as fit the budget, within limits.
    /// Bigger chunks mean fewer restarts of the decoder (each starts at the keyframe before it).
    public static func framesPerChunk(frameBytes: Int, budget: Int = chunkBudgetBytes) -> Int {
        guard frameBytes > 0 else { return maxChunkFrames }
        return min(maxChunkFrames, max(minChunkFrames, budget / frameBytes))
    }

    /// Time ranges (start, end) that cover `0..<duration` in chunks of `chunkSeconds`, last first.
    public static func chunks(duration: Double, chunkSeconds: Double) -> [(start: Double, end: Double)] {
        guard duration > 0, chunkSeconds > 0 else { return [] }
        let count = max(1, Int((duration / chunkSeconds).rounded(.up)))
        return (0..<count).reversed().map { k in
            let start = Double(k) * chunkSeconds
            return (start, k == count - 1 ? duration : min(duration, Double(k + 1) * chunkSeconds))
        }.filter { $0.end > $0.start }
    }

    /// Where each frame of a chunk lands in the reversed video, in the order they're written.
    ///
    /// `times` are the chunk's frame times in playing order; `following` is when the frame after
    /// the chunk starts (the end of the video for the last chunk); `total` is the video's length.
    /// A frame shown from t to its next frame's time t' plays, reversed, from total − t' to total − t,
    /// so the last frame comes first, at 0, and every frame keeps its own duration.
    public static func reversedTimes(_ times: [Double], following: Double, total: Double) -> [Double] {
        guard !times.isEmpty else { return [] }
        var out: [Double] = []
        out.reserveCapacity(times.count)
        for i in stride(from: times.count - 1, through: 0, by: -1) {
            let next = i + 1 < times.count ? times[i + 1] : following
            out.append(max(0, total - next))
        }
        return out
    }

    /// Blocks of `size` frames covering `0..<total`, last first, for reading sound backwards.
    public static func blocks(total: Int, size: Int) -> [Range<Int>] {
        guard total > 0, size > 0 else { return [] }
        var out: [Range<Int>] = []
        var end = total
        while end > 0 {
            let start = max(0, end - size)
            out.append(start..<end)
            end = start
        }
        return out
    }

    /// Interleaved samples (frames × channels) reversed frame by frame and split into one array
    /// per channel, so a block read from the end comes out ready to write.
    public static func reversedChannels(_ interleaved: [Float], channels: Int) -> [[Float]] {
        let ch = max(1, channels)
        let frames = interleaved.count / ch
        var out = [[Float]](repeating: [Float](repeating: 0, count: frames), count: ch)
        interleaved.withUnsafeBufferPointer { src in
            for c in 0..<ch {
                out[c].withUnsafeMutableBufferPointer { dst in
                    var s = (frames - 1) * ch + c
                    for f in 0..<frames {
                        dst[f] = src[s]
                        s -= ch
                    }
                }
            }
        }
        return out
    }
}

/// Change Pitch: semitones and cents to the amount Apple's time-pitch unit takes, and its words.
public enum PitchShift {
    public static let semitoneRange = -12...12
    public static let centRange = -100...100

    /// Total shift in cents (100 to a semitone, 1200 to an octave).
    public static func cents(semitones: Int, cents: Int) -> Int { semitones * 100 + cents }

    /// How much faster the sound vibrates: 2 for an octave up, 0.5 for an octave down.
    public static func ratio(cents: Int) -> Double { pow(2, Double(cents) / 1_200) }

    /// "up 2 semitones", "down an octave", "up 1 semitone and 30 cents".
    public static func describe(cents total: Int) -> String {
        guard total != 0 else { return "unchanged" }
        let direction = total > 0 ? "up" : "down"
        let size = abs(total)
        if size % 1_200 == 0 {
            let octaves = size / 1_200
            return "\(direction) \(octaves == 1 ? "an octave" : "\(octaves) octaves")"
        }
        let semis = size / 100, rest = size % 100
        var parts: [String] = []
        if semis > 0 { parts.append("\(semis) semitone\(semis == 1 ? "" : "s")") }
        if rest > 0 { parts.append("\(rest) cent\(rest == 1 ? "" : "s")") }
        return "\(direction) " + parts.joined(separator: " and ")
    }
}
