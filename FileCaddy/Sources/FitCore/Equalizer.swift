import Foundation

/// Bass Boost & EQ: tone curves made of a few filter sections (Robert Bristow-Johnson's "Audio EQ
/// Cookbook" shelves and peaks), run with `BiquadChain` like Clean Up Audio's filters.
extension Biquad {
    /// Raises (or lowers) everything below `frequency` by `gainDB`, with a gentle slope.
    public static func lowShelf(frequency: Double, gainDB: Double, q: Double = 0.7071, sampleRate: Double) -> Biquad {
        let a = pow(10, gainDB / 40)
        let w0 = 2 * Double.pi * min(frequency, sampleRate * 0.45) / sampleRate
        let cosw = cos(w0), alpha = sin(w0) / (2 * q)
        let s = 2 * a.squareRoot() * alpha
        let a0 = (a + 1) + (a - 1) * cosw + s
        return Biquad(b0: a * ((a + 1) - (a - 1) * cosw + s) / a0,
                      b1: 2 * a * ((a - 1) - (a + 1) * cosw) / a0,
                      b2: a * ((a + 1) - (a - 1) * cosw - s) / a0,
                      a1: -2 * ((a - 1) + (a + 1) * cosw) / a0,
                      a2: ((a + 1) + (a - 1) * cosw - s) / a0)
    }

    /// Raises (or lowers) everything above `frequency` by `gainDB`.
    public static func highShelf(frequency: Double, gainDB: Double, q: Double = 0.7071, sampleRate: Double) -> Biquad {
        let a = pow(10, gainDB / 40)
        let w0 = 2 * Double.pi * min(frequency, sampleRate * 0.45) / sampleRate
        let cosw = cos(w0), alpha = sin(w0) / (2 * q)
        let s = 2 * a.squareRoot() * alpha
        let a0 = (a + 1) - (a - 1) * cosw + s
        return Biquad(b0: a * ((a + 1) + (a - 1) * cosw + s) / a0,
                      b1: -2 * a * ((a - 1) + (a + 1) * cosw) / a0,
                      b2: a * ((a + 1) + (a - 1) * cosw - s) / a0,
                      a1: 2 * ((a - 1) - (a + 1) * cosw) / a0,
                      a2: ((a + 1) - (a - 1) * cosw - s) / a0)
    }

    /// A bell around `frequency`: `gainDB` at the centre, fading out either side (wider for lower `q`).
    public static func peaking(frequency: Double, gainDB: Double, q: Double, sampleRate: Double) -> Biquad {
        let a = pow(10, gainDB / 40)
        let w0 = 2 * Double.pi * min(frequency, sampleRate * 0.45) / sampleRate
        let cosw = cos(w0), alpha = sin(w0) / (2 * q)
        let a0 = 1 + alpha / a
        return Biquad(b0: (1 + alpha * a) / a0, b1: -2 * cosw / a0, b2: (1 - alpha * a) / a0,
                      a1: -2 * cosw / a0, a2: (1 - alpha / a) / a0)
    }
}

public enum Equalizer {
    /// The tone curves the tool offers, named by what they're for.
    public enum Curve: String, Codable, Sendable, CaseIterable {
        /// Fuller, punchier low end.
        case bassBoost
        /// Brighter, crisper top.
        case trebleBoost
        /// Speech easier to follow: rumble and boom out, presence up.
        case voiceClarity
        /// For phone and laptop speakers: the deep bass they can't play is cut (so the rest can be
        /// louder without distorting) and the upper bass and presence they can play are lifted.
        case smallSpeakers
        /// Takes the edge off shrill, piercing or sibilant recordings.
        case reduceHarshness
        /// Bass, middle and treble set by hand.
        case custom

        public var title: String {
            switch self {
            case .bassBoost: return "Bass boost"
            case .trebleBoost: return "Treble boost"
            case .voiceClarity: return "Voice clarity"
            case .smallSpeakers: return "Phone or laptop speaker"
            case .reduceHarshness: return "Reduce harshness"
            case .custom: return "Custom"
            }
        }
    }

    public struct Band: Sendable, Equatable {
        public enum Kind: String, Sendable { case lowShelf, highShelf, peak, highPass }
        public var kind: Kind
        public var frequency: Double
        public var gainDB: Double
        public var q: Double

        public init(_ kind: Kind, _ frequency: Double, _ gainDB: Double = 0, q: Double = 0.7071) {
            self.kind = kind
            self.frequency = frequency
            self.gainDB = gainDB
            self.q = q
        }

        public func biquad(sampleRate: Double) -> Biquad? {
            switch kind {
            case .lowShelf:
                guard abs(gainDB) >= 0.05 else { return nil }
                return .lowShelf(frequency: frequency, gainDB: gainDB, q: q, sampleRate: sampleRate)
            case .highShelf:
                guard abs(gainDB) >= 0.05, frequency < sampleRate * 0.45 else { return nil }
                return .highShelf(frequency: frequency, gainDB: gainDB, q: q, sampleRate: sampleRate)
            case .peak:
                guard abs(gainDB) >= 0.05, frequency < sampleRate * 0.45 else { return nil }
                return .peaking(frequency: frequency, gainDB: gainDB, q: q, sampleRate: sampleRate)
            case .highPass:
                return .highPass(frequency: frequency, q: q, sampleRate: sampleRate)
            }
        }
    }

    /// Strength is a multiplier on the curve's boosts and cuts (high-pass filters stay as they are).
    public static let strengthRange = 0.25...2.0
    /// Bass, middle and treble for the custom curve, in dB.
    public static let customRange = -12.0...12.0

    /// The bands of a curve. `strength` scales the curve's gains; `bass`, `mid` and `treble` are the
    /// custom curve's gains in dB.
    public static func bands(_ curve: Curve, strength: Double = 1, bass: Double = 0, mid: Double = 0, treble: Double = 0) -> [Band] {
        let k = min(max(strength, strengthRange.lowerBound), strengthRange.upperBound)
        switch curve {
        case .bassBoost:
            return [Band(.lowShelf, 110, 7 * k, q: 0.7), Band(.peak, 300, -1.5 * k, q: 1.0)]
        case .trebleBoost:
            return [Band(.highShelf, 5_000, 6 * k, q: 0.7), Band(.peak, 2_500, 1 * k, q: 1.0)]
        case .voiceClarity:
            return [Band(.highPass, 80, q: 0.7071), Band(.peak, 250, -3 * k, q: 1.0),
                    Band(.peak, 3_000, 4 * k, q: 1.0), Band(.highShelf, 10_000, 2 * k, q: 0.7)]
        case .smallSpeakers:
            return [Band(.highPass, 110, q: 0.7071), Band(.peak, 300, 3 * k, q: 0.9),
                    Band(.peak, 2_500, 3 * k, q: 1.0)]
        case .reduceHarshness:
            return [Band(.peak, 3_500, -4 * k, q: 1.2), Band(.highShelf, 8_000, -3 * k, q: 0.7)]
        case .custom:
            let clamp = { (v: Double) in min(max(v, customRange.lowerBound), customRange.upperBound) }
            return [Band(.lowShelf, 120, clamp(bass), q: 0.7), Band(.peak, 1_000, clamp(mid), q: 0.8),
                    Band(.highShelf, 6_000, clamp(treble), q: 0.7)]
        }
    }

    /// The filter sections for `bands` at a sample rate (flat bands are left out).
    public static func sections(_ bands: [Band], sampleRate: Double) -> [Biquad] {
        bands.compactMap { $0.biquad(sampleRate: sampleRate) }
    }

    /// The change at `frequency`, in dB, of the sections together.
    public static func responseDB(_ sections: [Biquad], at frequency: Double, sampleRate: Double) -> Double {
        let m = sections.reduce(1.0) { $0 * $1.magnitude(at: frequency, sampleRate: sampleRate) }
        return Decibels.fromLinear(m)
    }

    /// The largest boost anywhere from 20 Hz to 20 kHz (or the Nyquist limit), in dB: how much
    /// louder the loudest part could get.
    public static func maxBoostDB(_ sections: [Biquad], sampleRate: Double) -> Double {
        var best = -Double.infinity
        var f = 20.0
        let top = min(20_000, sampleRate * 0.49)
        while f <= top {
            best = max(best, responseDB(sections, at: f, sampleRate: sampleRate))
            f *= 1.05
        }
        return best
    }

    /// "+7 dB bass, −1.5 dB at 300 Hz" for the result row.
    public static func describe(_ bands: [Band]) -> String {
        bands.compactMap { b -> String? in
            switch b.kind {
            case .highPass:
                return "below \(hz(b.frequency)) cut"
            case .lowShelf, .highShelf, .peak:
                guard abs(b.gainDB) >= 0.05 else { return nil }
                let where_: String
                switch b.kind {
                case .lowShelf: where_ = "below \(hz(b.frequency))"
                case .highShelf: where_ = "above \(hz(b.frequency))"
                default: where_ = "at \(hz(b.frequency))"
                }
                return "\(Decibels.formatChange(b.gainDB)) dB \(where_)"
            }
        }.joined(separator: ", ")
    }

    static func hz(_ f: Double) -> String {
        f >= 1_000 ? (f.truncatingRemainder(dividingBy: 1_000) == 0 ? "\(Int(f / 1_000)) kHz" : String(format: "%.1f kHz", f / 1_000)) : "\(Int(f)) Hz"
    }
}
