import Foundation

/// Remove Video Background's frame-to-frame steadying, in plain Swift so it is tested on Linux:
/// each new person mask is blended with the one before, so edges don't flicker, but where the
/// mask changes a lot (the person moved) the new frame wins at once, so nothing trails behind.
public struct MaskSmoothing: Sendable {
    /// How much of the new mask goes into a pixel that barely changed (0…1; 1 = no smoothing).
    public var weight: Double
    /// A change bigger than this (0…255) counts as movement and takes the new value almost whole.
    public var movement: Int
    private var previous: [UInt8]?

    public init(weight: Double = 0.5, movement: Int = 90) {
        self.weight = min(max(weight, 0.05), 1)
        self.movement = movement
    }

    /// The steadied mask for this frame. A mask of a different size starts afresh.
    public mutating func next(_ mask: [UInt8]) -> [UInt8] {
        guard let prev = previous, prev.count == mask.count else {
            previous = mask
            return mask
        }
        var out = mask
        let slow = Int((weight * 256).rounded()), fast = 230
        for i in mask.indices {
            let p = Int(prev[i]), c = Int(mask[i])
            let d = c - p
            let w = abs(d) > movement ? fast : slow
            out[i] = UInt8(clamping: p + (d * w + (d >= 0 ? 128 : -128)) / 256)
        }
        previous = out
        return out
    }

    /// Share of the picture the mask covers (0…1): pixels at least half on. Faint values all
    /// over (a guess on a picture with nobody in it) don't count.
    public static func coverage(_ mask: [UInt8]) -> Double {
        guard !mask.isEmpty else { return 0 }
        var on = 0
        for v in mask where v >= 128 { on += 1 }
        return Double(on) / Double(mask.count)
    }
}
