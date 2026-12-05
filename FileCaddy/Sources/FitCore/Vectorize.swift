import Foundation

/// Image to SVG's engine, in plain Swift so it is tested on Linux too: a colour quantiser that
/// boils a picture down to a few flat colours, Ramer–Douglas–Peucker simplification of traced
/// outlines, a curve fit that turns the corners it keeps into straight joins and the rest into
/// smooth cubic Béziers, and the SVG writer. Vision traces the outlines on macOS. No potrace.
public enum Vectorize {
    public struct RGB: Sendable, Hashable {
        public var r: UInt8, g: UInt8, b: UInt8
        public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) {
            self.r = r
            self.g = g
            self.b = b
        }
        public var hex: String { String(format: "#%02x%02x%02x", Int(r), Int(g), Int(b)) }
        var luminance: Double { 0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b) }
        func distance2(_ o: RGB) -> Int {
            let dr = Int(r) - Int(o.r), dg = Int(g) - Int(o.g), db = Int(b) - Int(o.b)
            // Weighted a little towards green, as the eye is.
            return 2 * dr * dr + 4 * dg * dg + 3 * db * db
        }
    }

    /// A picture reduced to a few colours: `indices[y * width + x]` is a palette index, or -1 for
    /// a see-through pixel. Row 0 is the top.
    public struct Quantised: Sendable, Equatable {
        public var width: Int
        public var height: Int
        public var palette: [RGB]
        public var indices: [Int16]

        /// Pixels of each colour.
        public var counts: [Int] {
            var c = [Int](repeating: 0, count: palette.count)
            for i in indices where i >= 0 { c[Int(i)] += 1 }
            return c
        }

        /// The colour along most of the edge, or nil when the edge is mostly see-through.
        public var borderColour: Int? {
            var c = [Int](repeating: 0, count: palette.count)
            var clear = 0
            func add(_ x: Int, _ y: Int) {
                let i = indices[y * width + x]
                if i < 0 { clear += 1 } else { c[Int(i)] += 1 }
            }
            for x in 0..<width { add(x, 0); add(x, height - 1) }
            for y in 0..<height { add(0, y); add(width - 1, y) }
            guard let best = c.indices.max(by: { c[$0] < c[$1] }), c[best] > clear else { return nil }
            return best
        }
    }

    // MARK: Colours

    /// Reduces 8-bit RGBA pixels (straight alpha, row 0 at the top) to at most `colours` flat
    /// colours with k-means (seeded by spreading picks over the colours in use, so the result is
    /// the same every time), then removes specks smaller than a few pixels.
    public static func quantise(rgba: [UInt8], width: Int, height: Int, colours: Int, alphaThreshold: UInt8 = 128,
                                cleanSpecks: Bool = true) -> Quantised {
        let k = max(1, min(colours, 64))
        let n = width * height
        precondition(rgba.count >= n * 4)

        // Histogram on 5 bits a channel: k-means runs on the distinct colours, weighted.
        var bins: [Int: (count: Int, r: Int, g: Int, b: Int)] = [:]
        for p in 0..<n {
            let o = p * 4
            guard rgba[o + 3] >= alphaThreshold else { continue }
            let key = Int(rgba[o] >> 3) << 10 | Int(rgba[o + 1] >> 3) << 5 | Int(rgba[o + 2] >> 3)
            let e = bins[key] ?? (0, 0, 0, 0)
            bins[key] = (e.count + 1, e.r + Int(rgba[o]), e.g + Int(rgba[o + 1]), e.b + Int(rgba[o + 2]))
        }
        guard !bins.isEmpty else {
            return Quantised(width: width, height: height, palette: [], indices: [Int16](repeating: -1, count: n))
        }
        let keys = bins.keys.sorted()
        let points = keys.map { key -> (c: RGB, w: Int) in
            let e = bins[key]!
            return (RGB(UInt8(e.r / e.count), UInt8(e.g / e.count), UInt8(e.b / e.count)), e.count)
        }

        // Seeds: the most common colour, then each next the colour farthest (by weight) from
        // those chosen (k-means++ without the randomness).
        var centres: [RGB] = [points.max { $0.w < $1.w }!.c]
        var nearest = points.map { $0.c.distance2(centres[0]) }
        while centres.count < min(k, points.count) {
            var best = -1, bestScore = 0.0
            for (i, p) in points.enumerated() {
                let score = Double(nearest[i]) * Double(p.w).squareRoot()
                if score > bestScore { bestScore = score; best = i }
            }
            guard best >= 0, bestScore > 0 else { break }
            centres.append(points[best].c)
            for (i, p) in points.enumerated() { nearest[i] = min(nearest[i], p.c.distance2(points[best].c)) }
        }

        // Lloyd iterations on the weighted colours.
        var assignment = [Int](repeating: 0, count: points.count)
        for _ in 0..<12 {
            var sums = [(r: Int, g: Int, b: Int, w: Int)](repeating: (0, 0, 0, 0), count: centres.count)
            var moved = false
            for (i, p) in points.enumerated() {
                var best = 0, bestD = Int.max
                for (j, c) in centres.enumerated() {
                    let d = p.c.distance2(c)
                    if d < bestD { bestD = d; best = j }
                }
                if assignment[i] != best { moved = true }
                assignment[i] = best
                sums[best].r += Int(p.c.r) * p.w
                sums[best].g += Int(p.c.g) * p.w
                sums[best].b += Int(p.c.b) * p.w
                sums[best].w += p.w
            }
            for j in centres.indices where sums[j].w > 0 {
                centres[j] = RGB(UInt8(sums[j].r / sums[j].w), UInt8(sums[j].g / sums[j].w), UInt8(sums[j].b / sums[j].w))
            }
            if !moved { break }
        }

        // Anti-aliased edges make in-between colours (pink between red and white). A small colour
        // that lies on the line between two others is such a blend: its pixels go to whichever
        // of the two they're nearer, so shapes don't get a ring of their own.
        var counts = [Int](repeating: 0, count: centres.count)
        for (i, p) in points.enumerated() { counts[assignment[i]] += p.w }
        let total = max(1, counts.reduce(0, +))
        for c in centres.indices where Double(counts[c]) / Double(total) < 0.12 {
            guard let (a, b) = blendParents(of: c, centres: centres, counts: counts) else { continue }
            for (i, p) in points.enumerated() where assignment[i] == c {
                assignment[i] = p.c.distance2(centres[a]) <= p.c.distance2(centres[b]) ? a : b
            }
            counts[a] += counts[c]
            counts[c] = 0
        }

        var lookup: [Int: Int16] = [:]
        for (i, key) in keys.enumerated() { lookup[key] = Int16(assignment[i]) }
        var indices = [Int16](repeating: -1, count: n)
        for p in 0..<n {
            let o = p * 4
            guard rgba[o + 3] >= alphaThreshold else { continue }
            let key = Int(rgba[o] >> 3) << 10 | Int(rgba[o + 1] >> 3) << 5 | Int(rgba[o + 2] >> 3)
            indices[p] = lookup[key] ?? 0
        }
        var result = Quantised(width: width, height: height, palette: centres, indices: indices)
        if cleanSpecks { result.indices = majorityFilter(result) }
        return dropUnused(result)
    }

    /// Two bigger colours that `c` lies between (within 12% of the distance between them, not at
    /// either end), or nil.
    static func blendParents(of c: Int, centres: [RGB], counts: [Int]) -> (Int, Int)? {
        let p = centres[c]
        func v(_ x: RGB) -> (Double, Double, Double) { (Double(x.r), Double(x.g), Double(x.b)) }
        let (px, py, pz) = v(p)
        var best: (Int, Int)?
        var bestOff = Double.infinity
        for a in centres.indices where a != c && counts[a] > counts[c] {
            for b in centres.indices where b > a && b != c && counts[b] > counts[c] {
                let (ax, ay, az) = v(centres[a]), (bx, by, bz) = v(centres[b])
                let dx = bx - ax, dy = by - ay, dz = bz - az
                let len2 = dx * dx + dy * dy + dz * dz
                guard len2 > 900 else { continue } // the two must clearly differ
                let t = ((px - ax) * dx + (py - ay) * dy + (pz - az) * dz) / len2
                guard t > 0.1, t < 0.9 else { continue }
                let ox = ax + t * dx - px, oy = ay + t * dy - py, oz = az + t * dz - pz
                let off = (ox * ox + oy * oy + oz * oz).squareRoot() / len2.squareRoot()
                if off < 0.12 && off < bestOff { bestOff = off; best = (a, b) }
            }
        }
        return best
    }

    /// Two colours split at the brightness that best separates them (Otsu's method): dark ink
    /// (index 0) and paper (index 1). For line art and scans of drawings.
    public static func blackAndWhite(rgba: [UInt8], width: Int, height: Int, alphaThreshold: UInt8 = 128) -> Quantised {
        let n = width * height
        var histogram = [Int](repeating: 0, count: 256)
        var lum = [UInt8](repeating: 255, count: n)
        for p in 0..<n {
            let o = p * 4
            guard rgba[o + 3] >= alphaThreshold else { continue }
            let l = UInt8(min(255, (Int(rgba[o]) * 54 + Int(rgba[o + 1]) * 183 + Int(rgba[o + 2]) * 19) >> 8))
            lum[p] = l
            histogram[Int(l)] += 1
        }
        let threshold = otsu(histogram)
        var indices = [Int16](repeating: -1, count: n)
        for p in 0..<n where rgba[p * 4 + 3] >= alphaThreshold {
            indices[p] = Int(lum[p]) <= threshold ? 0 : 1
        }
        var q = Quantised(width: width, height: height, palette: [RGB(0, 0, 0), RGB(255, 255, 255)], indices: indices)
        q.indices = majorityFilter(q)
        return q
    }

    /// The brightness that splits a histogram into two groups with the most different means.
    public static func otsu(_ histogram: [Int]) -> Int {
        let total = histogram.reduce(0, +)
        guard total > 0 else { return 127 }
        var sumAll = 0.0
        for (i, c) in histogram.enumerated() { sumAll += Double(i * c) }
        var sumB = 0.0, weightB = 0, best = 0.0, threshold = 127
        for t in 0..<256 {
            weightB += histogram[t]
            guard weightB > 0 else { continue }
            let weightF = total - weightB
            if weightF == 0 { break }
            sumB += Double(t * histogram[t])
            let meanB = sumB / Double(weightB), meanF = (sumAll - sumB) / Double(weightF)
            let between = Double(weightB) * Double(weightF) * (meanB - meanF) * (meanB - meanF)
            if between > best { best = between; threshold = t }
        }
        return threshold
    }

    /// Each pixel takes the colour most of its 3×3 neighbours have, when at least 5 of the 9
    /// agree: single stray pixels and anti-aliasing fringes go, edges stay put.
    static func majorityFilter(_ q: Quantised) -> [Int16] {
        let w = q.width, h = q.height
        var out = q.indices
        // Slot 0 counts see-through pixels, slot i + 1 colour i.
        var counts = [Int](repeating: 0, count: q.palette.count + 1)
        var touched: [Int] = []
        touched.reserveCapacity(9)
        for y in 0..<h {
            for x in 0..<w {
                for dy in -1...1 {
                    let yy = y + dy
                    guard yy >= 0, yy < h else { continue }
                    for dx in -1...1 {
                        let xx = x + dx
                        guard xx >= 0, xx < w else { continue }
                        let slot = Int(q.indices[yy * w + xx]) + 1
                        if counts[slot] == 0 { touched.append(slot) }
                        counts[slot] += 1
                    }
                }
                var bestSlot = -1, bestCount = 0
                for slot in touched {
                    if counts[slot] > bestCount { bestCount = counts[slot]; bestSlot = slot }
                    counts[slot] = 0
                }
                touched.removeAll(keepingCapacity: true)
                if bestCount >= 5 { out[y * w + x] = Int16(bestSlot - 1) }
            }
        }
        return out
    }

    static func dropUnused(_ q: Quantised) -> Quantised {
        let counts = q.counts
        var map = [Int16](repeating: -1, count: q.palette.count)
        var palette: [RGB] = []
        for (i, c) in counts.enumerated() where c > 0 {
            map[i] = Int16(palette.count)
            palette.append(q.palette[i])
        }
        guard palette.count != q.palette.count else { return q }
        let indices = q.indices.map { $0 < 0 ? Int16(-1) : map[Int($0)] }
        return Quantised(width: q.width, height: q.height, palette: palette, indices: indices)
    }

    /// The order to paint colours in (largest area first) and, for each, the pixels its shape
    /// covers: itself plus every colour painted after it. Stacking like this leaves no hairline
    /// gaps between neighbouring shapes. `skip` (the background) is left out.
    public static func layers(_ q: Quantised, skip: Int? = nil) -> [(colour: Int, mask: [Bool])] {
        let counts = q.counts
        let order = counts.indices.filter { $0 != skip && counts[$0] > 0 }.sorted { counts[$0] > counts[$1] }
        var out: [(Int, [Bool])] = []
        for (rank, colour) in order.enumerated() {
            let later = Set(order[rank...].map { Int16($0) })
            out.append((colour, q.indices.map { later.contains($0) }))
        }
        return out
    }

    // MARK: Outlines

    public struct Point: Sendable, Equatable {
        public var x: Double, y: Double
        public init(_ x: Double, _ y: Double) {
            self.x = x
            self.y = y
        }
        static func - (a: Point, b: Point) -> Point { Point(a.x - b.x, a.y - b.y) }
        static func + (a: Point, b: Point) -> Point { Point(a.x + b.x, a.y + b.y) }
        static func * (a: Point, s: Double) -> Point { Point(a.x * s, a.y * s) }
        var length: Double { (x * x + y * y).squareRoot() }
    }

    /// Ramer–Douglas–Peucker: keeps the fewest points that stay within `epsilon` of the line.
    public static func simplify(_ points: [Point], epsilon: Double) -> [Point] {
        guard points.count > 2 else { return points }
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        var stack = [(0, points.count - 1)]
        while let (a, b) = stack.popLast() {
            guard b > a + 1 else { continue }
            var worst = -1.0, index = -1
            for i in (a + 1)..<b {
                let d = distance(points[i], toSegment: points[a], points[b])
                if d > worst { worst = d; index = i }
            }
            if worst > epsilon {
                keep[index] = true
                stack.append((a, index))
                stack.append((index, b))
            }
        }
        return points.indices.filter { keep[$0] }.map { points[$0] }
    }

    /// RDP for a closed outline: split at the point farthest from the first, simplify both
    /// halves. Returns the corners without repeating the first at the end.
    public static func simplifyClosed(_ points: [Point], epsilon: Double) -> [Point] {
        var pts = points
        if pts.count > 1, pts.first == pts.last { pts.removeLast() }
        guard pts.count > 3 else { return pts }
        var far = 0, farD = -1.0
        for (i, p) in pts.enumerated() {
            let d = (p - pts[0]).length
            if d > farD { farD = d; far = i }
        }
        let first = simplify(Array(pts[0...far]), epsilon: epsilon)
        let second = simplify(Array(pts[far...]) + [pts[0]], epsilon: epsilon)
        return Array(first.dropLast()) + Array(second.dropLast())
    }

    static func distance(_ p: Point, toSegment a: Point, _ b: Point) -> Double {
        let ab = b - a
        let len2 = ab.x * ab.x + ab.y * ab.y
        guard len2 > 0 else { return (p - a).length }
        let t = max(0, min(1, ((p.x - a.x) * ab.x + (p.y - a.y) * ab.y) / len2))
        return (p - (a + ab * t)).length
    }

    /// Area of a closed outline (positive when counter-clockwise with y up).
    public static func area(_ points: [Point]) -> Double {
        guard points.count > 2 else { return 0 }
        var s = 0.0
        for i in points.indices {
            let a = points[i], b = points[(i + 1) % points.count]
            s += a.x * b.y - b.x * a.y
        }
        return s / 2
    }

    /// One closed outline as SVG path data. Where the outline turns sharply (more than
    /// `cornerAngle` degrees) the join stays a corner; elsewhere neighbouring points shape a
    /// smooth cubic Bézier (Catmull–Rom tangents), so curves come out round instead of faceted.
    public static func pathData(_ points: [Point], smooth: Bool, cornerAngle: Double = 50, precision: Int = 1) -> String {
        guard points.count >= 3 else { return "" }
        let n = points.count
        func f(_ v: Double) -> String { number(v, precision) }
        var d = "M\(f(points[0].x)) \(f(points[0].y))"
        guard smooth else {
            for p in points.dropFirst() { d += "L\(f(p.x)) \(f(p.y))" }
            return d + "Z"
        }
        let isCorner: [Bool] = points.indices.map { i in
            let a = points[(i - 1 + n) % n], p = points[i], b = points[(i + 1) % n]
            return turn(a, p, b) > cornerAngle
        }
        for i in 0..<n {
            let p0 = points[(i - 1 + n) % n], p1 = points[i], p2 = points[(i + 1) % n], p3 = points[(i + 2) % n]
            if isCorner[i] && isCorner[(i + 1) % n] {
                d += i == n - 1 ? "Z" : "L\(f(p2.x)) \(f(p2.y))"
                continue
            }
            // Tangents: none at a corner, Catmull–Rom elsewhere, a third of the way along.
            // Each handle is at most a third of this segment, so a short segment (a corner traced
            // with a small bevel) can't swing out past the shape.
            let limit = (p2 - p1).length / 3
            func capped(_ t: Point) -> Point {
                let l = t.length
                return l > limit && l > 0 ? t * (limit / l) : t
            }
            let t1 = isCorner[i] ? Point(0, 0) : capped((p2 - p0) * (1.0 / 6.0))
            let t2 = isCorner[(i + 1) % n] ? Point(0, 0) : capped((p3 - p1) * (1.0 / 6.0))
            let c1 = p1 + t1, c2 = p2 - t2
            d += "C\(f(c1.x)) \(f(c1.y)) \(f(c2.x)) \(f(c2.y)) \(f(p2.x)) \(f(p2.y))"
        }
        if !d.hasSuffix("Z") { d += "Z" }
        return d
    }

    /// How far the outline turns at `p`, in degrees (0 = straight on, 180 = doubles back).
    static func turn(_ a: Point, _ p: Point, _ b: Point) -> Double {
        let u = p - a, v = b - p
        let lu = u.length, lv = v.length
        guard lu > 0, lv > 0 else { return 0 }
        let cos = max(-1, min(1, (u.x * v.x + u.y * v.y) / (lu * lv)))
        return acos(cos) * 180 / .pi
    }

    static func number(_ v: Double, _ precision: Int) -> String {
        let scale = pow(10, Double(precision))
        let r = (v * scale).rounded() / scale
        if r == r.rounded() { return String(Int(r)) }
        var s = String(format: "%.\(precision)f", r)
        while s.hasSuffix("0") { s.removeLast() }
        return s
    }

    // MARK: SVG

    public struct Layer: Sendable, Equatable {
        public var fill: RGB
        /// Path data for every outline of this colour; holes are outlines inside outlines
        /// (drawn with the even-odd rule).
        public var path: String
        public init(fill: RGB, path: String) {
            self.fill = fill
            self.path = path
        }
    }

    /// A complete SVG file. `background` paints the whole picture first.
    public static func svg(width: Int, height: Int, layers: [Layer], background: RGB? = nil, title: String? = nil) -> String {
        var out = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        out += "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(width)\" height=\"\(height)\" viewBox=\"0 0 \(width) \(height)\">\n"
        if let title, !title.isEmpty { out += "  <title>\(TextDiff.escape(title))</title>\n" }
        if let background { out += "  <rect width=\"\(width)\" height=\"\(height)\" fill=\"\(background.hex)\"/>\n" }
        for layer in layers where !layer.path.isEmpty {
            out += "  <path fill=\"\(layer.fill.hex)\" fill-rule=\"evenodd\" d=\"\(layer.path)\"/>\n"
        }
        out += "</svg>\n"
        return out
    }

    /// How hard to simplify, by detail level: RDP tolerance in pixels and the smallest shape kept.
    public static func tolerance(detail: String, longSide: Int) -> (epsilon: Double, minArea: Double)? {
        let scale = max(1, Double(longSide) / 1000)
        switch detail.lowercased() {
        case "low": return (1.6 * scale, 40 * scale * scale)
        case "medium": return (0.9 * scale, 12 * scale * scale)
        case "high": return (0.5 * scale, 4 * scale * scale)
        default: return nil
        }
    }
}
