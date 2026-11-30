import CoreGraphics
import Foundation
import FitCore
import PDFKit

/// Merge PDFs (free). PDFs and images, in the order given, into one PDF with a bookmark per file.
public struct MergePDFsTool: FileTool {
    public struct Options: ToolOptions {
        /// Add one bookmark per merged file, named after it.
        public var bookmarks: Bool = true
        /// Page size for images: "fit" (the image's own size), "a4" or "letter".
        public var imagePageSize: String = "fit"
        /// Output file name without extension. Empty = "<first file>-merged".
        public var outputName: String = ""

        public init() {}
    }

    public let descriptor = ToolDescriptor(
        id: "merge-pdfs",
        name: "Merge PDFs",
        summary: "Combine PDFs and images into one PDF, in the order you choose.",
        categories: [.pdf],
        accepts: [.pdf, .image],
        mode: .combine,
        isFree: true,
        keywords: ["combine", "join", "append", "bookmarks"],
        pickerRank: 15
    )

    public init() {}

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let opts = job.options
        let merged = PDFDocument()
        var sources: [PDFDocument] = [] // kept alive until written
        var marks: [(label: String, pageIndex: Int)] = []

        for (i, url) in job.inputs.enumerated() {
            try Task.checkCancellation()
            let source: PDFDocument
            if FileKind.of(url) == .image {
                let loaded = try ImageIOSupport.load(url)
                let size = PDFImageHelpers.pageSize(opts.imagePageSize, imageWidth: loaded.width, imageHeight: loaded.height,
                                                    dpi: PDFImageHelpers.dpi(of: url))
                let margin = opts.imagePageSize.lowercased() == "fit" ? 0 : 36.0
                let rect = PDFImageHelpers.fitRect(imageWidth: loaded.width, imageHeight: loaded.height, in: size, margin: margin)
                let image = PDFImageHelpers.jpegBackedImage(loaded.image, quality: 0.9) ?? loaded.image
                source = try PDFImageHelpers.imagePageDocument(image, pageSize: size, imageRect: rect)
            } else {
                source = try PDFSupport.open(url)
            }
            sources.append(source)
            let first = merged.pageCount
            for p in 0..<source.pageCount {
                guard let page = source.page(at: p) else { continue }
                merged.insert(PDFSupport.copy(page), at: merged.pageCount)
            }
            if merged.pageCount > first {
                marks.append((url.deletingPathExtension().lastPathComponent, first))
            }
            job.progress(Double(i + 1) / Double(job.inputs.count) * 0.8)
        }
        guard merged.pageCount > 0 else { throw ToolFailure("None of the files had pages to merge.") }

        if opts.bookmarks && marks.count > 1 {
            let root = PDFOutline()
            merged.outlineRoot = root
            for (n, mark) in marks.enumerated() {
                guard let page = merged.page(at: mark.pageIndex) else { continue }
                let item = PDFOutline()
                item.label = mark.label
                let bounds = page.bounds(for: .cropBox)
                item.destination = PDFDestination(page: page, at: CGPoint(x: bounds.minX, y: bounds.maxY))
                root.insertChild(item, at: n)
            }
        }

        let name = opts.outputName.trimmingCharacters(in: .whitespaces)
        let fileName = name.isEmpty
            ? OutputNaming.fileName(for: job.inputs[0], suffix: "-merged", ext: "pdf")
            : OutputNaming.sanitize(name) + ".pdf"
        let out = job.output(named: fileName)
        try PDFSupport.write(merged, to: out, expectedPages: merged.pageCount)
        _ = sources.count
        return ToolProduct(file: out, notes: ["\(job.inputs.count) files, \(merged.pageCount) pages."])
    }
}
