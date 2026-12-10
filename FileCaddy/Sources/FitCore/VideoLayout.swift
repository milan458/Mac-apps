import Foundation

/// Where each video goes in Side by Side Video: the frame size and, for each video, the scale and
/// position of its upright picture. Coordinates are pixels from the top-left corner.
public enum VideoLayout {
    public enum Arrangement: String, Codable, Sendable, CaseIterable {
        /// In a row, all the same height.
        case sideBySide
        /// In a column, all the same width.
        case stacked
        /// 2×2 (two videos make one row), each in an equal cell.
        case grid
        /// The second video small in a corner of the first.
        case pictureInPicture
    }

    public enum Corner: String, Codable, Sendable, CaseIterable {
        case topLeft, topRight, bottomLeft, bottomRight
    }

    public struct Rect: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    public struct Plan: Equatable, Sendable {
        public var width: Int
        public var height: Int
        /// The area each video may use, in input order.
        public var cells: [Rect]
        /// Each video's picture: scaled by `scale`, its top-left corner at (x, y).
        public var placements: [FrameFit.Placement]

        /// The rectangle a video's picture covers.
        public func pictureRect(_ i: Int, size: (width: Double, height: Double)) -> Rect {
            let p = placements[i]
            return Rect(x: p.x, y: p.y, width: size.width * p.scale, height: size.height * p.scale)
        }
    }

    public static let maxLongSide = 3840.0
    public static let maxShortSide = 2160.0

    static func even(_ v: Double) -> Double { max(2, (v / 2).rounded() * 2) }

    /// The layout for videos of these upright sizes. `gap` is pixels between videos (before any
    /// scaling down to fit 4K); `insetScale` is the corner video's width as a share of the frame.
    public static func plan(_ arrangement: Arrangement, sizes: [(width: Double, height: Double)], gap: Double = 0,
                            insetScale: Double = 0.3, corner: Corner = .bottomRight) throws -> Plan {
        guard sizes.count >= 2 else { throw ToolFailure("Add at least two videos.") }
        guard sizes.allSatisfy({ $0.width > 0 && $0.height > 0 }) else { throw ToolFailure("One of the videos has no picture size.") }
        let gap = max(0, gap)
        var canvas: (Double, Double)
        var cells: [Rect] = []
        switch arrangement {
        case .sideBySide:
            guard sizes.count <= 4 else { throw ToolFailure("Side by side takes up to 4 videos.", suggestion: "Use fewer videos.") }
            let h = even(sizes.map(\.height).min()!)
            var x = 0.0
            for s in sizes {
                let w = even(h * s.width / s.height)
                cells.append(Rect(x: x, y: 0, width: w, height: h))
                x += w + gap
            }
            canvas = (x - gap, h)
        case .stacked:
            guard sizes.count <= 4 else { throw ToolFailure("Stacked takes up to 4 videos.", suggestion: "Use fewer videos.") }
            let w = even(sizes.map(\.width).min()!)
            var y = 0.0
            for s in sizes {
                let h = even(w * s.height / s.width)
                cells.append(Rect(x: 0, y: y, width: w, height: h))
                y += h + gap
            }
            canvas = (w, y - gap)
        case .grid:
            guard sizes.count <= 4 else { throw ToolFailure("The grid takes up to 4 videos.", suggestion: "Use fewer videos.") }
            // Equal cells shaped like the first video, as wide as the narrowest video.
            let first = sizes[0]
            let cw = even(sizes.map(\.width).min()!)
            let ch = even(cw * first.height / first.width)
            let rows = sizes.count <= 2 ? 1 : 2
            for i in 0..<sizes.count {
                cells.append(Rect(x: Double(i % 2) * (cw + gap), y: Double(i / 2) * (ch + gap), width: cw, height: ch))
            }
            canvas = (2 * cw + gap, Double(rows) * ch + Double(rows - 1) * gap)
        case .pictureInPicture:
            guard sizes.count == 2 else {
                throw ToolFailure("Picture in picture takes exactly two videos: the main one first, then the small one.")
            }
            let main = sizes[0], inset = sizes[1]
            let w = even(main.width), h = even(main.height)
            cells.append(Rect(x: 0, y: 0, width: w, height: h))
            let share = min(max(insetScale, 0.1), 0.6)
            var iw = w * share
            var ih = iw * inset.height / inset.width
            if ih > h * 0.6 { ih = h * 0.6; iw = ih * inset.width / inset.height }
            let margin = (min(w, h) * 0.04).rounded()
            let x = corner == .topLeft || corner == .bottomLeft ? margin : w - margin - iw
            let y = corner == .topLeft || corner == .topRight ? margin : h - margin - ih
            cells.append(Rect(x: x.rounded(), y: y.rounded(), width: iw.rounded(), height: ih.rounded()))
            canvas = (w, h)
        }

        // Fit 4K: H.264 encoders on the Mac stop there.
        let long = max(canvas.0, canvas.1), short = min(canvas.0, canvas.1)
        let shrink = min(1, maxLongSide / long, maxShortSide / short)
        if shrink < 1 {
            cells = cells.map { Rect(x: ($0.x * shrink).rounded(), y: ($0.y * shrink).rounded(),
                                     width: ($0.width * shrink).rounded(), height: ($0.height * shrink).rounded()) }
            canvas = (canvas.0 * shrink, canvas.1 * shrink)
        }
        let width = Int(even(canvas.0)), height = Int(even(canvas.1))
        let placements = zip(sizes, cells).map { s, c -> FrameFit.Placement in
            let p = FrameFit.place(width: s.width, height: s.height, inWidth: c.width, height: c.height, fill: false)
            return FrameFit.Placement(scale: p.scale, x: c.x + p.x, y: c.y + p.y)
        }
        return Plan(width: width, height: height, cells: cells, placements: placements)
    }

    /// The result's length: the longest video's, or the shortest's.
    public static func length(_ durations: [Double], longest: Bool) -> Double {
        let valid = durations.filter { $0.isFinite && $0 > 0 }
        guard !valid.isEmpty else { return 0 }
        return longest ? valid.max()! : valid.min()!
    }
}
