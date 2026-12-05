import Foundation

/// Signature Maker's pixel work, in plain Swift so it is tested on Linux: find the ink in a
/// photo of paper (Otsu's threshold on brightness that has already been evened out), give it soft
/// edges, drop specks of dust, and find the box around what's left.
public enum SignatureInk {
    /// Otsu's method: the brightness (0–255) that best splits a 256-bin histogram into two groups.
    public static func otsuThreshold(_ histogram: [Int]) -> Int {
        guard histogram.count == 256 else { return 128 }
        let total = histogram.reduce(0, +)
        guard total > 0 else { return 128 }
        var sumAll = 0.0
        for i in 0..<256 { sumAll += Double(i * histogram[i]) }
        var sumBack = 0.0, weightBack = 0.0
        // Between two well-separated groups every empty level splits them equally well: take the
        // middle of that run, not its first level.
        var best = 0.0, first = 128, last = 128
        for t in 0..<256 {
            weightBack += Double(histogram[t])
            if weightBack == 0 { continue }
            let weightFore = Double(total) - weightBack
            if weightFore == 0 { break }
            sumBack += Double(t * histogram[t])
            let meanBack = sumBack / weightBack
            let meanFore = (sumAll - sumBack) / weightFore
            let between = weightBack * weightFore * (meanBack - meanFore) * (meanBack - meanFore)
            if between > best * (1 + 1e-9) {
                best = between
                first = t
                last = t
            } else if best > 0, between >= best * (1 - 1e-9) {
                last = t
            }
        }
        return (first + last) / 2
    }

    /// Evens out the lighting of a photo of paper: each pixel is divided by the paper's brightness
    /// around it (the brightest pixel in its block and the blocks beside it, blended smoothly between
    /// blocks), so a shadow across the page doesn't turn into ink and paper comes out near 255.
    public static func evenLighting(_ brightness: [UInt8], width: Int, height: Int) -> [UInt8] {
        guard width > 0, height > 0, brightness.count == width * height else { return brightness }
        let block = max(8, min(width, height) / 12)
        let bw = (width + block - 1) / block, bh = (height + block - 1) / block
        var maxima = [Int](repeating: 0, count: bw * bh)
        for y in 0..<height {
            let row = y * width, by = (y / block) * bw
            for x in 0..<width {
                let i = by + x / block
                let v = Int(brightness[row + x])
                if v > maxima[i] { maxima[i] = v }
            }
        }
        // A block that is all ink (a thick stroke) takes the paper from its neighbours.
        var paper = maxima
        for y in 0..<bh {
            for x in 0..<bw {
                var m = 0
                for dy in -1...1 {
                    for dx in -1...1 {
                        let nx = x + dx, ny = y + dy
                        if nx >= 0, nx < bw, ny >= 0, ny < bh { m = max(m, maxima[ny * bw + nx]) }
                    }
                }
                paper[y * bw + x] = m
            }
        }
        var out = [UInt8](repeating: 255, count: width * height)
        for y in 0..<height {
            let fy = min(max((Double(y) + 0.5) / Double(block) - 0.5, 0), Double(bh - 1))
            let y0 = Int(fy), y1 = min(y0 + 1, bh - 1)
            let ty = fy - Double(y0)
            for x in 0..<width {
                let fx = min(max((Double(x) + 0.5) / Double(block) - 0.5, 0), Double(bw - 1))
                let x0 = Int(fx), x1 = min(x0 + 1, bw - 1)
                let tx = fx - Double(x0)
                let top = Double(paper[y0 * bw + x0]) * (1 - tx) + Double(paper[y0 * bw + x1]) * tx
                let bottom = Double(paper[y1 * bw + x0]) * (1 - tx) + Double(paper[y1 * bw + x1]) * tx
                let level = top * (1 - ty) + bottom * ty
                guard level >= 8 else { continue }
                out[y * width + x] = UInt8(min(255, (Double(brightness[y * width + x]) * 255 / level).rounded()))
            }
        }
        return out
    }

    public static func histogram(_ values: [UInt8]) -> [Int] {
        var h = [Int](repeating: 0, count: 256)
        for v in values { h[Int(v)] += 1 }
        return h
    }

    /// The threshold to use for `brightness` (paper near 255, ink darker). `strength` 0…1 moves it:
    /// 0.5 is Otsu's split; higher keeps fainter strokes. Never above 235, so paper texture stays out,
    /// and when the page is nearly all paper, Otsu's split (which then lands inside the paper's own
    /// noise) is replaced by a fixed one.
    public static func threshold(for brightness: [UInt8], strength: Double) -> Int {
        let h = histogram(brightness)
        var t = otsuThreshold(h)
        // Almost no dark pixels: Otsu splits the paper's noise. Fall back to "clearly darker than paper".
        let dark = h[0..<160].reduce(0, +)
        if Double(dark) < Double(brightness.count) * 0.0005 { t = 160 }
        let shift = (min(1, max(0, strength)) - 0.5) * 80
        return min(235, max(40, t + Int(shift.rounded())))
    }

    /// Ink opacity per pixel: fully opaque `softness` below the threshold, clear above it, a ramp between.
    public static func alpha(brightness: [UInt8], threshold: Int, softness: Int = 24) -> [UInt8] {
        let soft = max(1, softness)
        let low = threshold - soft, high = threshold
        return brightness.map { v -> UInt8 in
            let x = Int(v)
            if x <= low { return 255 }
            if x >= high { return 0 }
            return UInt8((255 * (high - x)) / (high - low))
        }
    }

    /// Clears groups of touching ink pixels smaller than `minArea` (dust, paper grain), keeping
    /// i-dots and full stops that are at least that big. Returns how many groups were removed.
    @discardableResult
    public static func removeSpecks(_ alpha: inout [UInt8], width: Int, height: Int, minArea: Int) -> Int {
        guard width > 0, height > 0, alpha.count == width * height, minArea > 1 else { return 0 }
        var label = [Int32](repeating: 0, count: width * height)
        var removed = 0
        var stack: [Int] = []
        var members: [Int] = []
        var next: Int32 = 1
        for start in 0..<(width * height) where alpha[start] > 0 && label[start] == 0 {
            label[start] = next
            stack.append(start)
            members.removeAll(keepingCapacity: true)
            while let p = stack.popLast() {
                members.append(p)
                let x = p % width, y = p / width
                for dy in -1...1 {
                    let ny = y + dy
                    guard ny >= 0, ny < height else { continue }
                    for dx in -1...1 {
                        let nx = x + dx
                        guard nx >= 0, nx < width, dx != 0 || dy != 0 else { continue }
                        let q = ny * width + nx
                        if alpha[q] > 0 && label[q] == 0 {
                            label[q] = next
                            stack.append(q)
                        }
                    }
                }
            }
            if members.count < minArea {
                for p in members { alpha[p] = 0 }
                removed += 1
            }
            next += 1
        }
        return removed
    }

    /// The smallest box holding every pixel at least `minimum` opaque, or nil when there is none.
    public static func bounds(_ alpha: [UInt8], width: Int, height: Int, minimum: UInt8 = 32) -> (x: Int, y: Int, width: Int, height: Int)? {
        guard width > 0, height > 0, alpha.count == width * height else { return nil }
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            let row = y * width
            for x in 0..<width where alpha[row + x] >= minimum {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
        guard maxX >= 0 else { return nil }
        return (minX, minY, maxX - minX + 1, maxY - minY + 1)
    }

    /// Where a `width`×`height` signature goes on a `canvasWidth`×`canvasHeight` canvas: as large as
    /// fits inside `margin` pixels on every side, aspect kept, centred. Rounded to whole pixels.
    public static func fit(width: Int, height: Int, canvasWidth: Int, canvasHeight: Int, margin: Int)
        -> (x: Int, y: Int, width: Int, height: Int) {
        let availW = max(1, canvasWidth - 2 * margin), availH = max(1, canvasHeight - 2 * margin)
        let scale = min(Double(availW) / Double(max(1, width)), Double(availH) / Double(max(1, height)))
        let w = max(1, Int((Double(width) * scale).rounded())), h = max(1, Int((Double(height) * scale).rounded()))
        return ((canvasWidth - w) / 2, (canvasHeight - h) / 2, w, h)
    }

    /// Form-upload sizes typed as "140x60" or "140 × 60 px". nil if it isn't a size.
    public static func size(_ text: String) -> (width: Int, height: Int)? {
        let s = text.lowercased().replacingOccurrences(of: "px", with: "").replacingOccurrences(of: "×", with: "x")
            .replacingOccurrences(of: " ", with: "")
        let parts = s.split(separator: "x")
        guard parts.count == 2, let w = Int(parts[0]), let h = Int(parts[1]), w > 0, h > 0 else { return nil }
        return (w, h)
    }
}
