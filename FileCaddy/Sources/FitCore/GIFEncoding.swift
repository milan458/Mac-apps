import Foundation

/// Compress GIF's engine, in plain Swift so it is tested on Linux too: one palette for the whole
/// animation (median cut), optional ordered dithering, frames reduced to the pixels that changed
/// (the rest transparent) and cropped to them, identical frames merged, and LZW, written as GIF89a.
/// ImageIO only decodes the source.

// MARK: - Palette

/// Up to 256 colours chosen for a whole animation.
public struct GIFPalette: Sendable, Equatable {
    /// RGB triplets.
    public private(set) var rgb: [UInt8]
    public var count: Int { rgb.count / 3 }

    public init(rgb: [UInt8]) {
        precondition(rgb.count % 3 == 0)
        self.rgb = rgb
    }

    /// Counts every colour in the animation (to 5 bits a channel) so the palette fits all of it.
    public struct Histogram: Sendable {
        var counts = [UInt32](repeating: 0, count: 32_768)
        var sums = [UInt64](repeating: 0, count: 32_768 * 3)
        /// Pixels less than half opaque were seen.
        public private(set) var sawTransparency = false
        /// Different colours seen (to 5 bits a channel).
        public var colourCount: Int { counts.reduce(0) { $0 + ($1 > 0 ? 1 : 0) } }

        public init() {}

        /// Adds an RGBA frame (8 bits a channel, premultiplied alpha), every `step`th pixel.
        public mutating func add(rgba: UnsafeBufferPointer<UInt8>, width: Int, height: Int, bytesPerRow: Int, step: Int = 1) {
            let step = max(1, step)
            var saw = false
            var counts: [UInt32] = []
            var sums: [UInt64] = []
            swap(&counts, &self.counts)
            swap(&sums, &self.sums)
            counts.withUnsafeMutableBufferPointer { counts in
                sums.withUnsafeMutableBufferPointer { sums in
                    for y in 0..<height {
                        let row = y * bytesPerRow
                        var x = (y * 7) % step
                        while x < width {
                            let o = row + x * 4
                            let (r, g, b, a) = GIFEncoder.straight(rgba[o], rgba[o + 1], rgba[o + 2], rgba[o + 3])
                            if a < 128 {
                                saw = true
                            } else {
                                let bin = (Int(r >> 3) << 10) | (Int(g >> 3) << 5) | Int(b >> 3)
                                counts[bin] &+= 1
                                sums[bin * 3] &+= UInt64(r)
                                sums[bin * 3 + 1] &+= UInt64(g)
                                sums[bin * 3 + 2] &+= UInt64(b)
                            }
                            x += step
                        }
                    }
                }
            }
            self.counts = counts
            self.sums = sums
            if saw { sawTransparency = true }
        }

        /// Median cut over the counted colours: the box with the most spread × pixels is split at
        /// its weighted median along its widest channel until there are `maxColours` boxes.
        public func palette(maxColours: Int) -> GIFPalette {
            struct Bin { var r: Double; var g: Double; var b: Double; var n: Double }
            var bins: [Bin] = []
            for i in 0..<counts.count where counts[i] > 0 {
                let n = Double(counts[i])
                bins.append(Bin(r: Double(sums[i * 3]) / n, g: Double(sums[i * 3 + 1]) / n, b: Double(sums[i * 3 + 2]) / n, n: n))
            }
            guard !bins.isEmpty else { return GIFPalette(rgb: [0, 0, 0]) }
            let target = max(1, min(256, maxColours))
            if bins.count <= target {
                return GIFPalette(rgb: bins.flatMap { [UInt8($0.r.rounded()), UInt8($0.g.rounded()), UInt8($0.b.rounded())] })
            }
            var boxes: [[Bin]] = [bins]
            func spread(_ box: [Bin]) -> (channel: Int, range: Double) {
                var lo = [255.0, 255.0, 255.0], hi = [0.0, 0.0, 0.0]
                for b in box {
                    lo[0] = min(lo[0], b.r); hi[0] = max(hi[0], b.r)
                    lo[1] = min(lo[1], b.g); hi[1] = max(hi[1], b.g)
                    lo[2] = min(lo[2], b.b); hi[2] = max(hi[2], b.b)
                }
                // Green matters most to the eye, blue least.
                let ranges = [(hi[0] - lo[0]) * 1.0, (hi[1] - lo[1]) * 1.2, (hi[2] - lo[2]) * 0.8]
                let c = ranges.firstIndex(of: ranges.max()!)!
                return (c, ranges[c])
            }
            func score(_ box: [Bin]) -> Double {
                guard box.count > 1 else { return 0 }
                return spread(box).range * box.reduce(0) { $0 + $1.n }.squareRoot()
            }
            var scores = [score(bins)]
            while boxes.count < target {
                var best = -1
                var bestScore = 0.0
                for (i, s) in scores.enumerated() where s > bestScore {
                    bestScore = s
                    best = i
                }
                guard best >= 0 else { break }
                let box = boxes[best]
                let channel = spread(box).channel
                let sorted = box.sorted { a, b in
                    switch channel {
                    case 0: return a.r < b.r
                    case 1: return a.g < b.g
                    default: return a.b < b.b
                    }
                }
                let total = sorted.reduce(0) { $0 + $1.n }
                var running = 0.0
                var cut = 1
                for (i, b) in sorted.enumerated() {
                    running += b.n
                    if running >= total / 2 { cut = min(max(1, i + 1), sorted.count - 1); break }
                }
                boxes[best] = Array(sorted[..<cut])
                boxes.append(Array(sorted[cut...]))
                scores[best] = score(boxes[best])
                scores.append(score(boxes[boxes.count - 1]))
            }
            var rgb: [UInt8] = []
            for box in boxes {
                let n = box.reduce(0) { $0 + $1.n }
                let r = box.reduce(0) { $0 + $1.r * $1.n } / n
                let g = box.reduce(0) { $0 + $1.g * $1.n } / n
                let b = box.reduce(0) { $0 + $1.b * $1.n } / n
                rgb += [UInt8(min(255, r.rounded())), UInt8(min(255, g.rounded())), UInt8(min(255, b.rounded()))]
            }
            return GIFPalette(rgb: rgb)
        }
    }
}

// MARK: - Timing

public enum GIFTiming {
    /// Keeps every `step`th frame; each kept frame also shows for the dropped ones after it, so
    /// the animation lasts as long as before. Returns (source index, seconds shown).
    public static func keepEvery(_ step: Int, delays: [Double]) -> [(index: Int, delay: Double)] {
        let step = max(1, step)
        var out: [(index: Int, delay: Double)] = []
        for (i, d) in delays.enumerated() {
            if i % step == 0 {
                out.append((i, d))
            } else if !out.isEmpty {
                out[out.count - 1].delay += d
            }
        }
        return out
    }

    /// Hundredths of a second for a frame from `start` to `end` seconds into the animation, so
    /// rounding never adds up over many frames. GIF viewers treat under 2 as 10, so 2 is the least.
    public static func centiseconds(start: Double, end: Double) -> Int {
        max(2, Int((end * 100).rounded()) - Int((start * 100).rounded()))
    }
}

// MARK: - Encoder

/// Writes an animated GIF frame by frame. Frames are RGBA, 8 bits a channel, premultiplied
/// alpha (what a Core Graphics bitmap context holds), rows top first, all the same size.
public final class GIFEncoder {
    public struct Settings: Sendable {
        /// Ordered (Bayer) dithering: smoother gradients with few colours, and stable from frame
        /// to frame, so still areas stay still.
        public var dither: Bool = true
        /// Keep the previous frame's pixel when the new colour is within this distance
        /// (0…441 in RGB): hides noise that would otherwise be redrawn every frame.
        public var tolerance: Double = 0
        /// Times to repeat: 0 = forever, nil = play once.
        public var loopCount: Int? = 0
        /// Pixels less than half opaque become transparent. Frames are then written whole and
        /// cleared before the next, since unchanged pixels can't be left transparent.
        public var transparency: Bool = false

        public init() {}
    }

    public let width: Int
    public let height: Int
    public private(set) var framesWritten = 0
    private let settings: Settings
    private let palette: GIFPalette
    private let transparentIndex: Int?
    private let tableBits: Int
    private var data = Data()
    private var lookup: [Int16]
    /// What a viewer shows after the frames written so far (palette indices), for frame differences.
    private var shown: [UInt8]
    private var pending: (indices: [UInt8], rect: (x: Int, y: Int, w: Int, h: Int), delay: Double, disposal: Int)?
    private var clock = 0.0

    public init(width: Int, height: Int, palette: GIFPalette, settings: Settings = Settings()) {
        precondition(width > 0 && height > 0 && width <= 65_535 && height <= 65_535)
        self.width = width
        self.height = height
        self.settings = settings
        var colours = palette
        if colours.count > 255 { colours = GIFPalette(rgb: Array(colours.rgb.prefix(255 * 3))) }
        self.palette = colours
        // One spare entry for "transparent / unchanged" after the real colours.
        transparentIndex = colours.count
        let entries = colours.count + 1
        var bits = 1
        while (1 << bits) < entries { bits += 1 }
        tableBits = bits
        lookup = [Int16](repeating: -1, count: 1 << 18)
        shown = [UInt8](repeating: UInt8(colours.count), count: width * height)
        writeHeader()
    }

    /// Un-premultiplies one pixel.
    @inline(__always)
    static func straight(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8) -> (UInt8, UInt8, UInt8, UInt8) {
        guard a > 0, a < 255 else { return (r, g, b, a) }
        let k = 255.0 / Double(a)
        return (UInt8(min(255, Double(r) * k)), UInt8(min(255, Double(g) * k)), UInt8(min(255, Double(b) * k)), a)
    }

    private static let bayer: [Double] = ([0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5] as [Double]).map { ($0 + 0.5) / 16 - 0.5 }

    /// Adds a frame shown for `delay` seconds.
    public func add(rgba: UnsafeBufferPointer<UInt8>, bytesPerRow: Int, delay: Double) {
        let w = width, h = height
        let transparent = UInt8(transparentIndex ?? 0)
        let levels = max(2.0, pow(Double(palette.count), 1.0 / 3.0))
        let spread = settings.dither ? 255.0 / levels * 0.75 : 0
        let tol2 = settings.tolerance * settings.tolerance
        var indices = [UInt8](repeating: transparent, count: w * h)
        var minX = w, minY = h, maxX = -1, maxY = -1

        for y in 0..<h {
            let row = y * bytesPerRow
            for x in 0..<w {
                let o = row + x * 4
                let (r, g, b, a) = Self.straight(rgba[o], rgba[o + 1], rgba[o + 2], rgba[o + 3])
                let p = y * w + x
                if a < 128 {
                    indices[p] = transparent
                    if settings.transparency { minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y) }
                    continue
                }
                var rr = Double(r), gg = Double(g), bb = Double(b)
                if spread > 0 {
                    let t = Self.bayer[(y & 3) * 4 + (x & 3)] * spread
                    rr += t; gg += t; bb += t
                }
                let index = nearest(UInt8(max(0, min(255, rr))), UInt8(max(0, min(255, gg))), UInt8(max(0, min(255, bb))))
                if settings.transparency {
                    indices[p] = index
                    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                    continue
                }
                let old = shown[p]
                if old == index || (tol2 > 0 && old != transparent && distance2(Int(old), r, g, b) <= tol2) {
                    indices[p] = transparent
                } else {
                    indices[p] = index
                    shown[p] = index
                    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                }
            }
        }

        if settings.transparency {
            // Whole frames, cleared to transparent before the next one.
            flushPending()
            pending = (indices, (0, 0, w, h), delay, 2)
            return
        }
        guard maxX >= 0 else {
            // Nothing changed: the previous frame just shows for longer.
            if pending != nil { pending!.delay += delay } else { pending = ([transparent], (0, 0, 1, 1), delay, 1) }
            return
        }
        flushPending()
        let rw = maxX - minX + 1, rh = maxY - minY + 1
        var cropped = [UInt8](repeating: 0, count: rw * rh)
        for y in 0..<rh {
            let src = (minY + y) * w + minX
            for x in 0..<rw { cropped[y * rw + x] = indices[src + x] }
        }
        pending = (cropped, (minX, minY, rw, rh), delay, 1)
    }

    /// Ends the file and returns it.
    public func finish() -> Data {
        flushPending()
        data.append(0x3B)
        return data
    }

    // MARK: Writing

    private func flushPending() {
        guard let frame = pending else { return }
        pending = nil
        let start = clock
        clock += frame.delay
        let cs = GIFTiming.centiseconds(start: start, end: clock)
        // Graphic control: disposal, delay, transparent index.
        data.append(contentsOf: [0x21, 0xF9, 0x04])
        data.append(UInt8(frame.disposal << 2) | (transparentIndex != nil ? 1 : 0))
        appendShort(min(cs, 65_535))
        data.append(UInt8(transparentIndex ?? 0))
        data.append(0)
        // Image descriptor, no local colour table.
        data.append(0x2C)
        appendShort(frame.rect.x); appendShort(frame.rect.y); appendShort(frame.rect.w); appendShort(frame.rect.h)
        data.append(0)
        let minCodeSize = max(2, tableBits)
        data.append(UInt8(minCodeSize))
        let compressed = frame.indices.withUnsafeBufferPointer { GIFEncoder.lzw($0, minCodeSize: minCodeSize) }
        var i = 0
        while i < compressed.count {
            let n = min(255, compressed.count - i)
            data.append(UInt8(n))
            data.append(contentsOf: compressed[i..<(i + n)])
            i += n
        }
        data.append(0)
        framesWritten += 1
    }

    private func writeHeader() {
        data.append(contentsOf: Array("GIF89a".utf8))
        appendShort(width); appendShort(height)
        data.append(0x80 | 0x70 | UInt8(tableBits - 1))
        data.append(0)
        data.append(0)
        var table = palette.rgb
        table += [UInt8](repeating: 0, count: (1 << tableBits) * 3 - table.count)
        data.append(contentsOf: table)
        if let loops = settings.loopCount {
            data.append(contentsOf: [0x21, 0xFF, 0x0B])
            data.append(contentsOf: Array("NETSCAPE2.0".utf8))
            data.append(contentsOf: [0x03, 0x01])
            appendShort(min(max(0, loops), 65_535))
            data.append(0)
        }
    }

    private func appendShort(_ v: Int) {
        data.append(UInt8(v & 0xFF))
        data.append(UInt8((v >> 8) & 0xFF))
    }

    // MARK: Colours

    @inline(__always)
    private func distance2(_ index: Int, _ r: UInt8, _ g: UInt8, _ b: UInt8) -> Double {
        let dr = Double(palette.rgb[index * 3]) - Double(r)
        let dg = Double(palette.rgb[index * 3 + 1]) - Double(g)
        let db = Double(palette.rgb[index * 3 + 2]) - Double(b)
        return dr * dr + dg * dg + db * db
    }

    /// The closest palette colour, looked up once per 6-bit-a-channel bin and remembered.
    @inline(__always)
    private func nearest(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> UInt8 {
        let bin = (Int(r >> 2) << 12) | (Int(g >> 2) << 6) | Int(b >> 2)
        let cached = lookup[bin]
        if cached >= 0 { return UInt8(cached) }
        let cr = Int(r & 0xFC) + 2, cg = Int(g & 0xFC) + 2, cb = Int(b & 0xFC) + 2
        var best = 0
        var bestD = Int.max
        for i in 0..<palette.count {
            let dr = Int(palette.rgb[i * 3]) - cr, dg = Int(palette.rgb[i * 3 + 1]) - cg, db = Int(palette.rgb[i * 3 + 2]) - cb
            let d = 3 * dr * dr + 4 * dg * dg + 2 * db * db
            if d < bestD { bestD = d; best = i }
        }
        lookup[bin] = Int16(best)
        return UInt8(best)
    }

    // MARK: LZW

    /// GIF's variable-length LZW, with the classic open-addressed hash table (as in compress(1)).
    static func lzw(_ input: UnsafeBufferPointer<UInt8>, minCodeSize: Int) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(input.count / 2 + 16)
        var bitBuffer = 0
        var bitCount = 0
        let clear = 1 << minCodeSize
        let end = clear + 1
        var codeSize = minCodeSize + 1
        var next = end + 1
        let hashSize = 5003
        var keys = [Int](repeating: -1, count: hashSize)
        var codes = [Int](repeating: 0, count: hashSize)

        func emit(_ code: Int) {
            bitBuffer |= code << bitCount
            bitCount += codeSize
            while bitCount >= 8 {
                out.append(UInt8(bitBuffer & 0xFF))
                bitBuffer >>= 8
                bitCount -= 8
            }
        }
        /// Writes a code, then widens codes once the table has outgrown them.
        func output(_ code: Int) {
            emit(code)
            if next > (1 << codeSize) - 1 && codeSize < 12 { codeSize += 1 }
        }

        emit(clear)
        guard let first = input.first else {
            emit(end)
            if bitCount > 0 { out.append(UInt8(bitBuffer & 0xFF)) }
            return out
        }
        var prefix = Int(first)
        var i = 1
        outer: while i < input.count {
            let c = Int(input[i])
            i += 1
            let key = (c << 12) + prefix
            var h = (c << 4) ^ prefix
            if keys[h] == key { prefix = codes[h]; continue }
            if keys[h] >= 0 {
                let step = h == 0 ? 1 : hashSize - h
                repeat {
                    h -= step
                    if h < 0 { h += hashSize }
                    if keys[h] == key { prefix = codes[h]; continue outer }
                } while keys[h] >= 0
            }
            output(prefix)
            prefix = c
            if next < 4096 {
                codes[h] = next
                keys[h] = key
                next += 1
            } else {
                for k in 0..<hashSize { keys[k] = -1 }
                emit(clear)
                codeSize = minCodeSize + 1
                next = end + 1
            }
        }
        output(prefix)
        emit(end)
        if bitCount > 0 { out.append(UInt8(bitBuffer & 0xFF)) }
        return out
    }
}
