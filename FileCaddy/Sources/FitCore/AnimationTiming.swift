import Foundation

/// Frame timing for animated GIF and WebP files turned into video (GIF to Video).
public enum AnimationTiming {
    /// Delays this short (or missing) are shown at 0.1 s by browsers, so a GIF that says "0" plays
    /// at the speed people are used to seeing it.
    public static let shortestHonouredDelay = 0.02
    public static let defaultDelay = 0.1

    /// The delay each frame is shown for, as a browser would play it.
    public static func normalised(_ delays: [Double?]) -> [Double] {
        delays.map { d in
            guard let d, d.isFinite, d >= shortestHonouredDelay else { return defaultDelay }
            return d
        }
    }

    /// Where each frame starts, in whole milliseconds, over `loops` plays, plus the total length.
    /// Rounding is done on the running total so long animations don't drift.
    public static func schedule(_ delays: [Double], loops: Int = 1) -> (starts: [Int], total: Int) {
        var starts: [Int] = []
        var elapsed = 0.0
        for _ in 0..<max(1, loops) {
            for d in delays {
                starts.append(Int((elapsed * 1000).rounded()))
                elapsed += d
            }
        }
        return (starts, Int((elapsed * 1000).rounded()))
    }

    /// Average frames a second, for choosing a bitrate (at least 1).
    public static func averageRate(_ delays: [Double]) -> Double {
        let total = delays.reduce(0, +)
        guard total > 0 else { return 10 }
        return max(1, Double(delays.count) / total)
    }

    /// Video encoders need even sizes, and players and sites dislike tiny videos, so small
    /// animations (pixel art, emoji) are enlarged by a whole number, keeping their pixels sharp.
    /// Returns the output size and the scale used.
    public static func videoSize(width: Int, height: Int, minimumSide: Int = 320, maximumSide: Int = 3840) -> (width: Int, height: Int, scale: Double) {
        let w = max(1, width), h = max(1, height)
        var scale = 1.0
        let longest = max(w, h)
        if longest < minimumSide {
            scale = Double(min(8, max(1, Int((Double(minimumSide) / Double(longest)).rounded(.up)))))
        } else if longest > maximumSide {
            scale = Double(maximumSide) / Double(longest)
        }
        func even(_ v: Double) -> Int { max(2, Int((v / 2).rounded()) * 2) }
        return (even(Double(w) * scale), even(Double(h) * scale), scale)
    }
}
