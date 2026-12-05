import Foundation

/// Edit GIF's frame and crop arithmetic, in plain Swift so it is tested on Linux too. ImageIO
/// reads the frames and `GIFEncoder` writes the result.
public enum AnimationEdits {
    public enum Direction: String, Sendable, CaseIterable, Codable {
        case forward, reverse, boomerang
    }

    /// Browsers show a frame shorter than 0.02 s for 0.1 s, so no frame may be shorter.
    public static let shortestDelay = 0.02

    /// Which source frames to show, in order, and for how long. Faster playback divides each
    /// delay; where a frame would show for less than 0.02 s it is merged into the next one, so a
    /// GIF really plays faster instead of being slowed down by the browser. Boomerang plays
    /// forward then back without showing the end frames twice.
    public static func schedule(delays: [Double], speed: Double, direction: Direction) -> [(index: Int, delay: Double)] {
        guard !delays.isEmpty else { return [] }
        let factor = min(max(speed, 0.1), 10)
        var order = Array(delays.indices)
        switch direction {
        case .forward: break
        case .reverse: order.reverse()
        case .boomerang:
            // 0 1 2 3 → 0 1 2 3 2 1 (then it loops back to 0).
            if order.count > 2 { order += order.dropFirst().dropLast().reversed() }
        }
        var out: [(Int, Double)] = []
        var carried = 0.0
        for index in order {
            let shown = max(0, delays[index]) / factor + carried
            if shown < shortestDelay {
                carried = shown
                continue
            }
            out.append((index, shown))
            carried = 0
        }
        if carried > 0 {
            if out.isEmpty {
                out.append((order[0], max(shortestDelay, carried)))
            } else {
                out[out.count - 1].1 += carried
            }
        }
        // Whole centiseconds, as GIF stores them, never under 0.02 s.
        return out.map { ($0.0, max(shortestDelay, ($0.1 * 100).rounded() / 100)) }
    }

    /// Total playing time of a schedule in seconds.
    public static func duration(_ schedule: [(index: Int, delay: Double)]) -> Double {
        schedule.reduce(0) { $0 + $1.delay }
    }

    public struct Rect: Sendable, Equatable {
        public var x: Int, y: Int, width: Int, height: Int
        public init(x: Int, y: Int, width: Int, height: Int) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    /// The largest centred rectangle of this shape ("1:1", "16:9", "9:16", "4:5", "4:3").
    public static func centreCrop(width: Int, height: Int, aspect: String) -> Rect? {
        let parts = aspect.split(separator: ":").compactMap { Double($0) }
        guard parts.count == 2, parts[0] > 0, parts[1] > 0, width > 0, height > 0 else { return nil }
        let ratio = parts[0] / parts[1]
        var w = Double(width), h = Double(height)
        if w / h > ratio { w = (h * ratio).rounded() } else { h = (w / ratio).rounded() }
        let cw = max(1, Int(w)), ch = max(1, Int(h))
        return Rect(x: (width - cw) / 2, y: (height - ch) / 2, width: cw, height: ch)
    }

    /// The part of a frame that isn't plain border: everything that differs from the corner
    /// pixel's colour by more than `tolerance` (or is see-through when the corner isn't, and the
    /// other way round). RGBA, 8 bits a channel, row 0 at the top. nil when the frame is all border.
    public static func contentBounds(rgba: UnsafeBufferPointer<UInt8>, width: Int, height: Int, bytesPerRow: Int,
                                     tolerance: Int = 24) -> Rect? {
        guard width > 0, height > 0 else { return nil }
        let r0 = Int(rgba[0]), g0 = Int(rgba[1]), b0 = Int(rgba[2]), a0 = Int(rgba[3])
        func isBorder(_ o: Int) -> Bool {
            let a = Int(rgba[o + 3])
            if (a < 128) != (a0 < 128) { return false }
            if a < 128 { return true }
            return abs(Int(rgba[o]) - r0) <= tolerance && abs(Int(rgba[o + 1]) - g0) <= tolerance && abs(Int(rgba[o + 2]) - b0) <= tolerance
        }
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            let row = y * bytesPerRow
            for x in 0..<width where !isBorder(row + x * 4) {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                maxY = y
            }
        }
        guard maxX >= 0 else { return nil }
        return Rect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    /// Two rectangles joined.
    public static func union(_ a: Rect?, _ b: Rect?) -> Rect? {
        guard let a else { return b }
        guard let b else { return a }
        let x = min(a.x, b.x), y = min(a.y, b.y)
        return Rect(x: x, y: y, width: max(a.x + a.width, b.x + b.width) - x, height: max(a.y + a.height, b.y + b.height) - y)
    }

    /// The output size for a width limit: never larger, height kept in proportion.
    public static func scaled(width: Int, height: Int, maxWidth: Int) -> (width: Int, height: Int) {
        guard maxWidth > 0, width > maxWidth else { return (width, height) }
        let h = max(1, Int((Double(height) * Double(maxWidth) / Double(max(1, width))).rounded()))
        return (maxWidth, h)
    }

    /// "frame-001.png" style names, zero-padded to the frame count.
    public static func frameName(_ number: Int, of total: Int, base: String = "frame") -> String {
        let digits = max(3, String(total).count)
        let n = String(number)
        return "\(base)-\(String(repeating: "0", count: max(0, digits - n.count)))\(n).png"
    }
}
