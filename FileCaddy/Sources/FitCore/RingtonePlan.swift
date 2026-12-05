import Foundation

/// Where a ringtone starts and how long it is.
public enum RingtonePlan {
    /// iPhone ringtones play up to 40 seconds; text and alert tones up to 30.
    public static let maxSeconds = 40.0

    /// The start (in seconds) of the `length`-second stretch with the most sound, from one loudness
    /// value per second. Songs usually get going after the intro, so this lands on a chorus more
    /// often than the start does. Ties go to the earlier stretch.
    public static func liveliestStart(levels: [Double], length: Int) -> Int {
        guard length > 0, levels.count > length else { return 0 }
        var sum = levels[0..<length].reduce(0, +)
        var best = sum, bestStart = 0
        for start in 1...(levels.count - length) {
            sum += levels[start + length - 1] - levels[start - 1]
            if sum > best * 1.0001 { best = sum; bestStart = start }
        }
        return bestStart
    }

    /// The section to cut, clamped to the file: (start, length) in seconds.
    public static func section(start: Double?, seconds: Double, duration: Double, levels: [Double] = []) -> (start: Double, length: Double) {
        let length = min(max(1, seconds), maxSeconds, duration)
        let from: Double
        if let start {
            from = min(max(0, start), max(0, duration - length))
        } else {
            from = Double(liveliestStart(levels: levels, length: Int(length.rounded())))
        }
        return (from, min(length, duration - from))
    }
}
