import Foundation

/// The background noise of a recording, learnt from its quietest frames: keeps the power spectra
/// of the `capacity` quietest frames seen and averages them.
public struct NoiseProfiler: Sendable {
    public let capacity: Int
    // A max-heap on energy, so the loudest of the quiet frames is the one replaced.
    private var energies: [Double] = []
    private var spectra: [[Float]] = []
    public private(set) var framesSeen = 0

    public init(capacity: Int) {
        self.capacity = max(1, capacity)
    }

    /// One frame's power spectrum and its energy (any consistent measure of how loud it is).
    public mutating func add(power: [Float], energy: Double) {
        framesSeen += 1
        if energies.count < capacity {
            energies.append(energy)
            spectra.append(power)
            siftUp(energies.count - 1)
        } else if let top = energies.first, energy < top {
            energies[0] = energy
            spectra[0] = power
            siftDown(0)
        }
    }

    /// Frames kept for the profile.
    public var count: Int { energies.count }

    /// Mean power per bin of the kept frames, or nil before any frame.
    public var profile: [Float]? {
        guard let first = spectra.first else { return nil }
        var sum = [Double](repeating: 0, count: first.count)
        for s in spectra {
            for k in 0..<min(sum.count, s.count) { sum[k] += Double(s[k]) }
        }
        let n = Double(spectra.count)
        return sum.map { Float($0 / n) }
    }

    private mutating func siftUp(_ index: Int) {
        var i = index
        while i > 0 {
            let parent = (i - 1) / 2
            guard energies[i] > energies[parent] else { return }
            energies.swapAt(i, parent)
            spectra.swapAt(i, parent)
            i = parent
        }
    }

    private mutating func siftDown(_ index: Int) {
        var i = index
        while true {
            let l = 2 * i + 1, r = l + 1
            var largest = i
            if l < energies.count && energies[l] > energies[largest] { largest = l }
            if r < energies.count && energies[r] > energies[largest] { largest = r }
            guard largest != i else { return }
            energies.swapAt(i, largest)
            spectra.swapAt(i, largest)
            i = largest
        }
    }
}

/// Spectral noise reduction gains: for each frequency bin, power subtraction against the noise
/// profile (with over-subtraction), a floor so the background is lowered rather than gated to
/// nothing, quick-to-open / slower-to-close smoothing over time, and light smoothing across
/// neighbouring bins. Together these keep "musical noise" (twinkling leftovers) down.
public struct SpectralGate: Sendable {
    public let noise: [Float]
    public let floor: Float
    public let overSubtraction: Float
    private var previous: [Float]

    /// `reductionDB` is the most the background is turned down (e.g. 18), `overSubtraction` how much
    /// above the measured noise counts as noise (1.5 gentle … 3 strong).
    public init(noise: [Float], reductionDB: Double, overSubtraction: Double) {
        self.noise = noise
        floor = Float(pow(10, -abs(reductionDB) / 20))
        self.overSubtraction = Float(overSubtraction)
        previous = [Float](repeating: 1, count: noise.count)
    }

    public static func strength(_ level: Int) -> (reductionDB: Double, overSubtraction: Double) {
        switch level {
        case ..<1: return (10, 1.5)
        case 1: return (16, 2)
        default: return (24, 3)
        }
    }

    /// Gains (floor … 1) for one frame's power spectrum, which must have as many bins as the profile.
    public mutating func gains(power: [Float]) -> [Float] {
        let count = min(power.count, noise.count)
        var raw = [Float](repeating: 1, count: power.count)
        for k in 0..<count {
            let n = noise[k] * overSubtraction
            var g: Float
            if n <= 0 {
                g = 1
            } else if power[k] <= 0 {
                g = floor
            } else {
                g = (max(0, 1 - n / power[k])).squareRoot()
            }
            g = max(floor, g)
            let prev = previous[k]
            g = prev + (g - prev) * (g > prev ? 0.7 : 0.35)
            raw[k] = g
            previous[k] = g
        }
        guard count > 2 else { return raw }
        var out = raw
        for k in 1..<(count - 1) { out[k] = 0.25 * raw[k - 1] + 0.5 * raw[k] + 0.25 * raw[k + 1] }
        return out
    }
}
