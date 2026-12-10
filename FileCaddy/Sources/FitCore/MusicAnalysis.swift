import Foundation

// BPM & Key Finder's analysis: tempo from an onset envelope and its autocorrelation, key from a
// chroma vector matched against the Krumhansl-Schmuckler key profiles. Plain Swift (FFTPlan), so
// it is tested on Linux with synthetic click tracks and chords.

/// A tempo reading.
public struct TempoEstimate: Sendable, Equatable {
    /// Beats per minute, 60…200.
    public var bpm: Double
    /// 0…1: how clearly one beat length stands out.
    public var confidence: Double
    /// Half or double the tempo, when that is in range too: what someone counting the other way would say.
    public var alternative: Double?

    public init(bpm: Double, confidence: Double, alternative: Double?) {
        self.bpm = bpm
        self.confidence = confidence
        self.alternative = alternative
    }

    /// "128", or "127.5" when it's clearly between two whole numbers.
    public var text: String { Self.format(bpm) }

    public static func format(_ bpm: Double) -> String {
        let rounded = (bpm * 10).rounded() / 10
        let whole = rounded.rounded()
        return abs(rounded - whole) < 0.25 ? String(Int(whole)) : String(format: "%.1f", rounded)
    }

    /// "High", "Medium" or "Low".
    public var confidenceLabel: String { confidence >= 0.6 ? "High" : confidence >= 0.3 ? "Medium" : "Low" }
}

/// Finds the tempo of mono audio fed in blocks. Spectral flux (log-compressed magnitudes, positive
/// changes summed) every ~12 ms, then the autocorrelation of that envelope, scored over beat lengths
/// for 60–200 BPM with its multiples (so the beat, not a fill, wins) and a gentle preference for
/// tempos near 120. When half the beat length is about as strong, the faster reading is taken.
public struct TempoDetector: Sendable {
    public static let minBPM = 60.0
    public static let maxBPM = 200.0

    public let sampleRate: Double
    let frameSize: Int
    let hop: Int
    private let plan: FFTPlan
    private let window: [Float]
    private let binLimit: Int
    private var pending: [Float] = []
    private var previous: [Double]?
    /// Onset strength, one value per hop.
    public private(set) var envelope: [Double] = []

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
        frameSize = sampleRate <= 24_000 ? 1_024 : 2_048
        hop = frameSize / 4
        plan = FFTPlan(size: frameSize)!
        window = FFTPlan.hann(frameSize)
        binLimit = max(8, min(frameSize / 2, Int(8_000 / sampleRate * Double(frameSize))))
    }

    /// Envelope values per second.
    public var framesPerSecond: Double { sampleRate / Double(hop) }

    /// Seconds of sound analysed so far.
    public var seconds: Double { Double(envelope.count) / framesPerSecond }

    public mutating func process(_ samples: [Float]) {
        pending.append(contentsOf: samples)
        var start = 0
        var frame = [Float](repeating: 0, count: frameSize)
        while pending.count - start >= frameSize {
            for i in 0..<frameSize { frame[i] = pending[start + i] * window[i] }
            let magnitudes = plan.magnitudes(frame)
            var compressed = [Double](repeating: 0, count: binLimit)
            for k in 0..<binLimit { compressed[k] = log1p(magnitudes[k]) }
            if let previous {
                var flux = 0.0
                for k in 0..<binLimit {
                    let d = compressed[k] - previous[k]
                    if d > 0 { flux += d }
                }
                envelope.append(flux)
            } else {
                envelope.append(0)
            }
            previous = compressed
            start += hop
        }
        if start > 0 { pending.removeFirst(start) }
    }

    /// The tempo, or nil when there's too little sound (under about 6 seconds) or no beat at all.
    public func estimate() -> TempoEstimate? {
        let fps = framesPerSecond
        let n = envelope.count
        guard n > Int(fps * 6) else { return nil }

        // Remove the slow level (a moving average over a second) so only onsets remain.
        let w = max(1, Int(fps * 0.5))
        var sums = [Double](repeating: 0, count: n + 1)
        for i in 0..<n { sums[i + 1] = sums[i] + envelope[i] }
        var e = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let a = max(0, i - w), b = min(n, i + w + 1)
            e[i] = max(0, envelope[i] - (sums[b] - sums[a]) / Double(b - a))
        }

        let maxLag = min(n - 1, Int(60 / Self.minBPM * fps * 4) + 2)
        guard maxLag > Int(60 / Self.maxBPM * fps) + 2 else { return nil }
        var r = [Double](repeating: 0, count: maxLag + 1)
        e.withUnsafeBufferPointer { p in
            for lag in 0...maxLag {
                var s = 0.0
                for i in 0..<(n - lag) { s += p[i] * p[i + lag] }
                r[lag] = s / Double(n - lag)
            }
        }
        guard r[0] > 1e-12 else { return nil }
        let r0 = r[0]
        for i in 0...maxLag { r[i] /= r0 }

        func at(_ lag: Double) -> Double {
            let i = Int(lag.rounded(.down))
            guard i >= 0, i + 1 <= maxLag else { return 0 }
            let f = lag - Double(i)
            return r[i] * (1 - f) + r[i + 1] * f
        }
        func score(_ lag: Double) -> Double {
            (at(lag) + at(lag * 2) / 2 + at(lag * 3) / 3 + at(lag * 4) / 4) / 2.083_333
        }
        func prior(_ bpm: Double) -> Double {
            let octaves = log2(bpm / 120) / 1.5
            return exp(-0.5 * octaves * octaves)
        }

        let shortest = fps * 60 / Self.maxBPM, longest = fps * 60 / Self.minBPM
        var bestLag = shortest, bestScore = -Double.infinity
        var scores: [Double] = []
        var lag = shortest
        while lag <= longest {
            let s = score(lag) * prior(fps * 60 / lag)
            scores.append(s)
            if s > bestScore {
                bestScore = s
                bestLag = lag
            }
            lag += 0.02
        }
        guard bestScore > 0 else { return nil }

        // Half the beat length nearly as strong: the faster pulse is the beat (a 174 BPM track
        // otherwise reads as 87).
        if fps * 60 / bestLag * 2 <= Self.maxBPM + 0.5, at(bestLag / 2) >= 0.9 * at(bestLag) {
            var refined = bestLag / 2, refinedScore = -Double.infinity
            var l = bestLag / 2 * 0.98
            while l <= bestLag / 2 * 1.02 {
                let s = score(l)
                if s > refinedScore {
                    refinedScore = s
                    refined = l
                }
                l += 0.01
            }
            bestLag = refined
        }

        // Sharpen the beat length: the peak near its longest multiple that fits, found to a fraction of
        // a frame and divided back, is several times more precise than the beat's own peak.
        let multiple = max(1, Int(Double(maxLag - 2) / bestLag))
        let centre = Int((Double(multiple) * bestLag).rounded())
        var peak = centre
        for i in max(1, centre - 2)...min(maxLag - 1, centre + 2) where r[i] > r[peak] { peak = i }
        if peak >= 1, peak <= maxLag - 1 {
            let a = r[peak - 1], b = r[peak], c = r[peak + 1]
            let denominator = a - 2 * b + c
            let offset = denominator < 0 ? 0.5 * (a - c) / denominator : 0
            let sharpened = (Double(peak) + max(-0.5, min(0.5, offset))) / Double(multiple)
            if abs(sharpened - bestLag) <= bestLag * 0.03 { bestLag = sharpened }
        }

        let bpm = fps * 60 / bestLag
        let sorted = scores.sorted()
        let median = sorted[sorted.count / 2]
        let confidence = min(1, max(0, (bestScore - median) / bestScore))
        var alternative: Double?
        if bpm * 2 <= Self.maxBPM + 0.5 { alternative = bpm * 2 } else if bpm / 2 >= Self.minBPM - 0.5 { alternative = bpm / 2 }
        return TempoEstimate(bpm: bpm, confidence: confidence, alternative: alternative)
    }
}

/// A key: a tonic (0 = C … 11 = B) and major or minor.
public struct MusicalKey: Sendable, Equatable, Hashable {
    public var tonic: Int
    public var isMinor: Bool

    public init(tonic: Int, isMinor: Bool) {
        self.tonic = ((tonic % 12) + 12) % 12
        self.isMinor = isMinor
    }

    static let majorNames = ["C", "Db", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
    static let minorNames = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "G#", "A", "Bb", "B"]

    /// "C major", "F# minor".
    public var name: String {
        isMinor ? "\(Self.minorNames[tonic]) minor" : "\(Self.majorNames[tonic]) major"
    }

    /// "C", "F#m".
    public var shortName: String { isMinor ? "\(Self.minorNames[tonic])m" : Self.majorNames[tonic] }

    /// The Camelot wheel code DJs use for harmonic mixing: C major is 8B, A minor 8A.
    public var camelot: String {
        let major = isMinor ? (tonic + 3) % 12 : tonic
        let number = ((major * 7) % 12 + 7) % 12 + 1
        return "\(number)\(isMinor ? "A" : "B")"
    }

    /// The major key with the same notes (for a minor key), or the minor one (for a major key).
    public var relative: MusicalKey {
        isMinor ? MusicalKey(tonic: tonic + 3, isMinor: false) : MusicalKey(tonic: tonic + 9, isMinor: true)
    }
}

public struct KeyEstimate: Sendable, Equatable {
    public var key: MusicalKey
    /// Correlation with the key's profile, −1…1; above about 0.8 is a clear key.
    public var correlation: Double
    /// The next best key (often the relative major or minor, or a fifth away).
    public var runnerUp: MusicalKey
    /// The 12 pitch-class weights heard, C first, scaled so the largest is 1.
    public var chroma: [Double]

    public var confidenceLabel: String { correlation >= 0.8 ? "High" : correlation >= 0.6 ? "Medium" : "Low" }
}

/// Finds the key of mono audio fed in blocks: each ~370 ms frame's spectrum (100 Hz–2.5 kHz) is
/// folded into 12 pitch classes, frames are weighted equally, and the total is correlated with
/// the Krumhansl-Schmuckler major and minor profiles in all 12 keys.
public struct KeyDetector: Sendable {
    public static let majorProfile: [Double] = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88]
    public static let minorProfile: [Double] = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17]

    public let sampleRate: Double
    let frameSize: Int
    let hop: Int
    private let plan: FFTPlan
    private let window: [Float]
    /// (bin, pitch class, weight) for every bin in the analysed range.
    private let bins: [(Int, Int, Double)]
    private var pending: [Float] = []
    public private(set) var total = [Double](repeating: 0, count: 12)
    public private(set) var frames = 0

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
        frameSize = sampleRate <= 24_000 ? 8_192 : 16_384
        hop = frameSize / 2
        plan = FFTPlan(size: frameSize)!
        window = FFTPlan.hann(frameSize)
        var list: [(Int, Int, Double)] = []
        for k in 1..<(frameSize / 2) {
            let f = Double(k) * sampleRate / Double(frameSize)
            guard f >= 100, f <= 2_500 else { continue }
            let midi = 69 + 12 * log2(f / 440)
            let nearest = midi.rounded()
            let deviation = midi - nearest
            let weight = pow(cos(Double.pi * deviation), 2)
            let pitchClass = ((Int(nearest) % 12) + 12) % 12
            list.append((k, pitchClass, weight))
        }
        bins = list
    }

    public mutating func process(_ samples: [Float]) {
        pending.append(contentsOf: samples)
        var start = 0
        var frame = [Float](repeating: 0, count: frameSize)
        while pending.count - start >= frameSize {
            for i in 0..<frameSize { frame[i] = pending[start + i] * window[i] }
            let magnitudes = plan.magnitudes(frame)
            var chroma = [Double](repeating: 0, count: 12)
            for (k, pc, weight) in bins { chroma[pc] += weight * magnitudes[k] }
            let peak = chroma.max() ?? 0
            if peak > 1e-4 {
                for i in 0..<12 { total[i] += chroma[i] / peak }
                frames += 1
            }
            start += hop
        }
        if start > 0 { pending.removeFirst(start) }
    }

    /// The key, or nil when nothing tonal was heard.
    public func estimate() -> KeyEstimate? {
        guard frames > 0, let peak = total.max(), peak > 0 else { return nil }
        let chroma = total.map { $0 / peak }
        return Self.match(chroma)
    }

    /// The best and second-best keys for a 12-value chroma vector (C first).
    public static func match(_ chroma: [Double]) -> KeyEstimate? {
        guard chroma.count == 12 else { return nil }
        var ranked: [(Double, MusicalKey)] = []
        for tonic in 0..<12 {
            for minor in [false, true] {
                let profile = minor ? minorProfile : majorProfile
                let expected = (0..<12).map { profile[($0 - tonic + 12) % 12] }
                ranked.append((correlation(chroma, expected), MusicalKey(tonic: tonic, isMinor: minor)))
            }
        }
        ranked.sort { $0.0 > $1.0 }
        guard ranked[0].0.isFinite else { return nil }
        return KeyEstimate(key: ranked[0].1, correlation: ranked[0].0, runnerUp: ranked[1].1, chroma: chroma)
    }

    /// Pearson correlation.
    static func correlation(_ a: [Double], _ b: [Double]) -> Double {
        let n = Double(a.count)
        let ma = a.reduce(0, +) / n, mb = b.reduce(0, +) / n
        var num = 0.0, da = 0.0, db = 0.0
        for i in 0..<a.count {
            let x = a[i] - ma, y = b[i] - mb
            num += x * y
            da += x * x
            db += y * y
        }
        let d = (da * db).squareRoot()
        return d > 0 ? num / d : 0
    }
}

/// One file's result in BPM & Key Finder's report.
public struct MusicAnalysisRow: Sendable, Equatable {
    public var file: String
    public var duration: Double
    public var tempo: TempoEstimate?
    public var key: KeyEstimate?

    public init(file: String, duration: Double, tempo: TempoEstimate?, key: KeyEstimate?) {
        self.file = file
        self.duration = duration
        self.tempo = tempo
        self.key = key
    }

    /// "standard", "camelot" or "both".
    public static func keyText(_ key: MusicalKey, notation: String) -> String {
        switch notation {
        case "standard": return key.name
        case "camelot": return key.camelot
        default: return "\(key.name) (\(key.camelot))"
        }
    }

    public static func csv(_ rows: [MusicAnalysisRow], notation: String) -> String {
        var table: [[String]] = [["File", "BPM", "BPM confidence", "Half or double", "Key", "Camelot", "Key confidence", "Length"]]
        for r in rows {
            table.append([
                r.file,
                r.tempo?.text ?? "",
                r.tempo?.confidenceLabel ?? "",
                r.tempo?.alternative.map(TempoEstimate.format) ?? "",
                r.key.map { notation == "camelot" ? $0.key.camelot : $0.key.name } ?? "",
                r.key?.key.camelot ?? "",
                r.key?.confidenceLabel ?? "",
                TimeCode.format(r.duration.rounded()),
            ])
        }
        return "\u{FEFF}" + CSV.format(table)
    }

    public static func text(_ rows: [MusicAnalysisRow], notation: String) -> String {
        var lines: [String] = []
        for r in rows {
            lines.append(r.file)
            if let t = r.tempo {
                var line = "  Tempo: \(t.text) BPM (\(t.confidenceLabel.lowercased()) confidence)"
                if let alt = t.alternative { line += "; could also be counted as \(TempoEstimate.format(alt))" }
                lines.append(line)
            } else {
                lines.append("  Tempo: no steady beat found")
            }
            if let k = r.key {
                lines.append("  Key: \(keyText(k.key, notation: notation)) (\(k.confidenceLabel.lowercased()) confidence; next closest \(keyText(k.runnerUp, notation: notation)))")
            } else {
                lines.append("  Key: no clear notes found")
            }
            lines.append("  Length: \(TimeCode.format(r.duration.rounded()))")
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}
