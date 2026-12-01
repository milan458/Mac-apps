import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import FitCore
import Vision

/// Remove Background: on-device subject lifting (Vision, macOS 14), in batch, with a
/// transparent, white or custom-colour background.
public struct RemoveBackgroundTool: FileTool {
    public struct Options: ToolOptions {
        /// "transparent", "white", "black" or "#RRGGBB".
        public var background: String = "transparent"
        /// PNG keeps transparency; JPG/HEIC need a solid background (white is used if none is set).
        public var format: ImageFormat = .png
        public var quality: Double = 0.9
        /// Trim the result to the subject's bounds.
        public var cropToSubject: Bool = false

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var white = Options(); white.background = "white"; white.format = .jpeg
            var cropped = Options(); cropped.cropToSubject = true
            return [
                ToolPreset("Transparent PNG", detail: "Cut-out with no background", Options()),
                ToolPreset("White background", detail: "JPG on white, for product photos", white),
                ToolPreset("Sticker", detail: "Transparent, cropped to the subject", cropped),
            ]
        }
    }

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "remove-background", name: "Remove Background",
                       summary: "Cut out the subject of photos, in batch.",
                       categories: [.images], accepts: [.image],
                       keywords: ["cutout", "transparent", "subject", "lift", "bg", "erase"],
                       pickerRank: 40, maxParallel: 2)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let input = job.input
        let o = job.options
        let loaded = try ImageIOSupport.load(input)
        job.progress(0.15)

        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: loaded.image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            throw ToolFailure("Background removal isn't available on this Mac right now.",
                              suggestion: "It needs macOS 14 and Apple's on-device model. (\(error.localizedDescription))")
        }
        try Task.checkCancellation()
        guard let observation = request.results?.first, !observation.allInstances.isEmpty else {
            throw ToolSkip("No clear subject was found in this image.")
        }
        job.progress(0.6)

        let buffer: CVPixelBuffer
        do {
            buffer = try observation.generateMaskedImage(ofInstances: observation.allInstances, from: handler,
                                                          croppedToInstancesExtent: o.cropToSubject)
        } catch {
            throw ToolFailure("Couldn't cut out the subject: \(error.localizedDescription)")
        }
        let ci = CIImage(cvPixelBuffer: buffer)
        let context = CIContext(options: nil)
        guard let cutout = context.createCGImage(ci, from: ci.extent) else {
            throw ToolFailure("Couldn't build the cut-out image.")
        }
        job.progress(0.8)

        var format = o.format
        if !format.canWrite { format = .png }
        let color = ImageToolSupport.color(from: o.background)
        var image = cutout
        if let color {
            guard let flat = ImageIOSupport.flatten(cutout, onto: color) else { throw ToolFailure("Couldn't fill the background.") }
            image = flat
        }
        let out = job.output(for: input, suffix: "-cutout", ext: format.fileExtension)
        // Location and camera details are kept; the result is a new picture of the same scene.
        try ImageIOSupport.write(image, to: out, format: format, quality: format.isLossy ? o.quality : nil,
                                 metadata: ImageIOSupport.metadata(from: loaded.properties, policy: .keep))
        var notes: [String] = []
        if color == nil && !format.supportsAlpha {
            notes.append("\(format.title) has no transparency, so the background is white.")
        }
        return ToolProduct(file: out, notes: notes, detail: "\(observation.allInstances.count) subject\(observation.allInstances.count == 1 ? "" : "s") · \(format.title)")
    }
}
