import CoreGraphics
import Foundation
import FitCore
import PDFKit

/// Images to PDF: one page per image, A4 / Letter / fitted to the image.
public struct ImagesToPDFTool: FileTool {
    public struct Options: ToolOptions {
        /// "fit", "a4" or "letter". A4 and Letter turn landscape for landscape images.
        public var pageSize: String = "fit"
        /// Margin in points (72 = 1 inch). Ignored for "fit".
        public var margin: Double = 36
        /// "given" (drop order), "name" or "date".
        public var order: String = "given"
        /// Re-encode images as JPEG at `quality`, scaled to at most `maxPixelSize`, for a small PDF.
        public var compressImages: Bool = true
        public var quality: Double = 0.8
        public var maxPixelSize: Int = 2400
        /// Output file name without extension. Empty = "<first image>.pdf".
        public var outputName: String = ""

        public init() {}

        public static var presets: [ToolPreset<ImagesToPDFTool.Options>] {
            var fit = Options(); fit.pageSize = "fit"
            var a4 = Options(); a4.pageSize = "a4"
            var letter = Options(); letter.pageSize = "letter"
            var original = Options(); original.compressImages = false
            return [
                ToolPreset("Fit to image", fit),
                ToolPreset("A4", a4),
                ToolPreset("Letter", letter),
                ToolPreset("Full quality", detail: "Keeps images exactly as they are", original),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "images-to-pdf",
        name: "Images to PDF",
        summary: "Turn photos and scans into one PDF.",
        categories: [.pdf, .images],
        accepts: [.image],
        mode: .combine,
        keywords: ["jpg to pdf", "png to pdf", "heic to pdf", "scan", "photos to pdf"],
        pickerRank: 30
    )

    public init() {}

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let opts = job.options
        let inputs = Self.ordered(job.inputs, by: opts.order)
        let fileName: String = {
            let name = opts.outputName.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { return OutputNaming.sanitize(name) + ".pdf" }
            return OutputNaming.fileName(for: inputs[0], suffix: "", ext: "pdf")
        }()
        let out = job.output(named: fileName)

        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let ctx = CGContext(out as CFURL, mediaBox: &mediaBox, nil) else {
            throw ToolFailure("Couldn't create the PDF.")
        }
        let fit = opts.pageSize.lowercased() == "fit"
        for (i, url) in inputs.enumerated() {
            try Task.checkCancellation()
            let loaded = try ImageIOSupport.load(url, maxPixelSize: opts.compressImages ? max(256, opts.maxPixelSize) : nil)
            var image = loaded.image
            if opts.compressImages && !loaded.hasAlpha,
               let jpeg = PDFImageHelpers.jpegBackedImage(image, quality: opts.quality) {
                image = jpeg
            }
            // Page size from the original pixel size so downsampling doesn't shrink the page.
            let original = ImageIOSupport.pixelSize(url) ?? (loaded.width, loaded.height)
            let pageSize = PDFImageHelpers.pageSize(opts.pageSize, imageWidth: original.width, imageHeight: original.height,
                                                    dpi: PDFImageHelpers.dpi(of: url))
            var pageBox = CGRect(origin: .zero, size: pageSize)
            let rect = PDFImageHelpers.fitRect(imageWidth: loaded.width, imageHeight: loaded.height, in: pageSize,
                                               margin: fit ? 0 : opts.margin)
            let pageInfo: [CFString: Any] = [kCGPDFContextMediaBox: NSData(bytes: &pageBox, length: MemoryLayout<CGRect>.size)]
            ctx.beginPDFPage(pageInfo as CFDictionary)
            ctx.interpolationQuality = .high
            ctx.draw(image, in: rect)
            ctx.endPDFPage()
            job.progress(Double(i + 1) / Double(inputs.count) * 0.95)
        }
        ctx.closePDF()
        try PDFSupport.verify(out, expectedPages: inputs.count)
        return ToolProduct(file: out, notes: ["\(inputs.count) page\(inputs.count == 1 ? "" : "s")."])
    }

    static func ordered(_ urls: [URL], by order: String) -> [URL] {
        switch order.lowercased() {
        case "name":
            return urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        case "date":
            func date(_ u: URL) -> Date {
                if let d = ImageIOSupport.captureDate(u) { return d }
                let attrs = try? FileManager.default.attributesOfItem(atPath: u.path)
                return (attrs?[.creationDate] as? Date) ?? (attrs?[.modificationDate] as? Date) ?? .distantPast
            }
            return urls.map { ($0, date($0)) }.sorted { $0.1 < $1.1 }.map(\.0)
        default:
            return urls
        }
    }
}
