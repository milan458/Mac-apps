import CoreGraphics
import CoreImage
import Foundation
import FitCore

/// Enhance Photos: one-click fixes and looks with Core Image, in batch. "Auto" applies the
/// adjustments Core Image suggests for each photo (`autoAdjustmentFilters`: exposure, vibrance,
/// tone curve, highlights and shadows, and straightening of a tilted horizon is left out). The looks
/// are Apple's photo effects: black and white (Mono), Noir, sepia, inverted colours, warmer or
/// cooler. Photos are read upright and saved with their metadata (camera, date, location).
public struct EnhancePhotosTool: FileTool {
    public struct Options: ToolOptions {
        /// "auto", "bw", "noir", "sepia", "invert", "warmer" or "cooler".
        public var effect: String = "auto"
        /// 0…1: how much of the effect to apply (1 = all of it).
        public var strength: Double = 1
        /// "keep", "jpeg", "png" or "heic".
        public var format: String = "keep"
        public var quality: Double = 0.92
        public var metadata: MetadataPolicy = .keep

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func make(_ effect: String, _ strength: Double = 1) -> Options {
                var o = Options(); o.effect = effect; o.strength = strength; return o
            }
            return [
                ToolPreset("Auto enhance", detail: "Fix dull, dark or flat photos", make("auto")),
                ToolPreset("Black & white", detail: "Classic greyscale", make("bw")),
                ToolPreset("Noir", detail: "High-contrast black & white", make("noir")),
                ToolPreset("Sepia", detail: "Old-photo brown tones", make("sepia", 0.8)),
                ToolPreset("Invert colours", detail: "Negative image", make("invert")),
                ToolPreset("Warmer", detail: "Golden, sunnier tones", make("warmer", 0.6)),
            ]
        }
    }

    static let effects = ["auto", "bw", "noir", "sepia", "invert", "warmer", "cooler"]

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "enhance-photos",
        name: "Enhance Photos",
        summary: "Fix dull photos in one click, or make them black and white, sepia, warmer or inverted.",
        categories: [.images],
        accepts: [.image],
        keywords: ["enhance", "photo enhancer", "auto fix", "improve", "black and white", "grayscale", "greyscale", "monochrome",
                   "noir", "sepia", "invert", "negative", "warm", "cool", "filter", "brighten"],
        pickerRank: 55,
        maxParallel: 3
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let effect = o.effect.lowercased()
        guard Self.effects.contains(effect) else {
            throw ToolFailure("“\(o.effect)” isn't an effect.", suggestion: "Use auto, bw, noir, sepia, invert, warmer or cooler.")
        }
        guard (0...1).contains(o.strength) else { throw ToolFailure("The strength must be between 0 and 1.") }
        guard o.strength > 0 else { throw ToolSkip("The strength is 0, so nothing would change.") }
        let loaded = try ImageIOSupport.load(input)
        job.progress(0.2)

        let format: ImageFormat
        switch o.format.lowercased() {
        case "keep", "": format = ImageToolSupport.keepFormat(for: input, hasAlpha: loaded.hasAlpha)
        default:
            guard let f = ImageFormat(rawValue: o.format.lowercased()), f != .gif else {
                throw ToolFailure("“\(o.format)” isn't a format Enhance Photos can save.", suggestion: "Use keep, jpeg, png or heic.")
            }
            format = f
        }

        let result = try Self.apply(effect, strength: o.strength, to: loaded.image)
        try Task.checkCancellation()
        job.progress(0.8)

        let out = job.output(for: input, suffix: Self.suffix(effect), ext: ImageToolSupport.fileExtension(for: format, input: input))
        try ImageIOSupport.write(result.image, to: out, format: format, quality: format.isLossy ? o.quality : nil,
                                 metadata: ImageIOSupport.metadata(from: loaded.properties, policy: o.metadata))
        var notes = result.notes
        if ImageFormat.of(input) == .gif { notes.append("GIFs are saved as a still picture of their first frame.") }
        return ToolProduct(file: out, notes: notes, detail: "\(result.title) · \(format.title)")
    }

    static func suffix(_ effect: String) -> String {
        switch effect {
        case "auto": return "-enhanced"
        case "invert": return "-inverted"
        default: return "-\(effect)"
        }
    }

    /// The photo with the effect applied, blended with the original by `strength`.
    static func apply(_ effect: String, strength: Double, to image: CGImage) throws -> (image: CGImage, title: String, notes: [String]) {
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let original = CIImage(cgImage: image)
        let extent = original.extent
        var filtered = original
        var notes: [String] = []
        let title: String
        // Inverting works on the stored values, so white becomes exactly black; the rest work in
        // Core Image's usual linear light.
        var context = CIContext(options: [.cacheIntermediates: false])
        switch effect {
        case "auto":
            let filters = original.autoAdjustmentFilters(options: [.redEye: false])
            guard !filters.isEmpty else {
                throw ToolSkip("This photo already looks balanced, so Auto enhance has nothing to change.")
            }
            for f in filters {
                f.setValue(filtered, forKey: kCIInputImageKey)
                guard let next = f.outputImage else { continue }
                filtered = next
            }
            let names = filters.compactMap { Self.adjustmentName($0.name) }
            title = "Auto enhance"
            if !names.isEmpty { notes.append("Adjusted " + names.joined(separator: ", ") + ".") }
        case "bw":
            filtered = original.applyingFilter("CIPhotoEffectMono")
            title = "Black & white"
        case "noir":
            filtered = original.applyingFilter("CIPhotoEffectNoir")
            title = "Noir"
        case "sepia":
            filtered = original.applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: 1.0])
            title = "Sepia"
        case "invert":
            context = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: NSNull()])
            filtered = original.applyingFilter("CIColorInvert")
            title = "Inverted"
        case "warmer", "cooler":
            // A gentle shift of red against blue; strength scales it.
            let d = (effect == "warmer" ? 1.0 : -1.0) * 0.12
            filtered = original.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 1 + d, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: 1 + d * 0.25, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 1 - d, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputBiasVector": CIVector(x: d * 0.1, y: 0, z: -d * 0.1, w: 0),
            ])
            title = effect == "warmer" ? "Warmer" : "Cooler"
        default:
            throw ToolFailure("“\(effect)” isn't an effect.")
        }
        if strength < 0.999 {
            filtered = filtered.applyingFilter("CIDissolveTransition", parameters: [kCIInputTargetImageKey: original, kCIInputTimeKey: 1 - strength])
        }
        let final = filtered.cropped(to: extent)
        guard let out = context.createCGImage(final, from: extent, format: .RGBA8, colorSpace: space) else {
            throw ToolFailure("Not enough memory to process this photo.", suggestion: "Try a smaller photo.")
        }
        return (out, title, notes)
    }

    static func adjustmentName(_ filter: String) -> String? {
        switch filter {
        case "CIFaceBalance": return "skin tones"
        case "CIVibrance": return "colour"
        case "CIToneCurve": return "contrast"
        case "CIHighlightShadowAdjust": return "highlights and shadows"
        case "CIExposureAdjust": return "brightness"
        default: return nil
        }
    }
}
