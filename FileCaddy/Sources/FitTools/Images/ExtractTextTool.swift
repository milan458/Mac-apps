import CoreGraphics
import Foundation
import FitCore
import PDFKit

/// Extract Text (OCR): text from images and PDF pages, on-device. Saves a .txt and offers the
/// text for copying. PDF pages that already have real text use it directly (faster, exact).
public struct ExtractTextTool: FileTool {
    public struct Options: ToolOptions {
        /// BCP-47 codes, e.g. ["en-US", "de-DE"]. Empty = detect automatically.
        public var languages: [String] = []
        /// PDFs only: which pages ("all", "1-3, 7").
        public var pages: String = "all"
        /// PDFs only: use a page's existing text instead of OCR when it has some.
        public var useEmbeddedText: Bool = true
        /// Faster, less accurate recognition.
        public var fast: Bool = false

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var fast = Options(); fast.fast = true
            var ocrAll = Options(); ocrAll.useEmbeddedText = false
            return [
                ToolPreset("Accurate", detail: "Best results", Options()),
                ToolPreset("Fast", detail: "Quicker, for clean screenshots", fast),
                ToolPreset("OCR every page", detail: "Ignore text already in the PDF", ocrAll),
            ]
        }
    }

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "extract-text", name: "Extract Text (OCR)",
                       summary: "Copy the text out of images, screenshots and scanned PDFs.",
                       categories: [.images, .pdf], accepts: [.image, .pdf],
                       keywords: ["ocr", "text", "recognize", "recognise", "scan", "copy", "screenshot"],
                       pickerRank: 50, maxParallel: 2)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let input = job.input
        let o = job.options
        let text: String
        var detail: String

        if FileKind.of(input) == .pdf {
            let doc = try PDFSupport.open(input)
            let pages = try PageSelection.pages(o.pages, pageCount: doc.pageCount)
            var parts: [String] = []
            var ocrCount = 0
            for (i, number) in pages.enumerated() {
                try Task.checkCancellation()
                guard let page = doc.page(at: number - 1) else { continue }
                var pageText: String
                if o.useEmbeddedText && PDFSupport.hasText(page) {
                    pageText = page.string ?? ""
                } else {
                    let image = try PDFSupport.image(of: page, dpi: 300)
                    pageText = VisionText.plainText(try VisionText.recognize(image, languages: o.languages, fast: o.fast))
                    ocrCount += 1
                }
                pageText = pageText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !pageText.isEmpty {
                    parts.append(pages.count > 1 ? "— Page \(number) —\n\(pageText)" : pageText)
                }
                job.progress(Double(i + 1) / Double(pages.count) * 0.95)
            }
            text = parts.joined(separator: "\n\n")
            detail = "\(pages.count) page\(pages.count == 1 ? "" : "s")"
            if ocrCount > 0 { detail += " · \(ocrCount) recognised with OCR" }
        } else {
            // Vision works well at moderate sizes; very large images only slow it down.
            let loaded = try ImageIOSupport.load(input, maxPixelSize: 4096)
            job.progress(0.2)
            text = VisionText.plainText(try VisionText.recognize(loaded.image, languages: o.languages, fast: o.fast))
            detail = o.fast ? "Fast recognition" : "Accurate recognition"
        }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ToolSkip("No text was found.") }
        let out = job.output(for: input, suffix: "-text", ext: "txt")
        do {
            try (trimmed + "\n").write(to: out, atomically: true, encoding: .utf8)
        } catch {
            throw ToolFailure("Couldn't write the text file.")
        }
        let words = trimmed.split(whereSeparator: { $0.isWhitespace }).count
        return ToolProduct(files: [ProducedFile(url: out)], text: trimmed, detail: "\(detail) · \(words) words")
    }
}
