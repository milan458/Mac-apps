import Foundation

/// One encoded attempt during a fit-under search.
public struct FitCandidate: Sendable, Equatable {
    public let url: URL
    public let bytes: Int64
    /// The setting it was made with (quality, bitrate, scale…). Size must grow with it.
    public let parameter: Double

    public init(url: URL, bytes: Int64, parameter: Double) {
        self.url = url
        self.bytes = bytes
        self.parameter = parameter
    }

    public init(url: URL, parameter: Double) {
        self.init(url: url, bytes: ByteSize.of(url), parameter: parameter)
    }
}

public struct FitOutcome: Sendable {
    /// The largest attempt that fits, or (if nothing fit) the smallest attempt.
    public let best: FitCandidate
    public let fits: Bool
    public let attempts: Int

    public init(best: FitCandidate, fits: Bool, attempts: Int) {
        self.best = best
        self.fits = fits
        self.attempts = attempts
    }
}

/// The shared "Fit under X MB" engine (video, PDF, images, GIF).
///
/// Each attempt encodes from the original — never re-compresses a previous attempt — so quality
/// loss doesn't stack. The search keeps the highest-quality result that fits, stops early once a
/// result is within `closeEnough` of the limit, and deletes every attempt it doesn't return.
public enum FitUnderSearch {
    public static func run(
        limit: Int64,
        range: ClosedRange<Double>,
        initialGuess: Double? = nil,
        maxAttempts: Int = 6,
        closeEnough: Double = 0.90,
        encode: (Double) async throws -> FitCandidate,
        discard: (FitCandidate) -> Void = { try? FileManager.default.removeItem(at: $0.url) }
    ) async throws -> FitOutcome {
        precondition(limit > 0 && maxAttempts > 0)
        let lower = range.lowerBound, upper = range.upperBound
        func clamp(_ p: Double) -> Double { min(max(p, lower), upper) }

        var fit: FitCandidate?      // largest parameter known to fit
        var tooBig: FitCandidate?   // smallest parameter known not to fit
        var p = clamp(initialGuess ?? upper)
        var attempts = 0
        var tried = Set<Double>()

        do {
            while attempts < maxAttempts {
                try Task.checkCancellation()
                tried.insert(p)
                let c = try await encode(p)
                attempts += 1

                if c.bytes <= limit {
                    if let old = fit, old.parameter >= c.parameter { discard(c) } else { if let old = fit { discard(old) }; fit = c }
                    if c.bytes >= Int64(closeEnough * Double(limit)) || c.parameter >= upper { break }
                } else {
                    if let old = tooBig, old.parameter <= c.parameter { discard(c) } else { if let old = tooBig { discard(old) }; tooBig = c }
                    if c.parameter <= lower { break }
                }

                guard let nextP = nextParameter(fit: fit, tooBig: tooBig, limit: limit, lower: lower, upper: upper) else { break }
                let np = clamp(nextP)
                if tried.contains(np) { break }
                p = np
            }
        } catch {
            if let f = fit { discard(f) }
            if let t = tooBig { discard(t) }
            throw error
        }

        if let f = fit {
            if let t = tooBig { discard(t) }
            return FitOutcome(best: f, fits: true, attempts: attempts)
        }
        guard let t = tooBig else { throw ToolFailure("Couldn't make any attempt to fit the size limit.") }
        return FitOutcome(best: t, fits: false, attempts: attempts)
    }

    static func nextParameter(fit: FitCandidate?, tooBig: FitCandidate?, limit: Int64, lower: Double, upper: Double) -> Double? {
        let aim = Double(limit) * 0.96
        switch (fit, tooBig) {
        case let (f?, t?):
            let gap = t.parameter - f.parameter
            guard gap > (upper - lower) * 0.01 else { return nil }
            // Interpolate in log-size between the bracket ends, kept away from the edges.
            let lf = log(Double(max(f.bytes, 1))), lt = log(Double(max(t.bytes, 1)))
            var frac = lt > lf ? (log(aim) - lf) / (lt - lf) : 0.5
            frac = min(max(frac, 0.15), 0.85)
            return f.parameter + frac * gap
        case let (nil, t?):
            guard t.parameter > lower else { return nil }
            // Assume size scales with the distance from the lower bound.
            let ratio = aim / Double(max(t.bytes, 1))
            let p = lower + (t.parameter - lower) * ratio
            let next = p < t.parameter ? max(p, lower) : (lower + t.parameter) / 2
            // Close to the floor: try the floor itself, to learn whether the limit is reachable at all.
            return next - lower < (upper - lower) * 0.02 ? lower : next
        case let (f?, nil):
            guard f.parameter < upper else { return nil }
            let ratio = aim / Double(max(f.bytes, 1))
            let p = lower + (f.parameter - lower) * ratio
            let next = p > f.parameter ? min(p, upper) : (f.parameter + upper) / 2
            return upper - next < (upper - lower) * 0.02 ? upper : next
        case (nil, nil):
            return nil
        }
    }
}
