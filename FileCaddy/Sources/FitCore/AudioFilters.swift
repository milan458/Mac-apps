import Foundation

/// One second-order filter section ("biquad"), normalised so a0 = 1. Clean Up Audio's rumble and
/// hum filters and the loudness meter's K-weighting are built from these.
public struct Biquad: Sendable, Equatable {
    public var b0: Double, b1: Double, b2: Double, a1: Double, a2: Double

    public init(b0: Double, b1: Double, b2: Double, a1: Double, a2: Double) {
        self.b0 = b0
        self.b1 = b1
        self.b2 = b2
        self.a1 = a1
        self.a2 = a2
    }

    /// Removes everything below `frequency` at 12 dB per octave (rumble, handling noise, wind).
    public static func highPass(frequency: Double, q: Double = 0.7071, sampleRate: Double) -> Biquad {
        let w0 = 2 * Double.pi * frequency / sampleRate
        let cosw = cos(w0), alpha = sin(w0) / (2 * q)
        let a0 = 1 + alpha
        return Biquad(b0: (1 + cosw) / 2 / a0, b1: -(1 + cosw) / a0, b2: (1 + cosw) / 2 / a0,
                      a1: -2 * cosw / a0, a2: (1 - alpha) / a0)
    }

    /// Cuts a narrow band around `frequency` (mains hum). Higher `q` is narrower.
    public static func notch(frequency: Double, q: Double, sampleRate: Double) -> Biquad {
        let w0 = 2 * Double.pi * frequency / sampleRate
        let cosw = cos(w0), alpha = sin(w0) / (2 * q)
        let a0 = 1 + alpha
        return Biquad(b0: 1 / a0, b1: -2 * cosw / a0, b2: 1 / a0, a1: -2 * cosw / a0, a2: (1 - alpha) / a0)
    }

    /// ITU-R BS.1770-4 K-weighting, first stage (the head's high shelf), designed for any sample rate.
    public static func kWeightingShelf(sampleRate: Double) -> Biquad {
        let f0 = 1681.974450955533, gain = 3.999843853973347, q = 0.7071752369554196
        let k = tan(Double.pi * f0 / sampleRate)
        let vh = pow(10, gain / 20), vb = pow(vh, 0.4996667741545416)
        let a0 = 1 + k / q + k * k
        return Biquad(b0: (vh + vb * k / q + k * k) / a0, b1: 2 * (k * k - vh) / a0, b2: (vh - vb * k / q + k * k) / a0,
                      a1: 2 * (k * k - 1) / a0, a2: (1 - k / q + k * k) / a0)
    }

    /// ITU-R BS.1770-4 K-weighting, second stage (the RLB high-pass).
    public static func kWeightingHighPass(sampleRate: Double) -> Biquad {
        let f0 = 38.13547087602444, q = 0.5003270373238773
        let k = tan(Double.pi * f0 / sampleRate)
        let a0 = 1 + k / q + k * k
        return Biquad(b0: 1, b1: -2, b2: 1, a1: 2 * (k * k - 1) / a0, a2: (1 - k / q + k * k) / a0)
    }

    /// How much the filter passes at `frequency` (1 = unchanged).
    public func magnitude(at frequency: Double, sampleRate: Double) -> Double {
        let w = 2 * Double.pi * frequency / sampleRate
        let nr = b0 + b1 * cos(w) + b2 * cos(2 * w), ni = -(b1 * sin(w) + b2 * sin(2 * w))
        let dr = 1 + a1 * cos(w) + a2 * cos(2 * w), di = -(a1 * sin(w) + a2 * sin(2 * w))
        return sqrt((nr * nr + ni * ni) / max(1e-300, dr * dr + di * di))
    }
}

/// Biquads in series for one channel, keeping their state from one block of samples to the next.
public struct BiquadChain: Sendable {
    public let sections: [Biquad]
    private var z1: [Double]
    private var z2: [Double]

    public init(_ sections: [Biquad]) {
        self.sections = sections
        z1 = [Double](repeating: 0, count: sections.count)
        z2 = [Double](repeating: 0, count: sections.count)
    }

    public var isEmpty: Bool { sections.isEmpty }

    /// Filters `samples` in place.
    public mutating func process(_ samples: inout [Float]) {
        guard !sections.isEmpty, !samples.isEmpty else { return }
        let count = sections.count
        let coefficients = sections
        var s1 = z1, s2 = z2
        samples.withUnsafeMutableBufferPointer { buffer in
            for i in 0..<buffer.count {
                var x = Double(buffer[i])
                for s in 0..<count {
                    let c = coefficients[s]
                    let y = c.b0 * x + s1[s]
                    s1[s] = c.b1 * x - c.a1 * y + s2[s]
                    s2[s] = c.b2 * x - c.a2 * y
                    x = y
                }
                buffer[i] = Float(x)
            }
        }
        // Keep the state out of the denormal range in long silences.
        for s in 0..<count {
            if abs(s1[s]) < 1e-25 { s1[s] = 0 }
            if abs(s2[s]) < 1e-25 { s2[s] = 0 }
        }
        z1 = s1
        z2 = s2
    }
}

/// Mains hum: 50 Hz (Europe, Asia, Africa, Australia) or 60 Hz (the Americas, parts of Asia).
public enum HumFrequency: Double, Sendable, Codable, CaseIterable {
    case hz50 = 50, hz60 = 60

    /// Notch filters for the hum and its harmonics below `limit` × the sample rate.
    public func notches(sampleRate: Double, harmonics: Int = 8, q: Double = 30) -> [Biquad] {
        (1...max(1, harmonics)).compactMap { h -> Biquad? in
            let f = rawValue * Double(h)
            guard f < sampleRate * 0.45 else { return nil }
            return Biquad.notch(frequency: f, q: q, sampleRate: sampleRate)
        }
    }

    public var label: String { self == .hz50 ? "50 Hz" : "60 Hz" }
}

/// Listens for mains hum: compares the level at 50 Hz and 60 Hz and their harmonics with the level
/// just beside them, one Hann-windowed second at a time (Goertzel), summed over the blocks.
public struct HumDetector: Sendable {
    public let sampleRate: Double
    private let blockLength: Int
    private let window: [Float]
    private var block: [Float] = []
    private var energy: [HumFrequency: (hum: Double, beside: Double)] = [.hz50: (0, 0), .hz60: (0, 0)]
    public private(set) var blocks = 0

    static let harmonics = 6
    static let offset = 4.0
    /// Hum must be this many times stronger than the level beside it (about 8 dB).
    static let ratio = 6.0

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
        let length = max(64, Int(sampleRate.rounded()))
        blockLength = length
        window = (0..<length).map { i -> Float in
            let phase: Double = 2 * Double.pi * Double(i) / Double(length)
            return Float(0.5 - 0.5 * cos(phase))
        }
        block.reserveCapacity(blockLength)
    }

    /// Feeds mono samples.
    public mutating func process(_ samples: [Float]) {
        var index = 0
        while index < samples.count {
            let take = min(blockLength - block.count, samples.count - index)
            block.append(contentsOf: samples[index..<(index + take)])
            index += take
            if block.count == blockLength {
                analyse()
                block.removeAll(keepingCapacity: true)
            }
        }
    }

    private mutating func analyse() {
        var windowed = block
        for i in 0..<windowed.count { windowed[i] *= window[i] }
        for base in HumFrequency.allCases {
            var hum = 0.0, beside = 0.0
            for h in 1...Self.harmonics {
                let f = base.rawValue * Double(h)
                guard f + Self.offset < sampleRate / 2 else { continue }
                hum += Self.goertzel(windowed, frequency: f, sampleRate: sampleRate)
                beside += (Self.goertzel(windowed, frequency: f - Self.offset, sampleRate: sampleRate)
                    + Self.goertzel(windowed, frequency: f + Self.offset, sampleRate: sampleRate)) / 2
            }
            let old = energy[base] ?? (0, 0)
            energy[base] = (old.hum + hum, old.beside + beside)
        }
        blocks += 1
    }

    /// Power at one frequency.
    static func goertzel(_ x: [Float], frequency: Double, sampleRate: Double) -> Double {
        let coefficient = 2 * cos(2 * Double.pi * frequency / sampleRate)
        var s1 = 0.0, s2 = 0.0
        for v in x {
            let s0 = Double(v) + coefficient * s1 - s2
            s2 = s1
            s1 = s0
        }
        return max(0, s1 * s1 + s2 * s2 - coefficient * s1 * s2)
    }

    /// How many times stronger each hum is than the sound beside it.
    public func strength(_ hum: HumFrequency) -> Double {
        guard let e = energy[hum], e.hum > 0 else { return 0 }
        return e.hum / max(e.beside, 1e-20)
    }

    /// The hum heard, if any (needs at least one second of sound).
    public var detected: HumFrequency? {
        guard blocks > 0 else { return nil }
        let best = HumFrequency.allCases.max { strength($0) < strength($1) } ?? .hz50
        let other: HumFrequency = best == .hz50 ? .hz60 : .hz50
        let level = energy[best]?.hum ?? 0
        // Ignore digital silence and anything too faint to hear.
        guard level / Double(blocks) > 1e-7, strength(best) >= Self.ratio, strength(best) > strength(other) * 1.5 else { return nil }
        return best
    }
}
