import CoreGraphics
import Foundation
import FitCore

/// Crop Images: crops many images the same way, to an aspect ratio, by trimming the edges, or by
/// removing plain borders. Pixels are cut out exactly (no resampling), and the format, colour
/// profile and metadata are kept; only JPG and HEIC are saved again, at high quality.
public struct CropImagesTool: FileTool {
    public struct Options: ToolOptions {
        public enum Mode: String, Codable, Sendable, CaseIterable {
            /// Largest area with the aspect ratio `aspect`, placed by `anchor`.
            case aspect
            /// The same with `customRatio`.
            case customAspect
            /// Cut `top`, `bottom`, `left` and `right` off, in pixels or percent (`unit`).
            case edges
            /// Remove borders of one plain colour, e.g. around scans and screenshots.
            case trimBorders
        }

        public enum Anchor: String, Codable, Sendable, CaseIterable {
            case center, top, bottom, left, right
        }

        public enum Unit: String, Codable, Sendable, CaseIterable {
            case pixels, percent
        }

        public var mode: Mode = .aspect
        /// "1:1", "4:5", "16:9", "9:16", "3:2", "4:3", or any "width:height".
        public var aspect: String = "1:1"
        /// Width:height for a custom ratio, e.g. "3:2" or "1.91:1".
        public var customRatio: String = "3:2"
        /// Which part of the image to keep when cropping to a ratio.
        public var anchor: Anchor = .center
        public var unit: Unit = .pixels
        public var top: Int = 0
        public var bottom: Int = 0
        public var left: Int = 0
        public var right: Int = 0
        /// Trim borders: how different a colour can be and still count as border (0–100).
        public var tolerance: Int = 10
        /// For JPG and HEIC, which have to be saved again.
        public var quality: Double = 0.95
        public var metadata: MetadataPolicy = .keep

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var square = Options(); square.aspect = "1:1"
            var portrait = Options(); portrait.aspect = "4:5"
            var wide = Options(); wide.aspect = "16:9"
            var story = Options(); story.aspect = "9:16"
            var trim = Options(); trim.mode = .trimBorders
            return [
                ToolPreset("Square", detail: "1:1, for profile pictures and grids", square),
                ToolPreset("Portrait 4:5", detail: "Instagram feed", portrait),
                ToolPreset("Widescreen 16:9", detail: "Slides, YouTube thumbnails", wide),
                ToolPreset("Story 9:16", detail: "Stories, Reels, TikTok", story),
                ToolPreset("Trim borders", detail: "Remove plain edges around scans and screenshots", trim),
            ]
        }
    }

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "crop-images", name: "Crop Images",
                       summary: "Crop many images to a shape, trim their edges, or remove plain borders.",
                       categories: [.images], accepts: [.image],
                       keywords: ["crop", "trim", "aspect ratio", "square", "border", "cut", "edges", "instagram", "16:9"],
                       pickerRank: 40)
    }

    /// A rectangle in pixel coordinates, origin top-left.
    struct Box: Equatable {
        var x: Int, y: Int, width: Int, height: Int
    }

    /// "16:9", "1.91:1", "4x5" → width / height.
    static func ratio(_ text: String) -> Double? {
        let parts = text.replacingOccurrences(of: "x", with: ":").replacingOccurrences(of: "/", with: ":")
            .split(separator: ":").map { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 2, let w = parts[0], let h = parts[1], w > 0, h > 0 else { return nil }
        return w / h
    }

    /// The crop for an aspect ratio, or nil when the image already has it.
    static func aspectBox(width w: Int, height h: Int, ratio r: Double, anchor: Options.Anchor) -> Box? {
        var cw = w, ch = h
        if Double(w) / Double(h) > r {
            cw = max(1, Int((Double(h) * r).rounded()))
        } else {
            ch = max(1, Int((Double(w) / r).rounded()))
        }
        guard cw != w || ch != h else { return nil }
        var x = (w - cw) / 2, y = (h - ch) / 2
        switch anchor {
        case .center: break
        case .top: y = 0
        case .bottom: y = h - ch
        case .left: x = 0
        case .right: x = w - cw
        }
        return Box(x: x, y: y, width: cw, height: ch)
    }

    /// The crop for trimming each edge, or nil when nothing is trimmed.
    static func edgesBox(width w: Int, height h: Int, options o: Options) throws -> Box? {
        func px(_ v: Int, of side: Int) -> Int {
            o.unit == .percent ? Int((Double(side) * Double(max(v, 0)) / 100).rounded()) : max(v, 0)
        }
        let t = px(o.top, of: h), b = px(o.bottom, of: h), l = px(o.left, of: w), r = px(o.right, of: w)
        guard t + b + l + r > 0 else { return nil }
        guard l + r < w && t + b < h else {
            throw ToolFailure("Trimming that much would leave nothing of a \(w)×\(h) image.", suggestion: "Use smaller numbers.")
        }
        return Box(x: l, y: t, width: w - l - r, height: h - t - b)
    }

    /// The area inside borders of one plain colour (the top-left pixel's colour), or nil when there is
    /// no such border. `tolerance` is 0…100.
    static func trimmedBox(_ image: CGImage, tolerance: Int) throws -> Box? {
        let w = image.width, h = image.height
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        var p = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = p.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { throw ToolFailure("Not enough memory to look at this image.") }
        let limit = Int((Double(min(max(tolerance, 0), 100)) / 100 * 255).rounded())
        let ref = (Int(p[0]), Int(p[1]), Int(p[2]), Int(p[3]))
        func plain(_ x: Int, _ y: Int) -> Bool {
            let o = (y * w + x) * 4
            return abs(Int(p[o]) - ref.0) <= limit && abs(Int(p[o + 1]) - ref.1) <= limit
                && abs(Int(p[o + 2]) - ref.2) <= limit && abs(Int(p[o + 3]) - ref.3) <= limit
        }
        func rowPlain(_ y: Int, _ x0: Int, _ x1: Int) -> Bool { (x0..<x1).allSatisfy { plain($0, y) } }
        func colPlain(_ x: Int, _ y0: Int, _ y1: Int) -> Bool { (y0..<y1).allSatisfy { plain(x, $0) } }

        var top = 0
        while top < h && rowPlain(top, 0, w) { top += 1 }
        guard top < h else { throw ToolSkip("The whole image is one plain colour, so there's nothing to keep.") }
        var bottom = h
        while bottom > top + 1 && rowPlain(bottom - 1, 0, w) { bottom -= 1 }
        var left = 0
        while left < w - 1 && colPlain(left, top, bottom) { left += 1 }
        var right = w
        while right > left + 1 && colPlain(right - 1, top, bottom) { right -= 1 }
        let box = Box(x: left, y: top, width: right - left, height: bottom - top)
        return box == Box(x: 0, y: 0, width: w, height: h) ? nil : box
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let input = job.input
        let o = job.options
        let loaded = try ImageIOSupport.load(input)
        let w = loaded.width, h = loaded.height
        job.progress(0.3)

        let box: Box?
        switch o.mode {
        case .aspect, .customAspect:
            let text = o.mode == .customAspect ? o.customRatio : o.aspect
            guard let r = Self.ratio(text) else {
                throw ToolFailure("“\(text)” isn't a shape this tool understands.", suggestion: "Use width:height, e.g. 3:2.")
            }
            box = Self.aspectBox(width: w, height: h, ratio: r, anchor: o.anchor)
            if box == nil { throw ToolSkip("Already \(text).") }
        case .edges:
            box = try Self.edgesBox(width: w, height: h, options: o)
            if box == nil { throw ToolSkip("Nothing to trim: every edge is set to 0.") }
        case .trimBorders:
            box = try Self.trimmedBox(loaded.image, tolerance: o.tolerance)
            if box == nil { throw ToolSkip("No plain border to remove.") }
        }
        guard let b = box,
              let cropped = loaded.image.cropping(to: CGRect(x: b.x, y: b.y, width: b.width, height: b.height)) else {
            throw ToolFailure("Couldn't crop this image.")
        }
        job.progress(0.6)

        let format = ImageToolSupport.keepFormat(for: input, hasAlpha: loaded.hasAlpha)
        let out = job.output(for: input, suffix: "-cropped", ext: ImageToolSupport.fileExtension(for: format, input: input))
        try ImageIOSupport.write(cropped, to: out, format: format, quality: format.isLossy ? o.quality : nil,
                                 metadata: ImageIOSupport.metadata(from: loaded.properties, policy: o.metadata))
        var notes: [String] = []
        if format.isLossy {
            notes.append("\(format.title) can't be cropped without saving again, so it was saved at \(ImageToolSupport.percent(o.quality)) quality.")
        }
        return ToolProduct(files: [ProducedFile(url: out)], notes: notes,
                           detail: "\(w)×\(h) → \(b.width)×\(b.height)")
    }
}
