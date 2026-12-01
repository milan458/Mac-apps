import CoreGraphics
import Foundation
import FitCore
import ImageIO

/// Rotate & Flip Images: turns or mirrors many images at once, or fixes photos that show sideways
/// in apps that ignore the EXIF orientation. Where the format allows, only the orientation tag
/// changes, so the image data is copied untouched (lossless); otherwise the pixels are rotated.
public struct RotateFlipImagesTool: FileTool {
    public struct Options: ToolOptions {
        public enum Action: String, Codable, Sendable, CaseIterable {
            case rotateRight, rotateLeft, rotate180, flipHorizontal, flipVertical
            /// Apply the EXIF orientation to the pixels and reset the tag to "up".
            case fixOrientation
        }

        public enum Method: String, Codable, Sendable, CaseIterable {
            /// Tag only for JPG and HEIC (no quality loss), pixels for everything else.
            case automatic
            /// Change the orientation tag only; the image data is copied as is.
            case tagOnly
            /// Rotate the pixels and reset the tag, for apps that ignore the tag.
            case pixels
        }

        public var action: Action = .rotateRight
        public var method: Method = .automatic
        /// For JPG and HEIC when the pixels are rotated.
        public var quality: Double = 0.95

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var right = Options(); right.action = .rotateRight
            var left = Options(); left.action = .rotateLeft
            var mirror = Options(); mirror.action = .flipHorizontal
            var fix = Options(); fix.action = .fixOrientation
            return [
                ToolPreset("Rotate right", detail: "90° clockwise", right),
                ToolPreset("Rotate left", detail: "90° counterclockwise", left),
                ToolPreset("Mirror", detail: "Flip left to right, e.g. selfies", mirror),
                ToolPreset("Fix sideways photos", detail: "For apps and websites that show photos sideways", fix),
            ]
        }
    }

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "rotate-flip-images", name: "Rotate & Flip Images",
                       summary: "Rotate or mirror many images at once, and fix photos that show sideways.",
                       categories: [.images], accepts: [.image],
                       keywords: ["rotate", "flip", "mirror", "turn", "sideways", "orientation", "exif", "upright", "90"],
                       pickerRank: 45)
    }

    // MARK: Orientation maths

    /// EXIF orientations (1…8) as 2×2 matrices acting on centred pixel coordinates (x right, y down),
    /// mapping stored pixels to how they are displayed.
    static let orientationMatrices: [Int: [Int]] = [
        1: [1, 0, 0, 1],
        2: [-1, 0, 0, 1],   // mirrored left to right
        3: [-1, 0, 0, -1],  // 180°
        4: [1, 0, 0, -1],   // mirrored top to bottom
        5: [0, 1, 1, 0],    // mirrored, then 90° counterclockwise (transpose)
        6: [0, -1, 1, 0],   // 90° clockwise
        7: [0, -1, -1, 0],  // mirrored, then 90° clockwise (transverse)
        8: [0, 1, -1, 0],   // 90° counterclockwise
    ]

    /// The display transform of an action, in the same matrix form.
    static func matrix(for action: Options.Action) -> [Int] {
        switch action {
        case .rotateRight: return orientationMatrices[6]!
        case .rotateLeft: return orientationMatrices[8]!
        case .rotate180: return orientationMatrices[3]!
        case .flipHorizontal: return orientationMatrices[2]!
        case .flipVertical: return orientationMatrices[4]!
        case .fixOrientation: return orientationMatrices[1]!
        }
    }

    /// The orientation tag that shows the image as `action` applied after `current`.
    static func orientation(applying action: Options.Action, to current: Int) -> Int {
        let a = matrix(for: action)
        let b = orientationMatrices[(1...8).contains(current) ? current : 1]!
        let m = [a[0] * b[0] + a[1] * b[2], a[0] * b[1] + a[1] * b[3],
                 a[2] * b[0] + a[3] * b[2], a[2] * b[1] + a[3] * b[3]]
        return orientationMatrices.first { $0.value == m }?.key ?? 1
    }

    // MARK: Running

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let input = job.input
        let o = job.options
        let props = ImageIOSupport.properties(input)
        let current = (props[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1

        if o.action == .fixOrientation {
            guard current != 1 else { throw ToolSkip("Already upright: the pixels and the orientation tag agree.") }
            return try rotatePixels(job, suffix: "-upright", detail: "Orientation applied to the pixels")
        }

        let suffix: String
        switch o.action {
        case .flipHorizontal, .flipVertical: suffix = "-flipped"
        default: suffix = "-rotated"
        }
        let format = ImageFormat.of(input)
        let useTag: Bool
        switch o.method {
        case .tagOnly: useTag = true
        case .pixels: useTag = false
        case .automatic: useTag = format == .jpeg || format == .heic
        }
        if useTag {
            let target = Self.orientation(applying: o.action, to: current)
            if let out = try changeTag(job, to: target, suffix: suffix) {
                return ToolProduct(file: out, detail: "Orientation tag changed · lossless")
            }
            let product = try rotatePixels(job, suffix: suffix, detail: "Pixels rotated")
            return ToolProduct(files: product.files,
                               notes: ["This format's orientation tag can't be changed losslessly, so the pixels were rotated instead."],
                               detail: product.detail)
        }
        return try rotatePixels(job, suffix: suffix, detail: "Pixels rotated")
    }

    /// Copies the compressed image data with a new orientation tag. nil when ImageIO can't do it
    /// for this file (the caller then rotates the pixels).
    private func changeTag(_ job: ToolJob<Options>, to orientation: Int, suffix: String) throws -> URL? {
        let input = job.input
        guard let source = CGImageSourceCreateWithURL(input as CFURL, nil), let type = CGImageSourceGetType(source),
              CGImageSourceGetCount(source) == 1 else { return nil }
        let out = job.output(for: input, suffix: suffix)
        guard let dest = CGImageDestinationCreateWithURL(out as CFURL, type, 1, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageDestinationOrientation: orientation]
        guard CGImageDestinationCopyImageSource(dest, source, opts as CFDictionary, nil) else {
            try? FileManager.default.removeItem(at: out)
            return nil
        }
        job.progress(0.8)
        let written = (ImageIOSupport.properties(out)[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        guard written == orientation else {
            try? FileManager.default.removeItem(at: out)
            return nil
        }
        return out
    }

    /// Decodes upright, applies the action to the pixels and saves with the tag reset to "up".
    private func rotatePixels(_ job: ToolJob<Options>, suffix: String, detail: String) throws -> ToolProduct {
        let input = job.input
        let o = job.options
        let loaded = try ImageIOSupport.load(input)
        job.progress(0.3)
        guard let image = Self.transformed(loaded.image, by: o.action) else {
            throw ToolFailure("Not enough memory to rotate this image.")
        }
        job.progress(0.6)
        let format = ImageToolSupport.keepFormat(for: input, hasAlpha: loaded.hasAlpha)
        let out = job.output(for: input, suffix: suffix, ext: ImageToolSupport.fileExtension(for: format, input: input))
        try ImageIOSupport.write(image, to: out, format: format, quality: format.isLossy ? o.quality : nil,
                                 metadata: ImageIOSupport.metadata(from: loaded.properties, policy: .keep))
        var notes: [String] = []
        if format.isLossy {
            notes.append("Saved again at \(ImageToolSupport.percent(o.quality)) quality because the pixels were rotated.")
        }
        return ToolProduct(files: [ProducedFile(url: out)], notes: notes, detail: detail)
    }

    /// The upright image rotated or flipped as displayed.
    static func transformed(_ image: CGImage, by action: Options.Action) -> CGImage? {
        let w = image.width, h = image.height
        let swaps = action == .rotateRight || action == .rotateLeft
        let ow = swaps ? h : w, oh = swaps ? w : h
        guard action != .fixOrientation else { return image }
        guard let ctx = ImageIOSupport.bitmapContext(width: ow, height: oh, like: image) else { return nil }
        // Core Graphics space: origin bottom-left, y up.
        switch action {
        case .rotateRight:
            ctx.translateBy(x: 0, y: CGFloat(oh))
            ctx.rotate(by: -.pi / 2)
        case .rotateLeft:
            ctx.translateBy(x: CGFloat(ow), y: 0)
            ctx.rotate(by: .pi / 2)
        case .rotate180:
            ctx.translateBy(x: CGFloat(w), y: CGFloat(h))
            ctx.rotate(by: .pi)
        case .flipHorizontal:
            ctx.translateBy(x: CGFloat(w), y: 0)
            ctx.scaleBy(x: -1, y: 1)
        case .flipVertical:
            ctx.translateBy(x: 0, y: CGFloat(h))
            ctx.scaleBy(x: 1, y: -1)
        case .fixOrientation:
            break
        }
        ctx.interpolationQuality = .none
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }
}
