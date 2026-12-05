import Foundation

/// An 8-bit grey picture, row 0 at the top. 0 is black, 255 white.
public struct GrayPlane: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public var pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count == width * height, "pixel count doesn't match the size")
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    public init(width: Int, height: Int, fill: UInt8 = 255) {
        self.init(width: width, height: height, pixels: [UInt8](repeating: fill, count: max(0, width * height)))
    }

    public subscript(x: Int, y: Int) -> UInt8 {
        get { pixels[y * width + x] }
        set { pixels[y * width + x] = newValue }
    }
}

/// A point in pixels, x to the right and y down from the top-left corner.
public struct ScanPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// The pixel work behind Scan Document and Clean Up Scans: evening out shadows and making the
/// paper white, finding how far a page is tilted, small specks, blank pages and the sheet of
/// paper in a photo. Plain Swift on byte buffers, so it's tested on Linux too.
public enum ScanCleanup {
    // MARK: Grey and black and white

    /// Grey from RGBA (or RGBX) bytes, 4 per pixel, rows packed.
    public static func luma(rgba: [UInt8], width: Int, height: Int) -> GrayPlane {
        var out = [UInt8](repeating: 255, count: width * height)
        rgba.withUnsafeBufferPointer { src in
            out.withUnsafeMutableBufferPointer { dst in
                for i in 0..<(width * height) {
                    let o = i * 4
                    let v = (Int(src[o]) * 77 + Int(src[o + 1]) * 150 + Int(src[o + 2]) * 29) >> 8
                    dst[i] = UInt8(min(255, v))
                }
            }
        }
        return GrayPlane(width: width, height: height, pixels: out)
    }

    /// The level that best separates dark ink from light paper (Otsu's method).
    public static func otsuThreshold(_ plane: GrayPlane) -> UInt8 {
        var histogram = [Int](repeating: 0, count: 256)
        for p in plane.pixels { histogram[Int(p)] += 1 }
        let total = plane.pixels.count
        guard total > 0 else { return 128 }
        var sumAll = 0.0
        for i in 0..<256 { sumAll += Double(i * histogram[i]) }
        var sumBack = 0.0, weightBack = 0, best = 0.0, threshold = 128
        for t in 0..<256 {
            weightBack += histogram[t]
            if weightBack == 0 { continue }
            let weightFore = total - weightBack
            if weightFore == 0 { break }
            sumBack += Double(t * histogram[t])
            let meanBack = sumBack / Double(weightBack)
            let meanFore = (sumAll - sumBack) / Double(weightFore)
            let between = Double(weightBack) * Double(weightFore) * (meanBack - meanFore) * (meanBack - meanFore)
            if between > best {
                best = between
                threshold = t
            }
        }
        // Pixels darker than the returned level are ink: the darker class runs up to `threshold`.
        return UInt8(min(255, threshold + 1))
    }

    /// Black and white: pixels darker than `threshold` become 0, the rest 255.
    public static func binarize(_ plane: GrayPlane, threshold: UInt8) -> GrayPlane {
        GrayPlane(width: plane.width, height: plane.height, pixels: plane.pixels.map { $0 < threshold ? 0 : 255 })
    }

    /// A threshold for text on paper that has been whitened: Otsu's level, kept in a sensible band
    /// so a page of nearly all paper doesn't turn into noise.
    public static func inkThreshold(_ plane: GrayPlane) -> UInt8 {
        min(200, max(110, otsuThreshold(plane)))
    }

    // MARK: Whitening the paper

    /// How bright the paper is around each point, on a coarse grid of `cell`-pixel squares: the
    /// bright end of each square (ink is ignored), with squares that are mostly picture or ink
    /// filled in from their neighbours, then smoothed.
    public static func paperLevels(_ plane: GrayPlane, cell: Int) -> GrayPlane {
        let w = plane.width, h = plane.height
        let cw = max(1, (w + cell - 1) / cell), ch = max(1, (h + cell - 1) / cell)
        var levels = [Double](repeating: 0, count: cw * ch)
        var histogram = [Int](repeating: 0, count: 256)
        plane.pixels.withUnsafeBufferPointer { px in
            for cy in 0..<ch {
                for cx in 0..<cw {
                    for i in 0..<256 { histogram[i] = 0 }
                    let x0 = cx * cell, y0 = cy * cell
                    let x1 = min(w, x0 + cell), y1 = min(h, y0 + cell)
                    var n = 0
                    var y = y0
                    while y < y1 {
                        var x = x0
                        let row = y * w
                        while x < x1 {
                            histogram[Int(px[row + x])] += 1
                            n += 1
                            x += 2
                        }
                        y += 2
                    }
                    // The 90th percentile: the paper, even when a third of the square is text.
                    var target = Int(Double(n) * 0.1), v = 255
                    while v > 0 {
                        target -= histogram[v]
                        if target < 0 { break }
                        v -= 1
                    }
                    levels[cy * cw + cx] = Double(v)
                }
            }
        }

        // Squares much darker than the page's paper are pictures or solid ink, not shadow: fill
        // them in from the paper around them.
        let paper = percentile(levels, 0.75)
        var known = levels.map { $0 >= paper * 0.45 }
        if !known.contains(true) {
            known = [Bool](repeating: true, count: levels.count)
            levels = [Double](repeating: max(paper, 1), count: levels.count)
        }
        var pass = 0
        while known.contains(false) && pass < cw + ch {
            var next = levels, nextKnown = known
            for cy in 0..<ch {
                for cx in 0..<cw where !known[cy * cw + cx] {
                    var sum = 0.0, count = 0
                    for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                        let nx = cx + dx, ny = cy + dy
                        guard nx >= 0, ny >= 0, nx < cw, ny < ch, known[ny * cw + nx] else { continue }
                        sum += levels[ny * cw + nx]
                        count += 1
                    }
                    if count > 0 {
                        next[cy * cw + cx] = sum / Double(count)
                        nextKnown[cy * cw + cx] = true
                    }
                }
            }
            levels = next
            known = nextKnown
            pass += 1
        }
        for i in 0..<levels.count where !known[i] { levels[i] = paper }

        // Smooth twice with a 3×3 box so shading changes gradually.
        for _ in 0..<2 {
            var smoothed = levels
            for cy in 0..<ch {
                for cx in 0..<cw {
                    var sum = 0.0, count = 0.0
                    for ny in max(0, cy - 1)...min(ch - 1, cy + 1) {
                        for nx in max(0, cx - 1)...min(cw - 1, cx + 1) {
                            sum += levels[ny * cw + nx]
                            count += 1
                        }
                    }
                    smoothed[cy * cw + cx] = sum / count
                }
            }
            levels = smoothed
        }
        return GrayPlane(width: cw, height: ch, pixels: levels.map { UInt8(max(1, min(255, $0.rounded()))) })
    }

    /// A good grid size for `paperLevels`: about 40 squares across the short side.
    public static func paperCell(width: Int, height: Int) -> Int {
        max(8, min(width, height) / 40)
    }

    /// Evens out shadows and uneven light and makes the paper white, keeping colours: each pixel
    /// is divided by the paper brightness around it, then a gentle curve deepens the ink.
    /// `rgba` is 4 bytes per pixel (alpha untouched).
    public static func whiten(rgba: inout [UInt8], width: Int, height: Int) {
        let gray = luma(rgba: rgba, width: width, height: height)
        let cell = paperCell(width: width, height: height)
        let levels = paperLevels(gray, cell: cell)
        let curve = toneCurve()
        let lw = levels.width, lh = levels.height
        // Horizontal interpolation weights between grid square centres, worked out once per column.
        var leftIndex = [Int](repeating: 0, count: width), rightIndex = leftIndex
        var rightWeight = [Double](repeating: 0, count: width)
        for x in 0..<width {
            let gx = (Double(x) + 0.5) / Double(cell) - 0.5
            let i0 = max(0, min(lw - 1, Int(gx.rounded(.down))))
            leftIndex[x] = i0
            rightIndex[x] = min(lw - 1, i0 + 1)
            rightWeight[x] = max(0, min(1, gx - Double(i0)))
        }
        levels.pixels.withUnsafeBufferPointer { grid in
            rgba.withUnsafeMutableBufferPointer { px in
                var rowLevel = [Double](repeating: 255, count: width)
                for y in 0..<height {
                    let gy = (Double(y) + 0.5) / Double(cell) - 0.5
                    let j0 = max(0, min(lh - 1, Int(gy.rounded(.down))))
                    let j1 = min(lh - 1, j0 + 1)
                    let wy = max(0, min(1, gy - Double(j0)))
                    for x in 0..<width {
                        let a = Double(grid[j0 * lw + leftIndex[x]]), b = Double(grid[j0 * lw + rightIndex[x]])
                        let c = Double(grid[j1 * lw + leftIndex[x]]), d = Double(grid[j1 * lw + rightIndex[x]])
                        let wx = rightWeight[x]
                        let top = a + (b - a) * wx, bottom = c + (d - c) * wx
                        rowLevel[x] = max(24, top + (bottom - top) * wy)
                    }
                    let base = y * width * 4
                    for x in 0..<width {
                        let gain = 255 / rowLevel[x]
                        let o = base + x * 4
                        for k in 0..<3 {
                            let v = Int((Double(px[o + k]) * gain).rounded())
                            px[o + k] = curve[min(255, v)]
                        }
                    }
                }
            }
        }
    }

    /// Paper (anything above about 88% after evening out) becomes pure white; darker tones are
    /// stretched and deepened a little so text reads crisply.
    static func toneCurve() -> [UInt8] {
        (0..<256).map { (v: Int) -> UInt8 in
            let t = Double(v) / 255
            if t >= 0.88 { return 255 }
            return UInt8(max(0, min(255, (pow(t / 0.88, 1.3) * 255).rounded())))
        }
    }

    // MARK: Specks

    /// Pixels of dark specks: groups of touching dark pixels no bigger than `maxArea`, with no
    /// other ink within `clearance` pixels (so the dots on i and full stops next to letters stay).
    public static func speckPixels(_ plane: GrayPlane, threshold: UInt8, maxArea: Int, clearance: Int = 3) -> [Int] {
        let w = plane.width, h = plane.height
        guard w > 0, h > 0, maxArea > 0 else { return [] }
        var label = [Int32](repeating: 0, count: w * h)
        var result: [Int] = []
        var stack: [Int] = []
        var component: [Int] = []
        var next: Int32 = 0
        plane.pixels.withUnsafeBufferPointer { px in
            for start in 0..<(w * h) where px[start] < threshold && label[start] == 0 {
                next += 1
                label[start] = next
                stack.removeAll(keepingCapacity: true)
                component.removeAll(keepingCapacity: true)
                stack.append(start)
                var size = 0
                var minX = w, maxX = 0, minY = h, maxY = 0
                while let p = stack.popLast() {
                    size += 1
                    if size <= maxArea { component.append(p) }
                    let x = p % w, y = p / w
                    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                    for dy in -1...1 {
                        let ny = y + dy
                        guard ny >= 0, ny < h else { continue }
                        for dx in -1...1 {
                            let nx = x + dx
                            guard nx >= 0, nx < w else { continue }
                            let q = ny * w + nx
                            if px[q] < threshold && label[q] == 0 {
                                label[q] = next
                                stack.append(q)
                            }
                        }
                    }
                }
                guard size <= maxArea else { continue }
                // Only lone specks: no other ink in the ring around this one.
                var alone = true
                let rx0 = max(0, minX - clearance), rx1 = min(w - 1, maxX + clearance)
                let ry0 = max(0, minY - clearance), ry1 = min(h - 1, maxY + clearance)
                outer: for y in ry0...ry1 {
                    for x in rx0...rx1 {
                        let q = y * w + x
                        if px[q] < threshold && label[q] != next { alone = false; break outer }
                    }
                }
                if alone { result.append(contentsOf: component) }
            }
        }
        return result
    }

    /// The largest speck to remove at `dpi`: about 0.25 mm square.
    public static func speckArea(dpi: Double) -> Int {
        max(1, Int((dpi / 300) * (dpi / 300) * 8))
    }

    // MARK: Tilt

    /// How far the lines of text lean, in degrees: positive when they rise to the right
    /// (the page was turned anticlockwise). 0 when there isn't enough ink to tell or the page is
    /// already straight. Looks within ±`maxDegrees`.
    public static func skewAngle(_ plane: GrayPlane, maxDegrees: Double = 6) -> Double {
        let small = shrunk(plane, maxSide: 1200)
        let w = small.width, h = small.height
        guard w >= 32, h >= 32 else { return 0 }
        let threshold = inkThreshold(small)
        let mx = w * 3 / 100, my = h * 3 / 100
        var xs: [Double] = [], ys: [Double] = []
        for y in my..<(h - my) {
            for x in mx..<(w - mx) where small[x, y] < threshold {
                // Only the top edge of each run of ink: lines of text give sharp peaks.
                if y > 0 && small[x, y - 1] < threshold { continue }
                xs.append(Double(x))
                ys.append(Double(y))
            }
        }
        guard xs.count >= 150 else { return 0 }
        if xs.count > 120_000 {
            let step = xs.count / 120_000 + 1
            xs = stride(from: 0, to: xs.count, by: step).map { xs[$0] }
            ys = stride(from: 0, to: ys.count, by: step).map { ys[$0] }
        }
        let diagonal = Int((Double(w * w + h * h)).squareRoot()) + 2
        var bins = [Int](repeating: 0, count: diagonal * 2 + 4)
        func score(_ degrees: Double) -> Double {
            let a = degrees * .pi / 180
            let s = sin(a), c = cos(a)
            for i in 0..<bins.count { bins[i] = 0 }
            for i in 0..<xs.count {
                let b = Int((ys[i] * c + xs[i] * s).rounded()) + diagonal
                if b >= 0 && b < bins.count { bins[b] += 1 }
            }
            var total = 0.0
            for v in bins where v > 0 { total += Double(v * v) }
            return total
        }
        var best = 0.0, bestScore = score(0)
        let zeroScore = bestScore
        var a = -maxDegrees
        while a <= maxDegrees + 1e-9 {
            let s = score(a)
            if s > bestScore { best = a; bestScore = s }
            a += 0.25
        }
        let centre = best
        a = centre - 0.25
        while a <= centre + 0.25 + 1e-9 {
            let s = score(a)
            if s > bestScore { best = a; bestScore = s }
            a += 0.025
        }
        // Too small to notice, or no clear lines: leave it.
        guard abs(best) >= 0.15, bestScore > zeroScore * 1.04 else { return 0 }
        return (best * 100).rounded() / 100
    }

    /// Averages blocks of pixels so the longest side is at most `maxSide`.
    public static func shrunk(_ plane: GrayPlane, maxSide: Int) -> GrayPlane {
        let factor = max(1, (max(plane.width, plane.height) + maxSide - 1) / maxSide)
        guard factor > 1 else { return plane }
        let w = plane.width / factor, h = plane.height / factor
        guard w > 0, h > 0 else { return plane }
        var out = [UInt8](repeating: 255, count: w * h)
        let area = factor * factor
        plane.pixels.withUnsafeBufferPointer { px in
            for y in 0..<h {
                for x in 0..<w {
                    var sum = 0
                    for dy in 0..<factor {
                        let row = (y * factor + dy) * plane.width + x * factor
                        for dx in 0..<factor { sum += Int(px[row + dx]) }
                    }
                    out[y * w + x] = UInt8(sum / area)
                }
            }
        }
        return GrayPlane(width: w, height: h, pixels: out)
    }

    // MARK: Blank pages

    /// The share of the page (0…1) covered by ink, ignoring a 5% border where scanners leave
    /// edges and shadows.
    public static func inkCoverage(_ plane: GrayPlane, threshold: UInt8 = 128) -> Double {
        let small = shrunk(plane, maxSide: 1000)
        let mx = small.width / 20, my = small.height / 20
        var ink = 0, total = 0
        for y in my..<max(my, small.height - my) {
            for x in mx..<max(mx, small.width - mx) {
                total += 1
                if small[x, y] < threshold { ink += 1 }
            }
        }
        return total == 0 ? 0 : Double(ink) / Double(total)
    }

    /// Blank, or as good as: less ink than a short line of text (a page number or a few specks
    /// of dust still count as blank).
    public static func looksBlank(_ plane: GrayPlane) -> Bool {
        inkCoverage(plane) < 0.0004
    }

    // MARK: Finding the paper in a photo

    /// The four corners of a sheet of paper photographed on a darker background, in `plane`'s
    /// pixels: top left, top right, bottom right, bottom left. Nil when no clear sheet stands out
    /// or it already fills the picture.
    public static func paperCorners(_ plane: GrayPlane) -> [ScanPoint]? {
        let small = shrunk(plane, maxSide: 400)
        let w = small.width, h = small.height
        guard w >= 16, h >= 16 else { return nil }
        let scaleX = Double(plane.width) / Double(w), scaleY = Double(plane.height) / Double(h)
        let threshold = otsuThreshold(small)
        // The background should be clearly darker than the paper.
        var bright = 0.0, brightCount = 0, dark = 0.0, darkCount = 0
        for p in small.pixels {
            if p >= threshold { bright += Double(p); brightCount += 1 } else { dark += Double(p); darkCount += 1 }
        }
        guard brightCount > 0, darkCount > 0, bright / Double(brightCount) - dark / Double(darkCount) > 40 else { return nil }

        // The largest bright region touching the middle third is the sheet.
        var label = [Int32](repeating: 0, count: w * h)
        var bestLabel: Int32 = 0, bestSize = 0
        var next: Int32 = 0
        var stack: [Int] = []
        for start in 0..<(w * h) where small.pixels[start] >= threshold && label[start] == 0 {
            next += 1
            label[start] = next
            stack = [start]
            var size = 0
            while let p = stack.popLast() {
                size += 1
                let x = p % w, y = p / w
                for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                    let nx = x + dx, ny = y + dy
                    guard nx >= 0, ny >= 0, nx < w, ny < h else { continue }
                    let q = ny * w + nx
                    if small.pixels[q] >= threshold && label[q] == 0 {
                        label[q] = next
                        stack.append(q)
                    }
                }
            }
            if size > bestSize { bestSize = size; bestLabel = next }
        }
        let share = Double(bestSize) / Double(w * h)
        guard share >= 0.15, share <= 0.97 else { return nil }

        // Corners: the region's points furthest along each diagonal.
        var tl = (v: Double.infinity, x: 0, y: 0), br = (v: -Double.infinity, x: 0, y: 0)
        var tr = (v: -Double.infinity, x: 0, y: 0), bl = (v: Double.infinity, x: 0, y: 0)
        for y in 0..<h {
            for x in 0..<w where label[y * w + x] == bestLabel {
                let sum = Double(x + y), diff = Double(x - y)
                if sum < tl.v { tl = (sum, x, y) }
                if sum > br.v { br = (sum, x, y) }
                if diff > tr.v { tr = (diff, x, y) }
                if diff < bl.v { bl = (diff, x, y) }
            }
        }
        let corners = [tl, tr, br, bl].map { ScanPoint(x: (Double($0.x) + 0.5) * scaleX, y: (Double($0.y) + 0.5) * scaleY) }
        let area = quadArea(corners) / (Double(plane.width) * Double(plane.height))
        guard area >= 0.12 else { return nil }
        return corners
    }

    /// Area of a four-cornered shape (shoelace formula).
    public static func quadArea(_ corners: [ScanPoint]) -> Double {
        guard corners.count >= 3 else { return 0 }
        var sum = 0.0
        for i in 0..<corners.count {
            let a = corners[i], b = corners[(i + 1) % corners.count]
            sum += a.x * b.y - b.x * a.y
        }
        return abs(sum) / 2
    }

    // MARK: Helpers

    static func percentile(_ values: [Double], _ p: Double) -> Double {
        guard !values.isEmpty else { return 255 }
        let sorted = values.sorted()
        let i = max(0, min(sorted.count - 1, Int(Double(sorted.count - 1) * p)))
        return sorted[i]
    }
}
