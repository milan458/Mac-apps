import Foundation
#if canImport(Accelerate)
import Accelerate
#endif

/// Audiogram: the moving waveform. Sound is fed in as mono samples; for each video frame this
/// keeps one overall level (for pulsing bars) and the shape of the sound under that frame, as
/// `slices` peak levels (for a wave). Levels are on a decibel scale mapped to 0…1, so quiet speech
/// still moves the picture, and are scaled at the end so the loudest moment fills it.
public struct WaveformEnvelope: Sendable {
    public let sampleRate: Double
    public let frameRate: Double
    public let slices: Int
    /// Quietest level shown, in dBFS; anything quieter is flat.
    public let floorDB: Double
    /// How much of the last frame's level carries into the next when the sound drops (0 = none).
    public let release: Float

    /// One per video frame, 0…1.
    public private(set) var levels: [Float] = []
    /// One array of `slices` values (0…1) per video frame.
    public private(set) var shapes: [[Float]] = []

    private var pending: [Float] = []
    private var consumed = 0
    private var held: Float = 0
    private var finished = false

    public init(sampleRate: Double, frameRate: Double, slices: Int, floorDB: Double = -50, release: Float = 0.7) {
        self.sampleRate = max(1, sampleRate)
        self.frameRate = max(1, frameRate)
        self.slices = max(1, slices)
        self.floorDB = min(-6, floorDB)
        self.release = min(max(release, 0), 0.99)
    }

    /// Samples in frame `k`: from round(k × rate / fps) up to the next frame's first sample.
    func firstSample(ofFrame k: Int) -> Int { Int((Double(k) * sampleRate / frameRate).rounded()) }

    /// Feeds mono samples.
    public mutating func process(_ samples: [Float]) {
        guard !finished, !samples.isEmpty else { return }
        pending.append(contentsOf: samples)
        var frame = levels.count
        while true {
            let start = firstSample(ofFrame: frame) - consumed
            let end = firstSample(ofFrame: frame + 1) - consumed
            guard end <= pending.count else { break }
            add(Array(pending[max(0, start)..<end]))
            frame += 1
        }
        let keepFrom = firstSample(ofFrame: frame) - consumed
        if keepFrom > 0 {
            pending.removeFirst(min(keepFrom, pending.count))
            consumed += keepFrom
        }
    }

    /// Adds the last, partial frame and scales every level so the loudest is 1.
    public mutating func finish() {
        guard !finished else { return }
        if !pending.isEmpty { add(pending) }
        pending = []
        finished = true
        let top = levels.max() ?? 0
        if top > 0.001 {
            let scale = 1 / top
            levels = levels.map { min(1, $0 * scale) }
        }
        let topShape = shapes.lazy.compactMap { $0.max() }.max() ?? 0
        if topShape > 0.001 {
            let scale = 1 / topShape
            shapes = shapes.map { $0.map { min(1, $0 * scale) } }
        }
    }

    /// The frames made so far (all of them after `finish()`).
    public var frameCount: Int { levels.count }

    /// Level of frame `k`, or 0 outside the sound.
    public func level(at k: Int) -> Float { k >= 0 && k < levels.count ? levels[k] : 0 }

    /// 0…1 for a linear level: −∞…floor dB is 0, 0 dBFS is 1.
    public static func mapped(_ linear: Float, floorDB: Double) -> Float {
        guard linear > 0 else { return 0 }
        let db = 20 * log10(Double(linear))
        return Float(min(1, max(0, (db - floorDB) / -floorDB)))
    }

    private mutating func add(_ frame: [Float]) {
        let rms = Self.rms(frame)
        let level = Self.mapped(rms, floorDB: floorDB)
        held = max(level, held * release)
        levels.append(held)
        var shape = [Float](repeating: 0, count: slices)
        if !frame.isEmpty {
            for s in 0..<slices {
                let a = s * frame.count / slices, b = max(a + 1, (s + 1) * frame.count / slices)
                guard a < frame.count else { break }
                shape[s] = Self.mapped(Self.peak(frame[a..<min(b, frame.count)]), floorDB: floorDB)
            }
        }
        shapes.append(shape)
    }

    static func rms(_ x: [Float]) -> Float {
        guard !x.isEmpty else { return 0 }
        #if canImport(Accelerate)
        var out: Float = 0
        vDSP_rmsqv(x, 1, &out, vDSP_Length(x.count))
        return out
        #else
        var sum: Float = 0
        for v in x { sum += v * v }
        return (sum / Float(x.count)).squareRoot()
        #endif
    }

    static func peak(_ x: ArraySlice<Float>) -> Float {
        guard !x.isEmpty else { return 0 }
        #if canImport(Accelerate)
        var out: Float = 0
        x.withUnsafeBufferPointer { vDSP_maxmgv($0.baseAddress!, 1, &out, vDSP_Length($0.count)) }
        return out
        #else
        var m: Float = 0
        for v in x { m = max(m, abs(v)) }
        return m
        #endif
    }

    /// Bar heights (0…1) for frame `k`: the middle bar is now and the bars either side step back
    /// in time, so the bars pulse outward from the centre. `variation` gives each bar its own
    /// fixed height factor so the row doesn't look like a flat block.
    public func bars(at k: Int, count: Int, framesPerStep: Int = 1) -> [Float] {
        guard count > 0 else { return [] }
        let centre = Double(count - 1) / 2
        return (0..<count).map { i in
            let distance = Int(abs(Double(i) - centre).rounded(.down))
            let v = level(at: k - distance * max(1, framesPerStep))
            return v * Self.variation(i, count: count)
        }
    }

    /// A fixed 0.55…1 factor per bar, tallest in the middle, with a little irregularity.
    public static func variation(_ i: Int, count: Int) -> Float {
        guard count > 1 else { return 1 }
        let x = Double(i) / Double(count - 1) * 2 - 1
        let hump = 1 - 0.35 * x * x
        let wobble = 0.1 * sin(Double(i) * 2.3) + 0.05 * sin(Double(i) * 5.1)
        return Float(min(1, max(0.55, hump + wobble)))
    }
}

/// Photos to Video: when each photo shows, how they cross-fade, and their slow zoom.
public struct SlideshowTimeline: Sendable, Equatable {
    public let count: Int
    /// Seconds from one photo's start to the next's.
    public let hold: Double
    /// Seconds each cross-fade takes, centred on the change (0 = a cut).
    public let fade: Double

    public init(count: Int, secondsPerPhoto: Double, crossfade: Double) {
        self.count = max(0, count)
        hold = max(0.1, secondsPerPhoto)
        fade = count > 1 ? min(max(0, crossfade), hold * 0.9) : 0
    }

    public var duration: Double { Double(count) * hold }

    /// What a moment of the video shows: photo `index`, and during a cross-fade photo `next`
    /// mixed in by `mix` (0 = all `index`, 1 = all `next`).
    public struct Moment: Sendable, Equatable {
        public var index: Int
        public var next: Int?
        public var mix: Double

        public init(index: Int, next: Int?, mix: Double) {
            self.index = index
            self.next = next
            self.mix = mix
        }
    }

    public func moment(at t: Double) -> Moment {
        guard count > 0 else { return Moment(index: 0, next: nil, mix: 0) }
        let clamped = min(max(0, t), duration)
        var index = min(count - 1, Int(clamped / hold))
        // Near the next change: fading into the next photo.
        let boundary = Double(index + 1) * hold
        if index + 1 < count, fade > 0, clamped > boundary - fade / 2 {
            return Moment(index: index, next: index + 1, mix: min(1, max(0, (clamped - (boundary - fade / 2)) / fade)))
        }
        // Just after a change: still finishing the fade from the previous photo.
        let start = Double(index) * hold
        if index > 0, fade > 0, clamped < start + fade / 2 {
            index -= 1
            return Moment(index: index, next: index + 1, mix: min(1, max(0, (clamped - (start - fade / 2)) / fade)))
        }
        return Moment(index: index, next: nil, mix: 0)
    }

    /// How far through its time on screen (fades included) photo `index` is at `t`, 0…1, so its
    /// zoom keeps moving smoothly through the fades.
    public func progress(of index: Int, at t: Double) -> Double {
        let visibleFrom = Double(index) * hold - (index > 0 ? fade / 2 : 0)
        let visibleTo = Double(index + 1) * hold + (index + 1 < count ? fade / 2 : 0)
        guard visibleTo > visibleFrom else { return 0 }
        return min(1, max(0, (t - visibleFrom) / (visibleTo - visibleFrom)))
    }

    /// Frames in the video at `fps`.
    public func frameCount(fps: Double) -> Int { max(1, Int((duration * fps).rounded())) }
}

/// The slow "Ken Burns" zoom and drift: each photo zooms in or out by up to `amount` and drifts
/// a little, in a direction that changes from photo to photo.
public enum KenBurns {
    public struct Motion: Sendable, Equatable {
        /// 1 = the photo just covers the frame; more is closer in.
        public var scale: Double
        /// −1…1: how far across the spare room the photo has moved (0 = centred).
        public var dx: Double
        public var dy: Double

        public init(scale: Double, dx: Double, dy: Double) {
            self.scale = scale
            self.dx = dx
            self.dy = dy
        }
    }

    public static let amount = 0.12

    public static func motion(index: Int, progress: Double, amount: Double = KenBurns.amount) -> Motion {
        let p = min(1, max(0, progress))
        let zoomIn = index % 2 == 0
        let scale = zoomIn ? 1 + amount * p : 1 + amount * (1 - p)
        // Four drift directions, taken in turn.
        let directions: [(Double, Double)] = [(1, 0.5), (-1, -0.5), (0.5, -1), (-0.5, 1)]
        let d = directions[((index % 4) + 4) % 4]
        let travel = p * 2 - 1
        return Motion(scale: scale, dx: d.0 * travel * 0.8, dy: d.1 * travel * 0.8)
    }
}
