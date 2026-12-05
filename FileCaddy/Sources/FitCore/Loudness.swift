import Foundation

/// Decibel helpers shared by the audio tools.
public enum Decibels {
    public static func fromLinear(_ value: Double) -> Double { value > 0 ? 20 * log10(value) : -.infinity }
    public static func toLinear(_ dB: Double) -> Double { pow(10, dB / 20) }

    /// "−14.2" with a real minus sign, as the app shows numbers.
    public static func format(_ value: Double, decimals: Int = 1) -> String {
        guard value.isFinite else { return value < 0 ? "−∞" : "∞" }
        let text = String(format: "%.\(decimals)f", abs(value))
        let isZero = Double(text) == 0
        return (value < 0 && !isZero ? "−" : "") + text
    }

    /// "+3.4" or "−3.4".
    public static func formatChange(_ value: Double) -> String {
        value >= 0.05 ? "+" + format(value) : format(value)
    }
}

/// Inter-sample ("true") peaks, BS.1770-4 Annex 2 style: 4× oversampling with a 12-tap
/// Kaiser-windowed sinc per phase, each phase normalised to unity gain. Accurate to about ±0.1 dB
/// up to 19 kHz at 48 kHz.
public enum TruePeak {
    /// Taps run from sample n−5 to n+6 for the points between samples n and n+1.
    public static let before = 5
    public static let after = 6

    static let phases: [[Float]] = {
        let beta = 5.0, half = 6.5
        func bessel0(_ x: Double) -> Double {
            var sum = 1.0, term = 1.0, k = 1.0
            while term > 1e-12 * sum {
                term *= (x / (2 * k)) * (x / (2 * k))
                sum += term
                k += 1
            }
            return sum
        }
        return [1.0, 2.0, 3.0].map { p -> [Float] in
            let row = (-before...after).map { k -> Double in
                let d = p / 4 - Double(k)
                let sinc: Double = d == 0 ? 1 : sin(Double.pi * d) / (Double.pi * d)
                let r: Double = d / half
                let w: Double = bessel0(beta * sqrt(max(0, 1 - r * r))) / bessel0(beta)
                return sinc * w
            }
            let sum = row.reduce(0, +)
            return row.map { Float($0 / sum) }
        }
    }()

    /// The largest magnitude of the three points between `x[n]` and `x[n+1]`.
    /// `x` must hold indices n−5 … n+6.
    @inline(__always)
    public static func between(_ x: UnsafePointer<Float>, _ n: Int) -> Float {
        var best: Float = 0
        for row in phases {
            var v: Float = 0
            row.withUnsafeBufferPointer { taps in
                for i in 0..<taps.count { v += taps[i] * x[n - before + i] }
            }
            best = max(best, abs(v))
        }
        return best
    }

    /// The true peak (linear) of one channel held whole in memory.
    public static func peak(of samples: [Float]) -> Double {
        var tracker = Tracker()
        tracker.process(samples)
        return tracker.finish()
    }

    /// The running true peak of one channel fed in blocks.
    public struct Tracker: Sendable {
        private var tail: [Float] = []
        private var started = false
        public private(set) var peak: Float = 0

        public init() {}

        public mutating func process(_ samples: [Float]) {
            guard !samples.isEmpty else { return }
            var work: [Float]
            if started {
                work = tail
            } else {
                // Silence before the first sample.
                work = [Float](repeating: 0, count: before + after)
                started = true
            }
            work.append(contentsOf: samples)
            scan(work, upTo: work.count - after)
            tail = Array(work.suffix(before + after))
        }

        /// Adds silence after the last sample and returns the peak.
        public mutating func finish() -> Double {
            if started {
                let work = tail + [Float](repeating: 0, count: after + 1)
                scan(work, upTo: work.count - after)
                tail = []
                started = false
            }
            return Double(peak)
        }

        /// Checks points between n and n+1 for n in before ..< end (each needs n−5 … n+6).
        private mutating func scan(_ work: [Float], upTo end: Int) {
            var best = peak
            work.withUnsafeBufferPointer { buffer in
                guard let base = buffer.baseAddress else { return }
                for n in before..<max(before, end) {
                    let a = abs(base[n]), b = abs(base[n + 1])
                    if a > best { best = a }
                    // An inter-sample peak is never twice its neighbours in real audio.
                    let near = max(max(a, b), max(abs(base[n - 1]), abs(base[n + 2])))
                    if near * 2 > best {
                        let v = between(base, n)
                        if v > best { best = v }
                    }
                }
            }
            peak = best
        }
    }
}

/// Programme loudness per ITU-R BS.1770-4 / EBU R128: K-weighted mean square over 400 ms blocks
/// (75% overlap), gated at −70 LUFS and then 10 LU below the ungated mean. Also tracks the true peak.
public struct LoudnessMeter: Sendable {
    public let sampleRate: Double
    public let channels: Int
    private let weights: [Double]
    private var filters: [BiquadChain]
    private var peaks: [TruePeak.Tracker]
    private let subBlock: Int
    private var subSums: [Double]
    private var subCount = 0
    private var recent: [Double] = []
    /// Weighted mean square of each 400 ms block.
    public private(set) var blocks: [Double] = []
    private var totalSquares = 0.0
    public private(set) var frames = 0

    public init(sampleRate: Double, channels: Int) {
        self.sampleRate = sampleRate
        self.channels = max(1, channels)
        // L, R, C, LFE, Ls, Rs for 5.1; surrounds count 1.41 and the LFE not at all.
        if self.channels == 6 {
            weights = [1, 1, 1, 0, 1.41, 1.41]
        } else {
            weights = [Double](repeating: 1, count: self.channels)
        }
        filters = (0..<self.channels).map { _ in
            BiquadChain([.kWeightingShelf(sampleRate: sampleRate), .kWeightingHighPass(sampleRate: sampleRate)])
        }
        peaks = [TruePeak.Tracker](repeating: TruePeak.Tracker(), count: self.channels)
        subBlock = max(1, Int((sampleRate * 0.1).rounded()))
        subSums = [Double](repeating: 0, count: self.channels)
    }

    /// Feeds one block: one array per channel, all the same length.
    public mutating func process(_ input: [[Float]]) {
        guard let length = input.first?.count, length > 0 else { return }
        var weighted = [[Float]]()
        weighted.reserveCapacity(channels)
        for c in 0..<channels {
            var x = c < input.count ? input[c] : [Float](repeating: 0, count: length)
            peaks[c].process(x)
            filters[c].process(&x)
            weighted.append(x)
        }
        var index = 0
        while index < length {
            let take = min(subBlock - subCount, length - index)
            for c in 0..<channels where weights[c] > 0 {
                var sum = 0.0
                weighted[c].withUnsafeBufferPointer { b in
                    for i in index..<(index + take) { sum += Double(b[i]) * Double(b[i]) }
                }
                subSums[c] += sum
            }
            subCount += take
            index += take
            if subCount == subBlock { closeSubBlock() }
        }
        frames += length
    }

    private mutating func closeSubBlock() {
        var z = 0.0
        for c in 0..<channels { z += weights[c] * subSums[c] }
        totalSquares += z
        recent.append(z)
        if recent.count > 4 { recent.removeFirst() }
        if recent.count == 4 { blocks.append(recent.reduce(0, +) / Double(4 * subBlock)) }
        subSums = [Double](repeating: 0, count: channels)
        subCount = 0
    }

    public static func lufs(meanSquare z: Double) -> Double { z > 0 ? -0.691 + 10 * log10(z) : -.infinity }

    /// Integrated loudness in LUFS, or nil when everything is below −70 LUFS (silence).
    /// Files shorter than one 400 ms block are measured as a whole.
    public var integrated: Double? {
        var list = blocks
        if list.isEmpty {
            guard frames > 0 else { return nil }
            var z = totalSquares
            for c in 0..<channels { z += weights[c] * subSums[c] }
            list = [z / Double(frames)]
        }
        let absolute = pow(10, (-70 + 0.691) / 10)
        let loud = list.filter { $0 > absolute }
        guard !loud.isEmpty else { return nil }
        let relative = loud.reduce(0, +) / Double(loud.count) * 0.1
        let kept = loud.filter { $0 > relative }
        guard !kept.isEmpty else { return nil }
        return Self.lufs(meanSquare: kept.reduce(0, +) / Double(kept.count))
    }

    /// The highest true peak across channels so far, linear (1 = 0 dBTP). Call `finish()` first
    /// to include the last few samples.
    public var truePeak: Double { Double(peaks.map(\.peak).max() ?? 0) }

    /// Flushes the true-peak trackers; call once after the last block.
    public mutating func finish() {
        for c in 0..<peaks.count { _ = peaks[c].finish() }
    }
}

/// A look-ahead limiter that keeps true peaks under a ceiling. All channels share one gain (so the
/// stereo image holds); the gain dips smoothly over `lookahead` before a peak and recovers over
/// `release`. Output is delayed internally but comes out aligned: feed blocks, then call `finish()`;
/// the samples returned in total match the samples fed, one for one.
public struct PeakLimiter: Sendable {
    public let ceiling: Double
    public let channels: Int
    let window: Int
    private let releaseCoefficient: Double
    private var buffer: [[Float]]
    private var bufferStart = 0
    private var received = 0
    private var nextT = 0
    private var released = 1.0
    private var ring: [Double]
    private var ringIndex = 0
    private var ringSum: Double
    private var dqTime: [Int]
    private var dqValue: [Double]
    private var dqHead = 0
    private var dqCount = 0
    /// The lowest gain applied (1 = never limited).
    public private(set) var lowestGain = 1.0

    public init(ceiling: Double, sampleRate: Double, channels: Int, lookahead: Double = 0.005, release: Double = 0.08) {
        self.ceiling = ceiling
        self.channels = max(1, channels)
        window = max(8, Int((lookahead * sampleRate).rounded()))
        releaseCoefficient = exp(-1 / max(1, release * sampleRate))
        buffer = [[Float]](repeating: [], count: self.channels)
        ring = [Double](repeating: 1, count: window)
        ringSum = Double(window)
        dqTime = [Int](repeating: 0, count: window + 1)
        dqValue = [Double](repeating: 1, count: window + 1)
    }

    public var maxReductionDB: Double { -Decibels.fromLinear(lowestGain) }

    /// Feeds one block (one array per channel) and returns whatever output is ready.
    public mutating func process(_ input: [[Float]]) -> [[Float]] {
        guard let length = input.first?.count, length > 0 else { return [[Float]](repeating: [], count: channels) }
        for c in 0..<channels {
            buffer[c].append(contentsOf: c < input.count ? input[c] : [Float](repeating: 0, count: length))
        }
        received += length
        return run(through: received - 1 - TruePeak.after - 1)
    }

    /// Returns the rest of the output.
    public mutating func finish() -> [[Float]] {
        run(through: received + window - 2)
    }

    private func sample(_ c: Int, _ index: Int) -> Float {
        guard index >= 0, index < received else { return 0 }
        return buffer[c][index - bufferStart]
    }

    private mutating func run(through last: Int) -> [[Float]] {
        var out = [[Float]](repeating: [], count: channels)
        guard nextT <= last else { return out }
        for c in 0..<channels { out[c].reserveCapacity(last - nextT + 1) }
        let capacity = window + 1
        var t = nextT
        // A scratch copy with room either side, so the interpolation can read neighbours freely.
        var scratch = [Float](repeating: 0, count: TruePeak.before + TruePeak.after + 4)
        while t <= last {
            var required = 1.0
            if t < received {
                var peak: Float = 0
                for c in 0..<channels {
                    let v = abs(sample(c, t))
                    var p = v
                    let near = max(max(abs(sample(c, t - 1)), v), max(abs(sample(c, t + 1)), abs(sample(c, t + 2))))
                    if Double(near) * 2 >= ceiling {
                        // scratch[i] holds sample t - 6 + i.
                        for i in 0..<scratch.count { scratch[i] = sample(c, t - 6 + i) }
                        scratch.withUnsafeBufferPointer { b in
                            let base = b.baseAddress!
                            p = max(p, TruePeak.between(base, 5), TruePeak.between(base, 6))
                        }
                    }
                    peak = max(peak, p)
                }
                if Double(peak) > ceiling { required = ceiling / Double(peak) }
            }
            // Sliding minimum of the required gain over the window.
            while dqCount > 0 && dqValue[(dqHead + dqCount - 1) % capacity] >= required { dqCount -= 1 }
            dqTime[(dqHead + dqCount) % capacity] = t
            dqValue[(dqHead + dqCount) % capacity] = required
            dqCount += 1
            while dqTime[dqHead] <= t - window {
                dqHead = (dqHead + 1) % capacity
                dqCount -= 1
            }
            let floor = dqValue[dqHead]
            released = min(floor, 1 - (1 - released) * releaseCoefficient)
            ringSum += released - ring[ringIndex]
            ring[ringIndex] = released
            ringIndex = (ringIndex + 1) % window
            let gain = min(1, ringSum / Double(window))
            let o = t - window + 1
            if o >= 0 && o < received {
                lowestGain = min(lowestGain, gain)
                for c in 0..<channels { out[c].append(sample(c, o) * Float(gain)) }
            }
            t += 1
        }
        nextT = t
        // Keep what later outputs and interpolations still need.
        let keepFrom = max(bufferStart, min(nextT - window + 1, nextT - TruePeak.after - 2))
        if keepFrom > bufferStart {
            let drop = min(keepFrom - bufferStart, buffer[0].count)
            for c in 0..<channels { buffer[c].removeFirst(drop) }
            bufferStart += drop
        }
        return out
    }
}

/// Where Normalise Loudness aims: integrated loudness and the highest true peak allowed.
public struct LoudnessTarget: Sendable, Equatable {
    public var lufs: Double
    public var peak: Double

    public init(lufs: Double, peak: Double) {
        self.lufs = lufs
        self.peak = peak
    }

    /// Spotify, YouTube, Apple Music and TIDAL play music at about this level.
    public static let streaming = LoudnessTarget(lufs: -14, peak: -1)
    /// Apple Podcasts and most podcast hosts.
    public static let podcast = LoudnessTarget(lufs: -16, peak: -1)
    /// EBU R128 for TV and radio in Europe.
    public static let broadcast = LoudnessTarget(lufs: -23, peak: -1)

    /// Most a quiet file is turned up: beyond this the hiss comes up with it.
    public static let maxBoost = 30.0
    /// Within this of the target counts as already there.
    public static let tolerance = 0.5

    /// The gain (dB) to apply to a file measured at `measured` LUFS, capped at `maxBoost`.
    public func gain(forMeasured measured: Double) -> Double {
        min(Self.maxBoost, lufs - measured)
    }

    /// True when the file is already within `tolerance` of the target and its peaks are under the ceiling.
    public func isMet(measured: Double, truePeakDB: Double) -> Bool {
        abs(lufs - measured) < Self.tolerance && truePeakDB <= peak + 0.05
    }
}
