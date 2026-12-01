import CoreGraphics
import Foundation
import FitCore

/// Convert Images: JPG, PNG, HEIC, WebP, TIFF, with optional resize in the same run.
/// "HEIC to JPG" in the sidebar opens this tool with the "JPG" preset.
public struct ConvertImagesTool: FileTool {
    public struct Options: ToolOptions {
        public var format: ImageFormat = .jpeg
        /// For JPG, HEIC and WebP.
        public var quality: Double = 0.9
        public var metadata: MetadataPolicy = .keep
        /// 0 = keep the pixel size; otherwise shrink so the long edge is at most this.
        public var maxLongEdge: Int = 0
        /// Fill colour behind transparent areas when converting to JPG ("white", "#RRGGBB").
        public var background: String = "white"
        /// Added to the file name ("" = same name, new extension).
        public var suffix: String = ""

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func make(_ f: ImageFormat, _ q: Double) -> Options { var o = Options(); o.format = f; o.quality = q; return o }
            return [
                ToolPreset("JPG", detail: "Works everywhere", make(.jpeg, 0.9)),
                ToolPreset("PNG", detail: "Lossless, keeps transparency", make(.png, 1)),
                ToolPreset("HEIC", detail: "Smaller than JPG, Apple devices", make(.heic, 0.8)),
                ToolPreset("WebP", detail: "For websites", make(.webp, 0.85)),
                ToolPreset("TIFF", detail: "Lossless, for print", make(.tiff, 1)),
            ]
        }
    }

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "convert-images", name: "Convert Images",
                       summary: "Change images to JPG, PNG, HEIC, WebP or TIFF.",
                       categories: [.images], accepts: [.image], isFree: true,
                       keywords: ["heic", "jpg", "jpeg", "png", "webp", "tiff", "format", "change"],
                       pickerRank: 20)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let input = job.input
        let o = job.options
        if ImageFormat.of(input) == o.format && o.maxLongEdge == 0 && o.suffix.isEmpty {
            throw ToolSkip("Already \(o.format.title).")
        }
        let loaded = try ImageIOSupport.load(input, maxPixelSize: o.maxLongEdge > 0 ? o.maxLongEdge : nil)
        job.progress(0.4)
        let ext = ImageToolSupport.fileExtension(for: o.format, input: input)
        // Same format and no suffix would collide with the original; the saver adds " 2", which is fine,
        // but a clear suffix is friendlier.
        let suffix = (o.suffix.isEmpty && ImageFormat.of(input) == o.format) ? "-converted" : o.suffix
        let out = job.output(for: input, suffix: suffix, ext: ext)
        try ImageToolSupport.encode(loaded.image, quality: o.quality, format: o.format,
                                    metadata: ImageIOSupport.metadata(from: loaded.properties, policy: o.metadata),
                                    background: ImageToolSupport.color(from: o.background), to: out)
        var notes: [String] = []
        if loaded.hasAlpha && !o.format.supportsAlpha {
            notes.append("Transparent areas were filled with \(o.background) (JPG has no transparency).")
        }
        let detail = o.format.isLossy ? "\(o.format.title) · quality \(ImageToolSupport.percent(o.quality))" : o.format.title
        return ToolProduct(file: out, notes: notes, detail: detail)
    }
}
