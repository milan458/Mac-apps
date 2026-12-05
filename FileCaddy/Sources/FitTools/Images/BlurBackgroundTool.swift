import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import FitCore
import Vision

/// Blur Background: finds the subject with Vision (the same on-device subject lifting as Remove
/// Background, falling back to person segmentation), then blurs everything behind it with Core
/// Image's masked variable blur, feathered at the edge, like Portrait mode.
public struct BlurBackgroundTool: FileTool {
    public struct Options: ToolOptions {
        /// "soft", "medium" or "strong".
        public var amount: String = "soft"
        /// Darken the corners a little.
        public var vignette: Bool = false
        public var metadata: MetadataPolicy = .keep
        /// For JPG and HEIC.
        public var quality: Double = 0.92

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var strong = Options(); strong.amount = "strong"
            var portrait = Options(); portrait.amount = "medium"; portrait.vignette = true
            return [
                ToolPreset("Soft", detail: "A gentle blur behind the subject", Options()),
                ToolPreset("Strong", detail: "Background turned to a smooth wash", strong),
                ToolPreset("Portrait", detail: "Soft blur with darker corners", portrait),
            ]
        }
    }

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "blur-background", name: "Blur Background",
                       summary: "Blur the background of photos behind the person or subject, like Portrait mode.",
                       categories: [.images], accepts: [.image],
                       keywords: ["blur background", "blur background photo", "portrait mode", "bokeh", "background", "depth", "focus",
                                  "subject", "person"],
                       pickerRank: 55, maxParallel: 2)
    }

    /// Blur radius as a share of the photo's shorter side.
    static func radiusFactor(_ amount: String) -> Double? {
        switch amount.lowercased() {
        case "soft": return 0.008
        case "medium": return 0.013
        case "strong": return 0.024
        default: return nil
        }
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        guard let factor = Self.radiusFactor(o.amount) else {
            throw ToolFailure("“\(o.amount)” isn't a blur amount.", suggestion: "Use soft, medium or strong.")
        }
        let input = job.input
        let loaded = try ImageIOSupport.load(input)
        let image = loaded.image
        job.progress(0.1)

        let (maskBuffer, engine) = try Self.subjectMask(for: image)
        try Task.checkCancellation()
        job.progress(0.45)

        let original = CIImage(cgImage: image)
        let extent = original.extent
        var mask = CIImage(cvPixelBuffer: maskBuffer)
        mask = mask.transformed(by: CGAffineTransform(scaleX: extent.width / mask.extent.width, y: extent.height / mask.extent.height))
        mask = try Self.gray(mask).cropped(to: extent)

        let context = CIContext(options: [.cacheIntermediates: false])
        let coverage = Self.average(mask, context: context)
        guard coverage > 0.004 else {
            throw ToolSkip("No person or clear subject was found in this photo, so there's nothing to keep sharp.")
        }
        guard coverage < 0.97 else {
            throw ToolSkip("The subject fills the whole photo, so there's no background to blur.")
        }

        let shortSide = Double(min(extent.width, extent.height))
        let radius = max(3, shortSide * factor)
        let feather = max(1.5, shortSide * 0.0025)
        let soft = mask.clampedToExtent().applyingGaussianBlur(sigma: feather).cropped(to: extent)
        let inverse = try Self.filter("CIColorMatrix", [
            kCIInputImageKey: soft,
            "inputRVector": CIVector(x: -1, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: -1, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: -1, y: 0, z: 0, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBiasVector": CIVector(x: 1, y: 1, z: 1, w: 1),
        ])
        // Blur grows from the subject's edge outwards, so hair and shoulders blend in.
        var background = try Self.filter("CIMaskedVariableBlur", [
            kCIInputImageKey: original.clampedToExtent(),
            "inputMask": inverse.clampedToExtent(),
            kCIInputRadiusKey: radius,
        ]).cropped(to: extent)
        if o.vignette {
            background = try Self.filter("CIVignette", [
                kCIInputImageKey: background,
                kCIInputIntensityKey: 0.6,
                kCIInputRadiusKey: 1.6,
            ]).cropped(to: extent)
        }
        let result = try Self.filter("CIBlendWithMask", [
            kCIInputImageKey: original,
            kCIInputBackgroundImageKey: background,
            kCIInputMaskImageKey: soft,
        ]).cropped(to: extent)
        try Task.checkCancellation()
        job.progress(0.75)

        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? srgb
        guard let output = context.createCGImage(result, from: extent, format: .RGBA8, colorSpace: space) else {
            throw ToolFailure("Couldn't build the blurred photo.", suggestion: "Try again; very large photos may need more memory.")
        }
        let format = ImageToolSupport.keepFormat(for: input, hasAlpha: loaded.hasAlpha)
        let out = job.output(for: input, suffix: "-blurred-background", ext: ImageToolSupport.fileExtension(for: format, input: input))
        try ImageIOSupport.write(output, to: out, format: format, quality: format.isLossy ? o.quality : nil,
                                 metadata: ImageIOSupport.metadata(from: loaded.properties, policy: o.metadata))
        var notes = ["Kept \(Int((coverage * 100).rounded()))% of the photo sharp (the subject) and blurred the rest."]
        if ImageFormat.of(input) == .gif { notes.append("GIFs are saved as a still picture of their first frame.") }
        notes.append("Check the edges: fine hair and see-through things can come out partly blurred.")
        return ToolProduct(file: out, notes: notes, detail: "\(engine) · \(o.amount.capitalized)\(o.vignette ? " · vignette" : "")")
    }

    /// The subject as a mask (1 = subject): Vision's subject lifting, else its person segmentation.
    static func subjectMask(for image: CGImage) throws -> (CVPixelBuffer, String) {
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        let subject = VNGenerateForegroundInstanceMaskRequest()
        var visionError: Error?
        do {
            try handler.perform([subject])
            if let observation = subject.results?.first, !observation.allInstances.isEmpty {
                let buffer = try observation.generateScaledMaskForImage(forInstances: observation.allInstances, from: handler)
                return (buffer, "Vision subject")
            }
        } catch {
            visionError = error
        }
        let person = VNGeneratePersonSegmentationRequest()
        person.qualityLevel = .accurate
        person.outputPixelFormat = kCVPixelFormatType_OneComponent8
        do {
            try handler.perform([person])
            if let buffer = person.results?.first?.pixelBuffer {
                return (buffer, "Vision person")
            }
        } catch {
            if visionError == nil { visionError = error }
        }
        if let visionError {
            throw ToolFailure("Finding the subject isn't available on this Mac right now.",
                              suggestion: "It needs macOS 14 and Apple's on-device model. (\(visionError.localizedDescription))")
        }
        throw ToolSkip("No person or clear subject was found in this photo, so there's nothing to keep sharp.")
    }

    /// A one-channel mask as grey (the value copied to red, green and blue, fully opaque).
    static func gray(_ mask: CIImage) throws -> CIImage {
        try filter("CIColorMatrix", [
            kCIInputImageKey: mask,
            "inputRVector": CIVector(x: 1, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 1, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: 1, y: 0, z: 0, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1),
        ])
    }

    /// The mask's mean value, 0…1.
    static func average(_ mask: CIImage, context: CIContext) -> Double {
        guard let f = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: mask, kCIInputExtentKey: CIVector(cgRect: mask.extent)]),
              let out = f.outputImage else { return 0 }
        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(out, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8,
                       colorSpace: CGColorSpaceCreateDeviceRGB())
        return Double(pixel[0]) / 255
    }

    static func filter(_ name: String, _ parameters: [String: Any]) throws -> CIImage {
        guard let f = CIFilter(name: name, parameters: parameters), let out = f.outputImage else {
            throw ToolFailure("Core Image's \(name) isn't available on this Mac.", suggestion: "Restart FileCaddy and try again.")
        }
        return out
    }
}
