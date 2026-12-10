import Foundation

// Vocal Remover's signal processing, in plain Swift so it is tested on Linux: centre-channel
// cancellation with the bass kept (mid/side), lining the isolated voice up with the original by
// cross-correlation, and taking it away from the original with a least-squares gain per block.

extension Biquad {
    /// Removes everything above `frequency` at 12 dB per octave (Butterworth with the default q).
    public static func lowPassSection(frequency: Double, q: Double = 0.7071, sampleRate: Double) -> Biquad {
        let w0 = 2 * Double.pi * frequency / sampleRate
        let cosw = cos(w0), alpha = sin(w0) / (2 * q)
        let a0 = 1 + alpha
        return Biquad(b0: (1 - cosw) / 2 / a0, b1: (1 - cosw) / a0, b2: (1 - cosw) / 2 / a0,
                      a1: -2 * cosw / a0, a2: (1 - alpha) / a0)
    }
}

/// The classic "karaoke" trick for stereo songs: the lead vocal is usually mixed dead centre (the
/// same in both channels), so the side signal (L − R) / 2 has none of it. The result is the side
/// signal in both channels (opposite polarity, so it stays wide), plus the centre below
/// `bassCutoff` so the kick and bass, also mixed centre, aren't lost with the voice.
public struct CentreCanceller: Sendable {
    public let sampleRate: Double
    public let bassCutoff: Double
    private var lowPass: BiquadChain?

    /// `bassCutoff` 0 takes the whole centre out, bass too.
    public init(sampleRate: Double, bassCutoff: Double = 150) {
        self.sampleRate = sampleRate
        self.bassCutoff = bassCutoff
        if bassCutoff > 0 {
            // Two Butterworth sections: a 24 dB/octave Linkwitz-Riley low-pass.
            let section = Biquad.lowPassSection(frequency: bassCutoff, sampleRate: sampleRate)
            lowPass = BiquadChain([section, section])
        }
    }

    /// One block of left and right samples in, the same length out. Mono blocks come back silent
    /// (a mono recording has nothing but centre), so callers check `isStereo` first.
    public mutating func process(_ block: [[Float]]) -> [[Float]] {
        guard block.count >= 2 else { return block.map { [Float](repeating: 0, count: $0.count) } }
        let left = block[0], right = block[1]
        let n = min(left.count, right.count)
        var mid = [Float](repeating: 0, count: n)
        var side = [Float](repeating: 0, count: n)
        for i in 0..<n {
            mid[i] = (left[i] + right[i]) * 0.5
            side[i] = (left[i] - right[i]) * 0.5
        }
        if lowPass != nil {
            lowPass!.process(&mid)
        } else {
            mid = [Float](repeating: 0, count: n)
        }
        var outLeft = [Float](repeating: 0, count: n)
        var outRight = [Float](repeating: 0, count: n)
        for i in 0..<n {
            outLeft[i] = side[i] + mid[i]
            outRight[i] = -side[i] + mid[i]
        }
        return [outLeft, outRight]
    }

    /// How much of the sound is in the sides rather than the centre: 0 for mono (or a stereo file
    /// whose channels are identical), about 1 for two unrelated channels.
    public static func stereoWidth(left: [Float], right: [Float]) -> Double {
        var mid = 0.0, side = 0.0
        for i in 0..<min(left.count, right.count) {
            let m = Double(left[i] + right[i]) * 0.5, s = Double(left[i] - right[i]) * 0.5
            mid += m * m
            side += s * s
        }
        guard mid + side > 0 else { return 0 }
        return side / max(mid, 1e-20)
    }
}

/// Lines two recordings of the same sound up: the lag at which they correlate best, worked out with
/// FFTs so long probes stay quick.
public enum SignalAlignment {
    /// The lag `k` in −maxLag…maxLag that maximises Σ reference[n] · delayed[n + k], and the normalised
    /// correlation there (−1…1). A positive lag means `delayed` runs `k` samples late.
    public static func bestLag(reference: [Float], delayed: [Float], maxLag: Int) -> (lag: Int, correlation: Double) {
        let count = min(reference.count, delayed.count)
        guard count > 0, maxLag >= 0 else { return (0, 0) }
        let size = FFTPlan.size(atLeast: count + maxLag + 1)
        guard let plan = FFTPlan(size: size) else { return (0, 0) }
        var ar = [Double](repeating: 0, count: size), ai = [Double](repeating: 0, count: size)
        var br = [Double](repeating: 0, count: size), bi = [Double](repeating: 0, count: size)
        var energyA = 0.0, energyB = 0.0
        for i in 0..<count {
            ar[i] = Double(reference[i])
            br[i] = Double(delayed[i])
            energyA += ar[i] * ar[i]
            energyB += br[i] * br[i]
        }
        guard energyA > 0, energyB > 0 else { return (0, 0) }
        plan.transform(&ar, &ai)
        plan.transform(&br, &bi)
        // conj(A) · B
        var cr = [Double](repeating: 0, count: size), ci = [Double](repeating: 0, count: size)
        for k in 0..<size {
            cr[k] = ar[k] * br[k] + ai[k] * bi[k]
            ci[k] = ar[k] * bi[k] - ai[k] * br[k]
        }
        plan.transform(&cr, &ci, inverse: true)
        var best = 0, bestValue = -Double.infinity
        for lag in -maxLag...maxLag {
            let v = cr[lag >= 0 ? lag : size + lag]
            if v > bestValue {
                bestValue = v
                best = lag
            }
        }
        return (best, bestValue / (energyA * energyB).squareRoot())
    }
}

/// Takes an estimate of the voice away from the original, block by block: in each block the voice
/// is scaled by the gain that removes the most of it (least squares, kept between 0 and
/// `maxGain`), with the gain ramped from one block to the next so there are no clicks.
public struct VocalSubtractor: Sendable {
    public let maxGain: Float
    private var gains: [Float]

    public init(channels: Int, maxGain: Float = 1.25) {
        self.maxGain = maxGain
        gains = [Float](repeating: 1, count: max(1, channels))
    }

    /// The least-squares gain for one block, or nil when the voice is silent there.
    public static func gain(original: [Float], vocal: [Float]) -> Float? {
        var dot = 0.0, energy = 0.0
        for i in 0..<min(original.count, vocal.count) {
            dot += Double(original[i]) * Double(vocal[i])
            energy += Double(vocal[i]) * Double(vocal[i])
        }
        guard energy > 1e-9 else { return nil }
        return Float(dot / energy)
    }

    /// `original` and `vocal` are lined-up blocks (one array per channel, the same length).
    public mutating func process(original: [[Float]], vocal: [[Float]]) -> [[Float]] {
        var out = original
        for c in 0..<original.count {
            let v = vocal[min(c, vocal.count - 1)]
            let n = min(original[c].count, v.count)
            guard n > 0 else { continue }
            let g = c < gains.count ? c : gains.count - 1
            let start = gains[g]
            let target = Self.gain(original: original[c], vocal: v).map { min(max($0, 0), maxGain) } ?? start
            for i in 0..<n {
                let t = Float(i + 1) / Float(n)
                out[c][i] = original[c][i] - (start + (target - start) * t) * v[i]
            }
            gains[g] = target
        }
        return out
    }
}

/// Which stems Vocal Remover saves.
public enum StemChoice: String, Codable, Sendable, CaseIterable {
    /// The backing track without the voice (karaoke).
    case instrumental
    /// The voice on its own.
    case vocals
    /// Both, as two files.
    case both

    public var wantsInstrumental: Bool { self != .vocals }
    public var wantsVocals: Bool { self != .instrumental }
}
