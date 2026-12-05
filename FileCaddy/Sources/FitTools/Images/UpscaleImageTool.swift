import CoreGraphics
import CoreImage
import Foundation
import FitCore

/// Upscale Image: enlarges 2×, 3× or 4× with Core Image, in steps of at most 2× (Lanczos, which
/// keeps edges crisper than the usual smooth resize), with luminance-only sharpening after each
/// step so edges stay clean without colour fringes, and an optional clean-up of JPEG noise first
/// so it isn't enlarged too. Resampling happens in linear light, as Core Image does by default.
public struct UpscaleImageTool: FileTool {
    public struct Options: ToolOptions {
        /// "2", "3" or "4" times larger.
        public var scale: String = "2"
        /// "off", "gentle", "normal" or "strong".
        public var sharpen: String = "normal"
        /// Smooth out JPEG blocks and noise before enlarging.
        public var reduceNoise: Bool = false
        /// "keep", "png", "jpeg" or "heic".
        public var format: String = "keep"
        public var quality: Double = 0.92
        public var metadata: MetadataPolicy = .keep

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func make(_ s: String, _ sharpen: String = "normal", denoise: Bool = false) -> Options {
                var o = Options(); o.scale = s; o.sharpen = sharpen; o.reduceNoise = denoise; return o
            }
            return [
                ToolPreset("2× larger", detail: "Double the width and height", make("2")),
                ToolPreset("4× larger", detail: "Small icons and thumbnails", make("4")),
                ToolPreset("Old JPEG", detail: "2×, noise smoothed first", make("2", "gentle", denoise: true)),
                ToolPreset("Screenshot or art", detail: "2×, extra crisp edges", make("2", "strong")),
            ]
        }
    }

    /// The largest side a result may have.
    static let maxSide = 16_384

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "upscale-image",
        name: "Upscale Image",
        summary: "Make small images two to four times larger with less blur.",
        categories: [.images],
        accepts: [.image],
        keywords: ["upscale", "enlarge", "bigger", "enhance", "super resolution", "increase resolution", "2x", "4x", "sharpen"],
        pickerRank: 65,
        maxParallel: 2
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        guard let factor = Int(o.scale.trimmingCharacters(in: CharacterSet(charactersIn: " x×"))), (2...4).contains(factor) else {
            throw ToolFailure("“\(o.scale)” isn't a size to upscale to.", suggestion: "Use 2, 3 or 4.")
        }
        let strength: Double
        switch o.sharpen.lowercased() {
        case "off", "none": strength = 0
        case "gentle": strength = 0.6
        case "normal": strength = 1
        case "strong": strength = 1.6
        default: throw ToolFailure("“\(o.sharpen)” isn't a sharpening level.", suggestion: "Use off, gentle, normal or strong.")
        }
        let loaded = try ImageIOSupport.load(input)
        let w = loaded.width * factor, h = loaded.height * factor
        guard max(w, h) <= Self.maxSide, w * h <= 268_000_000 else {
            throw ToolFailure("At \(factor)× this image would be \(w)×\(h) pixels, larger than FileCaddy can make.",
                              suggestion: factor > 2 ? "Try 2× instead." : "This image is already large; it doesn't need upscaling.")
        }
        job.progress(0.1)

        let format: ImageFormat
        switch o.format.lowercased() {
        case "keep", "": format = ImageToolSupport.keepFormat(for: input, hasAlpha: loaded.hasAlpha)
        default:
            guard let f = ImageFormat(rawValue: o.format.lowercased()), f != .gif else {
                throw ToolFailure("“\(o.format)” isn't a format Upscale Image can save.", suggestion: "Use keep, png, jpeg or heic.")
            }
            format = f
        }
        let image = try Self.upscale(loaded.image, factor: factor, sharpen: strength, reduceNoise: o.reduceNoise)
        try Task.checkCancellation()
        job.progress(0.8)

        let out = job.output(for: input, suffix: "-\(factor)x", ext: ImageToolSupport.fileExtension(for: format, input: input))
        try ImageIOSupport.write(image, to: out, format: format, quality: format.isLossy ? o.quality : nil,
                                 metadata: ImageIOSupport.metadata(from: loaded.properties, policy: o.metadata))
        var notes = ["\(loaded.width)×\(loaded.height) → \(w)×\(h)."]
        if ImageFormat.of(input) == .gif { notes.append("GIFs are saved as a still picture of their first frame.") }
        return ToolProduct(file: out, notes: notes, detail: "\(factor)× · Lanczos and sharpening · \(format.title)")
    }

    /// The enlarged image, exactly `factor` times the size.
    static func upscale(_ image: CGImage, factor: Int, sharpen: Double, reduceNoise: Bool) throws -> CGImage {
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CIContext(options: [.cacheIntermediates: false])
        var current = CIImage(cgImage: image)
        var width = CGFloat(image.width), height = CGFloat(image.height)
        if reduceNoise {
            current = current.clampedToExtent()
                .applyingFilter("CINoiseReduction", parameters: ["inputNoiseLevel": 0.02, "inputSharpness": 0.4])
                .cropped(to: CGRect(x: 0, y: 0, width: width, height: height))
        }
        var remaining = Double(factor)
        while remaining > 1.001 {
            let step = remaining >= 2 ? 2.0 : remaining
            let nextW = (width * step).rounded(), nextH = (height * step).rounded()
            current = current.clampedToExtent()
                .applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: step, kCIInputAspectRatioKey: 1.0])
                .cropped(to: CGRect(x: 0, y: 0, width: nextW, height: nextH))
            if sharpen > 0 {
                current = current.clampedToExtent()
                    .applyingFilter("CISharpenLuminance", parameters: [kCIInputSharpnessKey: 0.3 * sharpen])
                    .cropped(to: CGRect(x: 0, y: 0, width: nextW, height: nextH))
            }
            width = nextW
            height = nextH
            remaining /= step
        }
        let target = CGRect(x: 0, y: 0, width: image.width * factor, height: image.height * factor)
        if sharpen > 0 {
            current = current.clampedToExtent()
                .applyingFilter("CIUnsharpMask", parameters: [kCIInputRadiusKey: 0.9 * Double(factor), kCIInputIntensityKey: 0.35 * sharpen])
                .cropped(to: target)
        }
        guard let result = context.createCGImage(current.cropped(to: target), from: target, format: .RGBA8, colorSpace: space) else {
            throw ToolFailure("Not enough memory to upscale this image.", suggestion: "Try 2× instead, or a smaller image.")
        }
        return result
    }
}
