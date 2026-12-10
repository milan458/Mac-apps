import Foundation

/// A picture as plain 8-bit RGBA pixels, row by row from the top-left corner.
public struct RGBAImage: Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    public init(width: Int, height: Int, fill: (Int, Int) -> (UInt8, UInt8, UInt8)) {
        self.width = width
        self.height = height
        var p = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let c = fill(x, y)
                let o = (y * width + x) * 4
                p[o] = c.0; p[o + 1] = c.1; p[o + 2] = c.2
            }
        }
        pixels = p
    }

    public func pixel(_ x: Int, _ y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        let o = (y * width + x) * 4
        return (pixels[o], pixels[o + 1], pixels[o + 2], pixels[o + 3])
    }

    public func cropped(x: Int, y: Int, width w: Int, height h: Int) -> RGBAImage {
        var p = [UInt8](repeating: 0, count: w * h * 4)
        for row in 0..<h {
            let s = ((row + y) * width + x) * 4
            p.replaceSubrange((row * w * 4)..<((row + 1) * w * 4), with: pixels[s..<(s + w * 4)])
        }
        return RGBAImage(width: w, height: h, pixels: p)
    }

    /// Smaller: each pixel the average of the area it covers. Larger: bilinear.
    public func resized(width w: Int, height h: Int) -> RGBAImage {
        var p = [UInt8](repeating: 0, count: w * h * 4)
        let sx = Double(width) / Double(w), sy = Double(height) / Double(h)
        for y in 0..<h {
            for x in 0..<w {
                let o = (y * w + x) * 4
                if sx >= 1 && sy >= 1 {
                    let ax = Int(Double(x) * sx), bx = max(ax + 1, min(width, Int(Double(x + 1) * sx)))
                    let ay = Int(Double(y) * sy), by = max(ay + 1, min(height, Int(Double(y + 1) * sy)))
                    var sum = [Int](repeating: 0, count: 4)
                    for yy in ay..<min(by, height) {
                        for xx in ax..<min(bx, width) {
                            let i = (yy * width + xx) * 4
                            for c in 0..<4 { sum[c] += Int(pixels[i + c]) }
                        }
                    }
                    let n = max(1, (min(by, height) - ay) * (min(bx, width) - ax))
                    for c in 0..<4 { p[o + c] = UInt8(sum[c] / n) }
                } else {
                    let fx = max(0, min(Double(width - 1), (Double(x) + 0.5) * sx - 0.5))
                    let fy = max(0, min(Double(height - 1), (Double(y) + 0.5) * sy - 0.5))
                    let x0 = Int(fx), y0 = Int(fy), x1 = min(width - 1, x0 + 1), y1 = min(height - 1, y0 + 1)
                    let tx = fx - Double(x0), ty = fy - Double(y0)
                    for c in 0..<4 {
                        let a = Double(pixels[(y0 * width + x0) * 4 + c]), b = Double(pixels[(y0 * width + x1) * 4 + c])
                        let d = Double(pixels[(y1 * width + x0) * 4 + c]), e = Double(pixels[(y1 * width + x1) * 4 + c])
                        let v = (a * (1 - tx) + b * tx) * (1 - ty) + (d * (1 - tx) + e * tx) * ty
                        p[o + c] = UInt8(max(0, min(255, v.rounded())))
                    }
                }
            }
        }
        return RGBAImage(width: w, height: h, pixels: p)
    }
}

/// Which pixels to remove: `true` = fill this pixel in. Same size as the picture.
public struct InpaintMask: Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var bits: [Bool]

    public init(width: Int, height: Int, bits: [Bool]? = nil) {
        self.width = width
        self.height = height
        self.bits = bits ?? [Bool](repeating: false, count: width * height)
    }

    public var count: Int { bits.reduce(0) { $0 + ($1 ? 1 : 0) } }
    public var isEmpty: Bool { !bits.contains(true) }
    public var fraction: Double { bits.isEmpty ? 0 : Double(count) / Double(bits.count) }

    /// Marks a rectangle given as fractions of the picture, measured from its top-left corner.
    public mutating func add(fractionX x: Double, y: Double, width w: Double, height h: Double) {
        let x0 = Int((max(0, min(1, x)) * Double(width)).rounded(.down))
        let y0 = Int((max(0, min(1, y)) * Double(height)).rounded(.down))
        let x1 = Int((max(0, min(1, x + w)) * Double(width) - 1e-9).rounded(.up))
        let y1 = Int((max(0, min(1, y + h)) * Double(height) - 1e-9).rounded(.up))
        guard x1 > x0, y1 > y0 else { return }
        for yy in y0..<min(y1, height) {
            for xx in x0..<min(x1, width) { bits[yy * width + xx] = true }
        }
    }

    /// Grows the marked area by `radius` pixels in every direction (covers soft edges and shadows).
    public func dilated(by radius: Int) -> InpaintMask {
        guard radius > 0 else { return self }
        // Two passes of a running window: rows, then columns.
        var rows = [Bool](repeating: false, count: bits.count)
        for y in 0..<height {
            var lastSeen = Int.min / 2
            var next = [Int](repeating: Int.max / 2, count: width)
            var n = Int.max / 2
            for x in stride(from: width - 1, through: 0, by: -1) {
                if bits[y * width + x] { n = x }
                next[x] = n
            }
            for x in 0..<width {
                if bits[y * width + x] { lastSeen = x }
                rows[y * width + x] = x - lastSeen <= radius || next[x] - x <= radius
            }
        }
        var out = [Bool](repeating: false, count: bits.count)
        for x in 0..<width {
            var lastSeen = Int.min / 2
            var next = [Int](repeating: Int.max / 2, count: height)
            var n = Int.max / 2
            for y in stride(from: height - 1, through: 0, by: -1) {
                if rows[y * width + x] { n = y }
                next[y] = n
            }
            for y in 0..<height {
                if rows[y * width + x] { lastSeen = y }
                out[y * width + x] = y - lastSeen <= radius || next[y] - y <= radius
            }
        }
        return InpaintMask(width: width, height: height, bits: out)
    }

    public func cropped(x: Int, y: Int, width w: Int, height h: Int) -> InpaintMask {
        var out = [Bool](repeating: false, count: w * h)
        for row in 0..<h {
            for col in 0..<w { out[row * w + col] = bits[(row + y) * width + col + x] }
        }
        return InpaintMask(width: w, height: h, bits: out)
    }

    /// A pixel of the smaller mask is marked when any pixel it covers is.
    public func resized(width w: Int, height h: Int) -> InpaintMask {
        var out = [Bool](repeating: false, count: w * h)
        let sx = Double(width) / Double(w), sy = Double(height) / Double(h)
        for y in 0..<h {
            let ay = Int(Double(y) * sy), by = min(height, max(ay + 1, Int((Double(y + 1) * sy).rounded(.up))))
            for x in 0..<w {
                let ax = Int(Double(x) * sx), bx = min(width, max(ax + 1, Int((Double(x + 1) * sx).rounded(.up))))
                var any = false
                for yy in ay..<by where !any {
                    for xx in ax..<bx where bits[yy * width + xx] { any = true; break }
                }
                out[y * w + x] = any
            }
        }
        return InpaintMask(width: w, height: h, bits: out)
    }

    /// The smallest rectangle holding every marked pixel (x, y, width, height), or nil.
    public var bounds: (x: Int, y: Int, width: Int, height: Int)? {
        var x0 = Int.max, y0 = Int.max, x1 = -1, y1 = -1
        for y in 0..<height {
            for x in 0..<width where bits[y * width + x] {
                x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
            }
        }
        return x1 < 0 ? nil : (x0, y0, x1 - x0 + 1, y1 - y0 + 1)
    }
}

/// Fills in the marked part of a picture from the rest of it (Remove Object), without a model:
/// exemplar-based inpainting after Criminisi, Pérez and Toyama (2004). On a small copy of the
/// picture, the edge of the hole is filled patch by patch, most-confident and strongest-edge first,
/// each patch copied from the best-matching patch elsewhere; then each larger level starts from
/// the smaller one's choices (where each pixel was copied from) and refines them locally, so the
/// full-size result keeps the texture's detail. Pixels outside the mask are never changed.
public enum ExemplarInpainting {
    public struct Settings: Sendable {
        /// Patch radius on the coarsest level (4 = 9×9 patches).
        public var coarsePatchRadius = 4
        /// Patch radius when refining larger levels.
        public var finePatchRadius = 2
        /// The coarsest level is shrunk until its longer side is at most this…
        public var coarseLongSide = 160
        /// …unless the hole would get narrower than this many pixels.
        public var minimumHoleSide = 12
        /// Bigger pictures are filled on a smaller copy of the area around the hole, then scaled back.
        public var maxWorkingSide = 2400
        public init() {}
    }

    public static func fill(_ image: RGBAImage, mask: InpaintMask, settings: Settings = Settings(),
                            progress: (Double) -> Void = { _ in }, isCancelled: () -> Bool = { false }) throws -> RGBAImage {
        guard image.width == mask.width, image.height == mask.height, image.pixels.count == image.width * image.height * 4 else {
            throw ToolFailure("The area to remove doesn't match the picture's size.")
        }
        guard let bounds = mask.bounds else { return image }
        guard mask.count < mask.bits.count else {
            throw ToolFailure("The area to remove covers the whole picture, so there's nothing to fill it from.",
                              suggestion: "Mark a smaller area.")
        }

        // Work on the part around the hole only, at most `maxWorkingSide` pixels across.
        let margin = max(48, Int(Double(max(bounds.width, bounds.height)) * 1.5))
        let x0 = max(0, bounds.x - margin), y0 = max(0, bounds.y - margin)
        let x1 = min(image.width, bounds.x + bounds.width + margin), y1 = min(image.height, bounds.y + bounds.height + margin)
        let crop = image.cropped(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        let cropMask = mask.cropped(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        let scale = min(1, Double(settings.maxWorkingSide) / Double(max(crop.width, crop.height)))
        var work = crop, workMask = cropMask
        if scale < 1 {
            let w = max(8, Int((Double(crop.width) * scale).rounded())), h = max(8, Int((Double(crop.height) * scale).rounded()))
            work = crop.resized(width: w, height: h)
            workMask = cropMask.resized(width: w, height: h)
        }
        guard workMask.count < workMask.bits.count else {
            throw ToolFailure("The area to remove covers nearly the whole picture, so there's nothing to fill it from.",
                              suggestion: "Mark a smaller area.")
        }
        var filled = try fillWhole(work, mask: workMask, settings: settings, progress: progress, isCancelled: isCancelled)
        if scale < 1 { filled = filled.resized(width: crop.width, height: crop.height) }

        var out = image
        for y in 0..<crop.height {
            for x in 0..<crop.width where cropMask.bits[y * crop.width + x] {
                let s = (y * crop.width + x) * 4, d = ((y + y0) * image.width + x + x0) * 4
                for c in 0..<4 { out.pixels[d + c] = filled.pixels[s + c] }
            }
        }
        return out
    }

    static func fillWhole(_ image: RGBAImage, mask: InpaintMask, settings: Settings,
                          progress: (Double) -> Void, isCancelled: () -> Bool) throws -> RGBAImage {
        // Build the pyramid: level 0 is full size.
        var levels: [Level] = [Level(image: image, mask: mask.bits)]
        while true {
            let top = levels[levels.count - 1]
            guard let bounds = top.holeBounds() else { break }
            let longSide = max(top.width, top.height)
            let holeSide = min(bounds.width, bounds.height)
            guard longSide > settings.coarseLongSide, holeSide / 2 >= settings.minimumHoleSide, top.width >= 8, top.height >= 8 else { break }
            levels.append(top.halved())
        }

        // Coarsest level: patch-by-patch fill.
        var coarse = levels[levels.count - 1]
        let weightCoarse = levels.count == 1 ? 1.0 : 0.5
        try coarse.criminisi(radius: settings.coarsePatchRadius, progress: { progress($0 * weightCoarse) }, isCancelled: isCancelled)
        levels[levels.count - 1] = coarse

        // Finer levels: start from the coarser offsets, refine locally.
        if levels.count > 1 {
            for l in stride(from: levels.count - 2, through: 0, by: -1) {
                if isCancelled() { throw CancellationError() }
                let parent = levels[l + 1]
                var level = levels[l]
                level.refine(from: parent, radius: settings.finePatchRadius, isCancelled: isCancelled)
                levels[l] = level
                let done = Double(levels.count - 1 - l) / Double(levels.count - 1)
                progress(0.5 + 0.5 * done)
            }
        }
        progress(1)
        return levels[0].rgba(original: image)
    }

    // MARK: Levels

    struct Level {
        let width: Int
        let height: Int
        /// RGBA as floats, 4 per pixel.
        var color: [Float]
        /// The hole (never a source).
        let hole: [Bool]
        /// Known or already filled.
        var filled: [Bool]
        /// Where each filled hole pixel was copied from, relative to itself.
        var offsetX: [Int32]
        var offsetY: [Int32]
        var hasOffset: [Bool]

        init(image: RGBAImage, mask: [Bool]) {
            width = image.width
            height = image.height
            color = image.pixels.map { Float($0) }
            hole = mask
            filled = mask.map { !$0 }
            offsetX = [Int32](repeating: 0, count: mask.count)
            offsetY = [Int32](repeating: 0, count: mask.count)
            hasOffset = [Bool](repeating: false, count: mask.count)
        }

        init(width: Int, height: Int, color: [Float], hole: [Bool]) {
            self.width = width
            self.height = height
            self.color = color
            self.hole = hole
            filled = hole.map { !$0 }
            offsetX = [Int32](repeating: 0, count: hole.count)
            offsetY = [Int32](repeating: 0, count: hole.count)
            hasOffset = [Bool](repeating: false, count: hole.count)
        }

        func holeBounds() -> (width: Int, height: Int)? {
            var x0 = Int.max, y0 = Int.max, x1 = -1, y1 = -1
            for y in 0..<height {
                for x in 0..<width where hole[y * width + x] {
                    x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
                }
            }
            return x1 < 0 ? nil : (x1 - x0 + 1, y1 - y0 + 1)
        }

        /// Half size: each pixel the average of its known children, a hole if any child is one.
        func halved() -> Level {
            let w = (width + 1) / 2, h = (height + 1) / 2
            var c = [Float](repeating: 0, count: w * h * 4)
            var m = [Bool](repeating: false, count: w * h)
            for y in 0..<h {
                for x in 0..<w {
                    var sum: (Float, Float, Float, Float) = (0, 0, 0, 0)
                    var n: Float = 0
                    var anyHole = false
                    for dy in 0..<2 {
                        for dx in 0..<2 {
                            let sx = 2 * x + dx, sy = 2 * y + dy
                            guard sx < width, sy < height else { continue }
                            let i = sy * width + sx
                            if hole[i] { anyHole = true; continue }
                            sum.0 += color[i * 4]; sum.1 += color[i * 4 + 1]; sum.2 += color[i * 4 + 2]; sum.3 += color[i * 4 + 3]
                            n += 1
                        }
                    }
                    let o = (y * w + x) * 4
                    if n > 0 {
                        c[o] = sum.0 / n; c[o + 1] = sum.1 / n; c[o + 2] = sum.2 / n; c[o + 3] = sum.3 / n
                    }
                    m[y * w + x] = anyHole
                }
            }
            return Level(width: w, height: h, color: c, hole: m)
        }

        func rgba(original: RGBAImage) -> RGBAImage {
            var out = original
            for i in 0..<(width * height) where hole[i] {
                for c in 0..<4 { out.pixels[i * 4 + c] = UInt8(max(0, min(255, color[i * 4 + c].rounded()))) }
            }
            return out
        }

        /// Sum of squared RGB differences between the filled pixels around (x, y) and the pixels
        /// around (x + ox, y + oy), averaged. nil when the source pixel itself can't be used.
        func patchCost(x: Int, y: Int, ox: Int, oy: Int, radius: Int) -> Float? {
            let sx = x + ox, sy = y + oy
            guard sx >= 0, sy >= 0, sx < width, sy < height, !hole[sy * width + sx] else { return nil }
            var sum: Float = 0
            var n: Float = 0
            for dy in -radius...radius {
                let ty = y + dy, uy = sy + dy
                guard ty >= 0, ty < height, uy >= 0, uy < height else { continue }
                for dx in -radius...radius {
                    let tx = x + dx, ux = sx + dx
                    guard tx >= 0, tx < width, ux >= 0, ux < width else { continue }
                    let t = ty * width + tx, u = uy * width + ux
                    guard filled[t], !hole[u] else { continue }
                    let a = t * 4, b = u * 4
                    let d0 = color[a] - color[b], d1 = color[a + 1] - color[b + 1], d2 = color[a + 2] - color[b + 2]
                    sum += d0 * d0 + d1 * d1 + d2 * d2
                    n += 1
                }
            }
            return n > 0 ? sum / n : Float.greatestFiniteMagnitude / 4
        }

        mutating func copy(to t: Int, ox: Int, oy: Int) {
            let x = t % width, y = t / width
            let s = (y + oy) * width + (x + ox)
            for c in 0..<4 { color[t * 4 + c] = color[s * 4 + c] }
            filled[t] = true
            offsetX[t] = Int32(ox)
            offsetY[t] = Int32(oy)
            hasOffset[t] = true
        }

        // MARK: Criminisi on the coarsest level

        mutating func criminisi(radius r: Int, progress: (Double) -> Void, isCancelled: () -> Bool) throws {
            let n = width * height
            let holeTotal = hole.reduce(0) { $0 + ($1 ? 1 : 0) }
            var confidence = [Float](repeating: 0, count: n)
            for i in 0..<n where filled[i] { confidence[i] = 1 }

            // Source patches: wholly inside the picture and outside the hole (integral image).
            var integral = [Int](repeating: 0, count: (width + 1) * (height + 1))
            for y in 0..<height {
                var row = 0
                for x in 0..<width {
                    row += hole[y * width + x] ? 1 : 0
                    integral[(y + 1) * (width + 1) + x + 1] = integral[y * (width + 1) + x + 1] + row
                }
            }
            func holesIn(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) -> Int {
                integral[(y1 + 1) * (width + 1) + x1 + 1] - integral[y0 * (width + 1) + x1 + 1]
                    - integral[(y1 + 1) * (width + 1) + x0] + integral[y0 * (width + 1) + x0]
            }
            var sources: [Int] = []
            if width > 2 * r && height > 2 * r {
                for y in r..<(height - r) {
                    for x in r..<(width - r) where holesIn(x - r, y - r, x + r, y + r) == 0 { sources.append(y * width + x) }
                }
            }
            var holeBox = (x0: Int.max, y0: Int.max, x1: -1, y1: -1)
            for i in 0..<n where hole[i] {
                let x = i % width, y = i / width
                holeBox = (min(holeBox.x0, x), min(holeBox.y0, y), max(holeBox.x1, x), max(holeBox.y1, y))
            }
            let searchRadius = max(24, min(120, 2 * max(holeBox.x1 - holeBox.x0 + 1, holeBox.y1 - holeBox.y0 + 1)))

            func isFront(_ i: Int) -> Bool {
                guard !filled[i] else { return false }
                let x = i % width, y = i / width
                return (x > 0 && filled[i - 1]) || (x + 1 < width && filled[i + 1])
                    || (y > 0 && filled[i - width]) || (y + 1 < height && filled[i + width])
            }
            var front = Set((0..<n).filter(isFront))
            var remaining = holeTotal

            func luminance(_ i: Int) -> Float { 0.299 * color[i * 4] + 0.587 * color[i * 4 + 1] + 0.114 * color[i * 4 + 2] }

            func priority(_ p: Int) -> Float {
                let px = p % width, py = p / width
                var conf: Float = 0
                var area: Float = 0
                var gx: Float = 0, gy: Float = 0, gmag: Float = 0
                for dy in -r...r {
                    let y = py + dy
                    guard y >= 0, y < height else { continue }
                    for dx in -r...r {
                        let x = px + dx
                        guard x >= 0, x < width else { continue }
                        area += 1
                        let i = y * width + x
                        guard filled[i] else { continue }
                        conf += confidence[i]
                        // Strongest image gradient among filled pixels whose neighbours are filled.
                        if x > 0, x + 1 < width, y > 0, y + 1 < height,
                           filled[i - 1], filled[i + 1], filled[i - width], filled[i + width] {
                            let ix = (luminance(i + 1) - luminance(i - 1)) / 2
                            let iy = (luminance(i + width) - luminance(i - width)) / 2
                            let m = ix * ix + iy * iy
                            if m > gmag { gmag = m; gx = ix; gy = iy }
                        }
                    }
                }
                // Normal to the fill front, from which neighbours are still empty.
                func empty(_ x: Int, _ y: Int) -> Float {
                    guard x >= 0, y >= 0, x < width, y < height else { return 0 }
                    return filled[y * width + x] ? 0 : 1
                }
                var nx = empty(px + 1, py) - empty(px - 1, py)
                var ny = empty(px, py + 1) - empty(px, py - 1)
                let nl = (nx * nx + ny * ny).squareRoot()
                if nl > 0 { nx /= nl; ny /= nl }
                // Isophote: the gradient turned 90°.
                let data = abs(-gy * nx + gx * ny) / 255 + 0.001
                return (area > 0 ? conf / area : 0) * data
            }

            var lastReport = 0
            while remaining > 0 {
                if isCancelled() { throw CancellationError() }
                var target = -1
                var targetPriority: Float = -1
                for p in front {
                    let v = priority(p)
                    if v > targetPriority || (v == targetPriority && p < target) { targetPriority = v; target = p }
                }
                guard target >= 0 else { break }
                let px = target % width, py = target / width

                // Best source patch near the target.
                var best = -1
                var bestCost = Float.greatestFiniteMagnitude
                func consider(_ s: Int) {
                    let sx = s % width, sy = s / width
                    guard let cost = patchCost(x: px, y: py, ox: sx - px, oy: sy - py, radius: r) else { return }
                    let dx = Float(sx - px), dy = Float(sy - py)
                    let total = cost + 0.02 * (dx * dx + dy * dy).squareRoot()
                    if total < bestCost { bestCost = total; best = s }
                }
                let window = sources.filter { abs($0 % width - px) <= searchRadius && abs($0 / width - py) <= searchRadius }
                let step = window.count > 12_000 ? 2 : 1
                for k in stride(from: 0, to: window.count, by: step) { consider(window[k]) }
                if best < 0 {
                    for s in stride(from: 0, to: sources.count, by: max(1, sources.count / 20_000)) { consider(sources[s]) }
                }

                var newly: [Int] = []
                var patchConfidence: Float = 0
                var area: Float = 0
                for dy in -r...r {
                    for dx in -r...r {
                        let x = px + dx, y = py + dy
                        guard x >= 0, y >= 0, x < width, y < height else { continue }
                        area += 1
                        if filled[y * width + x] { patchConfidence += confidence[y * width + x] }
                    }
                }
                let fillConfidence = area > 0 ? patchConfidence / area : 0
                if best >= 0 {
                    let ox = best % width - px, oy = best / width - py
                    for dy in -r...r {
                        for dx in -r...r {
                            let x = px + dx, y = py + dy
                            guard x >= 0, y >= 0, x < width, y < height else { continue }
                            let t = y * width + x
                            guard !filled[t] else { continue }
                            copy(to: t, ox: ox, oy: oy)
                            confidence[t] = fillConfidence
                            newly.append(t)
                        }
                    }
                } else {
                    // No whole patch anywhere (a tiny picture): take the average of the filled neighbours.
                    var sum: [Float] = [0, 0, 0, 0]
                    var k: Float = 0
                    for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                        let x = px + dx, y = py + dy
                        guard x >= 0, y >= 0, x < width, y < height, filled[y * width + x] else { continue }
                        for ch in 0..<4 { sum[ch] += color[(y * width + x) * 4 + ch] }
                        k += 1
                    }
                    for ch in 0..<4 { color[target * 4 + ch] = k > 0 ? sum[ch] / k : 0 }
                    filled[target] = true
                    confidence[target] = fillConfidence
                    newly.append(target)
                }
                remaining -= newly.count
                for t in newly {
                    front.remove(t)
                    let x = t % width, y = t / width
                    for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                        let xx = x + dx, yy = y + dy
                        guard xx >= 0, yy >= 0, xx < width, yy < height else { continue }
                        let i = yy * width + xx
                        if !filled[i] { front.insert(i) }
                    }
                }
                if front.isEmpty && remaining > 0 {
                    front = Set((0..<n).filter(isFront))
                    if front.isEmpty { break }
                }
                let done = holeTotal - remaining
                if done - lastReport > holeTotal / 50 {
                    lastReport = done
                    progress(Double(done) / Double(holeTotal))
                }
            }
            progress(1)
        }

        // MARK: Refining a finer level

        /// Hole pixels, nearest the known area first.
        func onionOrder() -> [Int] {
            let n = width * height
            var distance = [Int](repeating: -1, count: n)
            var queue: [Int] = []
            queue.reserveCapacity(n)
            for i in 0..<n where !hole[i] {
                let x = i % width, y = i / width
                let touches = (x > 0 && hole[i - 1]) || (x + 1 < width && hole[i + 1]) || (y > 0 && hole[i - width]) || (y + 1 < height && hole[i + width])
                if touches { distance[i] = 0; queue.append(i) }
            }
            var head = 0
            var order: [Int] = []
            while head < queue.count {
                let i = queue[head]; head += 1
                let x = i % width, y = i / width
                for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                    let xx = x + dx, yy = y + dy
                    guard xx >= 0, yy >= 0, xx < width, yy < height else { continue }
                    let j = yy * width + xx
                    if hole[j] && distance[j] < 0 {
                        distance[j] = distance[i] + 1
                        queue.append(j)
                        order.append(j)
                    }
                }
            }
            // A hole with no known pixel touching it can't happen (the mask isn't the whole picture).
            return order
        }

        mutating func refine(from parent: Level, radius r: Int, isCancelled: () -> Bool) {
            let order = onionOrder()
            for pass in 0..<2 {
                for (k, t) in order.enumerated() {
                    if k % 4096 == 0 && isCancelled() { return }
                    let x = t % width, y = t / width
                    var candidates: [(Int, Int)] = []
                    let px = min(parent.width - 1, x / 2), py = min(parent.height - 1, y / 2)
                    let p = py * parent.width + px
                    if parent.hasOffset[p] {
                        candidates.append((Int(parent.offsetX[p]) * 2, Int(parent.offsetY[p]) * 2))
                    }
                    if pass > 0 && hasOffset[t] { candidates.append((Int(offsetX[t]), Int(offsetY[t]))) }
                    for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                        let xx = x + dx, yy = y + dy
                        guard xx >= 0, yy >= 0, xx < width, yy < height else { continue }
                        let j = yy * width + xx
                        if hole[j] && hasOffset[j] && (pass > 0 || filled[j]) { candidates.append((Int(offsetX[j]), Int(offsetY[j]))) }
                    }
                    var bestCost = Float.greatestFiniteMagnitude
                    var best: (Int, Int)?
                    var tried = Set<Int64>()
                    for (cx, cy) in candidates {
                        for jy in -1...1 {
                            for jx in -1...1 {
                                let ox = cx + jx, oy = cy + jy
                                guard ox != 0 || oy != 0 else { continue }
                                let key = Int64(ox) << 32 | Int64(UInt32(bitPattern: Int32(truncatingIfNeeded: oy)))
                                guard tried.insert(key).inserted else { continue }
                                if let cost = patchCost(x: x, y: y, ox: ox, oy: oy, radius: r), cost < bestCost {
                                    bestCost = cost
                                    best = (ox, oy)
                                }
                            }
                        }
                    }
                    if let best {
                        copy(to: t, ox: best.0, oy: best.1)
                    } else if !filled[t] {
                        fillFromNearest(t)
                    }
                }
            }
        }

        /// Last resort: the colour of the nearest known pixel.
        mutating func fillFromNearest(_ t: Int) {
            let x = t % width, y = t / width
            for ring in 1...max(width, height) {
                for dy in -ring...ring {
                    for dx in -ring...ring where abs(dx) == ring || abs(dy) == ring {
                        let xx = x + dx, yy = y + dy
                        guard xx >= 0, yy >= 0, xx < width, yy < height, !hole[yy * width + xx] else { continue }
                        copy(to: t, ox: dx, oy: dy)
                        return
                    }
                }
            }
        }
    }
}
