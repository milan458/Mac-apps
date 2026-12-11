import CoreGraphics
import CoreVideo
import Foundation
import FitCore
import Vision

/// Remove Object: erases a thing or person from a photo and fills the gap from the rest of the
/// picture, on this Mac. You mark the area the way Redact Image does (a box, plus more boxes as
/// numbers), or let Vision find the people. The fill is FitCore's exemplar-based inpainting
/// (no model to download); pixels outside the area are never changed.
public struct RemoveObjectTool: FileTool {
    public struct Options: ToolOptions {
        /// "area": the box below (and any extra boxes); "people": everyone Vision finds.
        public var mode: String = "area"
        /// The box as fractions of the picture, measured from its top-left corner.
        public var areaX: Double = 0.4
        public var areaY: Double = 0.4
        public var areaWidth: Double = 0.2
        public var areaHeight: Double = 0.2
        /// More boxes, in percent of the picture: "left, top, width, height", separated by ";" or new lines.
        public var moreAreas: String = ""
        /// Grows what's removed by this share of the picture's shorter side (in tenths of a percent),
        /// so soft edges and shadows go too.
        public var grow: Int = 5
        public var metadata: MetadataPolicy = .keep
        public var quality: Double = 0.92

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var people = Options(); people.mode = "people"; people.grow = 10
            var corner = Options(); corner.areaX = 0.7; corner.areaY = 0.85; corner.areaWidth = 0.28; corner.areaHeight = 0.12
            var bottom = Options(); bottom.areaX = 0; bottom.areaY = 0.88; bottom.areaWidth = 1; bottom.areaHeight = 0.12
            return [
                ToolPreset("Remove an area", detail: "Mark the box to erase", Options()),
                ToolPreset("Remove people", detail: "Everyone this Mac can find", people),
                ToolPreset("Date stamp in the corner", detail: "Bottom-right corner", corner),
                ToolPreset("Caption along the bottom", detail: "A strip across the bottom", bottom),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "remove-object",
        name: "Remove Object",
        summary: "Erase a person or thing from a photo and fill the gap from the rest of the picture, on this Mac.",
        categories: [.images],
        accepts: [.image],
        keywords: ["remove object", "remove object from photo", "erase", "eraser", "remove person", "remove people",
                   "magic eraser", "clean up", "retouch", "inpaint", "remove photobomber", "remove date stamp", "remove watermark"],
        pickerRank: 62,
        maxParallel: 2
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let mode = o.mode.lowercased()
        guard ["area", "people"].contains(mode) else {
            throw ToolFailure("“\(o.mode)” isn't a way to choose what to remove.", suggestion: "Use area or people.")
        }
        let loaded = try ImageIOSupport.load(input)
        let image = loaded.image
        let (pixels, w, h) = try Self.rgba(image)
        job.progress(0.05)

        var mask = InpaintMask(width: w, height: h)
        if mode == "area" {
            guard o.areaWidth > 0, o.areaHeight > 0, o.areaX >= 0, o.areaY >= 0, o.areaX < 1, o.areaY < 1 else {
                throw ToolFailure("The area to remove is empty or off the picture.", suggestion: "Give it a width and height above 0.")
            }
            mask.add(fractionX: o.areaX, y: o.areaY, width: o.areaWidth, height: o.areaHeight)
            for box in try Self.extraAreas(o.moreAreas) {
                mask.add(fractionX: box.0, y: box.1, width: box.2, height: box.3)
            }
        } else {
            mask = try Self.peopleMask(image, width: w, height: h)
            guard mask.fraction > 0.001 else {
                throw ToolSkip("No people found in this photo. Mark the area to remove instead.")
            }
        }
        let growPixels = Int((Double(min(w, h)) * Double(min(max(o.grow, 0), 100)) / 1000).rounded())
        mask = mask.dilated(by: growPixels)
        guard mask.fraction < 0.6 else {
            throw ToolFailure("That's most of the picture (\(Int(mask.fraction * 100))%), so there isn't enough left to fill it from.",
                              suggestion: mode == "people" ? "Mark a smaller area instead of removing everyone." : "Mark a smaller area.")
        }
        job.status("Filling in…")
        let engine = InpaintingEngines.current()
        let filled = try engine.fill(RGBAImage(width: w, height: h, pixels: pixels), mask: mask,
                                     progress: { job.progress(0.1 + $0 * 0.8) },
                                     isCancelled: { Task.isCancelled })
        try Task.checkCancellation()
        let result = try Self.image(filled, like: image)
        job.progress(0.92)

        let format = ImageToolSupport.keepFormat(for: input, hasAlpha: loaded.hasAlpha)
        let out = job.output(for: input, suffix: "-removed", ext: ImageToolSupport.fileExtension(for: format, input: input))
        try ImageIOSupport.write(result, to: out, format: format, quality: format.isLossy ? o.quality : nil,
                                 metadata: ImageIOSupport.metadata(from: loaded.properties, policy: o.metadata))
        let share = max(1, Int((mask.fraction * 100).rounded()))
        var notes = ["Filled \(share)% of the picture from its surroundings."]
        notes.append("Works best on backgrounds like sky, grass, walls or sand. Check edges and repeated patterns before you share it.")
        return ToolProduct(file: out, notes: notes, detail: "\(engine.name) · \(mode == "people" ? "People" : "Marked area")")
    }

    /// "70, 85, 25, 10; 5, 5, 10, 10" → boxes as fractions.
    static func extraAreas(_ text: String) throws -> [(Double, Double, Double, Double)] {
        var out: [(Double, Double, Double, Double)] = []
        for chunk in text.split(whereSeparator: { $0 == ";" || $0.isNewline }) {
            let numbers = chunk.split(whereSeparator: { $0 == "," || $0 == " " || $0 == "\t" }).compactMap { Double($0) }
            guard !chunk.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            guard numbers.count == 4, numbers[2] > 0, numbers[3] > 0 else {
                throw ToolFailure("“\(chunk.trimmingCharacters(in: .whitespaces))” isn't an area.",
                                  suggestion: "Give each area as left, top, width, height in percent, e.g. 70, 85, 25, 10.")
            }
            out.append((numbers[0] / 100, numbers[1] / 100, numbers[2] / 100, numbers[3] / 100))
        }
        return out
    }

    // MARK: Pixels

    static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    static func rgba(_ image: CGImage) throws -> ([UInt8], Int, Int) {
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let ok = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { throw ToolFailure("Not enough memory to open this picture.") }
        return (pixels, w, h)
    }

    static func image(_ filled: RGBAImage, like original: CGImage) throws -> CGImage {
        // The context owns its memory, so the image never points at a buffer that goes away.
        guard let ctx = CGContext(data: nil, width: filled.width, height: filled.height, bitsPerComponent: 8,
                                  bytesPerRow: filled.width * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { throw ToolFailure("Not enough memory to make the result picture.") }
        let rowBytes = filled.width * 4
        filled.pixels.withUnsafeBytes { source in
            guard let base = source.baseAddress else { return }
            for y in 0..<filled.height {
                (data + y * ctx.bytesPerRow).copyMemory(from: base + y * rowBytes, byteCount: rowBytes)
            }
        }
        guard let image = ctx.makeImage() else { throw ToolFailure("Couldn't make the result picture.") }
        return image
    }

    /// Everyone Vision finds, as a mask the size of the picture.
    static func peopleMask(_ image: CGImage, width w: Int, height h: Int) throws -> InpaintMask {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .accurate
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } catch {
            throw ToolFailure("This Mac couldn't look for people in the photo (\(error.localizedDescription)).",
                              suggestion: "Mark the area to remove instead.")
        }
        guard let buffer = request.results?.first?.pixelBuffer else {
            throw ToolSkip("No people found in this photo. Mark the area to remove instead.")
        }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let mw = CVPixelBufferGetWidth(buffer), mh = CVPixelBufferGetHeight(buffer)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        guard let base = CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to: UInt8.self), mw > 0, mh > 0 else {
            throw ToolSkip("No people found in this photo. Mark the area to remove instead.")
        }
        var mask = InpaintMask(width: w, height: h)
        for y in 0..<h {
            let my = min(mh - 1, y * mh / h)
            for x in 0..<w {
                let mx = min(mw - 1, x * mw / w)
                if base[my * stride + mx] > 100 { mask.bits[y * w + x] = true }
            }
        }
        return mask
    }
}

/// How the gap is filled. Today: FitCore's exemplar inpainting. MODEL SEAM: a Core ML inpainting
/// model (for example LaMa, once its weights' licence is cleared and it's downloaded after asking)
/// would be another `InpaintingEngine`, chosen in `InpaintingEngines.current()` when installed,
/// with the exemplar fill kept as the fallback.
protocol InpaintingEngine: Sendable {
    var name: String { get }
    func fill(_ image: RGBAImage, mask: InpaintMask, progress: @escaping (Double) -> Void,
              isCancelled: @escaping () -> Bool) throws -> RGBAImage
}

struct ExemplarInpaintingEngine: InpaintingEngine {
    let name = "Exemplar fill"

    func fill(_ image: RGBAImage, mask: InpaintMask, progress: @escaping (Double) -> Void,
              isCancelled: @escaping () -> Bool) throws -> RGBAImage {
        try ExemplarInpainting.fill(image, mask: mask, progress: progress, isCancelled: isCancelled)
    }
}

enum InpaintingEngines {
    static func current() -> InpaintingEngine {
        // MODEL SEAM: return a Core ML engine here when its model is installed.
        ExemplarInpaintingEngine()
    }
}
