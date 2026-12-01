import CoreGraphics
import Foundation
import FitCore
import ImageIO
import PDFKit

/// PDF to Images: each page as JPG, PNG or HEIC at 72/150/300 DPI.
public struct PDFToImagesTool: FileTool {
    public struct Options: ToolOptions {
        public var format: ImageFormat = .jpeg
        /// Dots per inch: 72 screen, 150 standard, 300 print.
        public var dpi: Double = 150
        /// Pages to export, e.g. "1-3, 7". "all" = every page.
        public var pages: String = "all"
        public var quality: Double = 0.85
        public var password: String = ""

        public init() {}

        public static var presets: [ToolPreset<PDFToImagesTool.Options>] {
            var jpg = Options(); jpg.format = .jpeg; jpg.dpi = 150
            var png = Options(); png.format = .png; png.dpi = 300
            var screen = Options(); screen.format = .jpeg; screen.dpi = 72
            var heic = Options(); heic.format = .heic; heic.dpi = 150
            return [
                ToolPreset("JPG 150 DPI", detail: "Good for sharing", jpg),
                ToolPreset("PNG 300 DPI", detail: "Sharp, for print", png),
                ToolPreset("Screen 72 DPI", detail: "Small previews", screen),
                ToolPreset("HEIC 150 DPI", detail: "Smallest files", heic),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "pdf-to-images",
        name: "PDF to Images",
        summary: "Save PDF pages as JPG, PNG or HEIC.",
        categories: [.pdf],
        accepts: [.pdf],
        keywords: ["pdf to jpg", "pdf to png", "export pages", "render"],
        pickerRank: 35
    )

    public init() {}

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let opts = job.options
        guard opts.dpi >= 18 && opts.dpi <= 1200 else {
            throw ToolFailure("\(Int(opts.dpi)) DPI is out of range.", suggestion: "Use 72, 150 or 300.")
        }
        guard opts.format != .gif else {
            throw ToolFailure("GIF isn't offered for pages.", suggestion: "Choose JPG, PNG or HEIC.")
        }
        let doc = try PDFSupport.open(job.input, password: opts.password.isEmpty ? nil : opts.password)
        let count = doc.pageCount
        let pages = try PageSelection.pages(opts.pages, pageCount: count)
        let digits = max(2, String(count).count)

        var files: [ProducedFile] = []
        var seen = Set<Int>()
        for (i, number) in pages.enumerated() where seen.insert(number).inserted {
            try Task.checkCancellation()
            guard let page = doc.page(at: number - 1) else { continue }
            let image = try PDFSupport.image(of: page, dpi: CGFloat(opts.dpi))
            let n = String(number)
            let suffix = "-page-" + String(repeating: "0", count: max(0, digits - n.count)) + n
            let url = job.output(for: job.input, suffix: suffix, ext: opts.format.fileExtension)
            var metadata: [CFString: Any] = [kCGImagePropertyOrientation: 1]
            metadata[kCGImagePropertyDPIWidth] = opts.dpi
            metadata[kCGImagePropertyDPIHeight] = opts.dpi
            try ImageIOSupport.write(image, to: url, format: opts.format, quality: opts.quality, metadata: metadata)
            files.append(ProducedFile(url: url))
            job.progress(Double(i + 1) / Double(pages.count))
        }
        return ToolProduct(files: files, notes: ["\(files.count) image\(files.count == 1 ? "" : "s") at \(Int(opts.dpi)) DPI."])
    }
}
