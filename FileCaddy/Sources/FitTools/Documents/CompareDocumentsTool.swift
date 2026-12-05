import CoreGraphics
import CoreImage
import CoreText
import FitCore
import Foundation
import PDFKit

/// Compare Documents: two versions in, a report of what changed out. Text from TXT, Markdown,
/// Word, RTF, OpenDocument and PDF is compared word by word or line by line (`TextDiff` in
/// FitCore, on Swift's `CollectionDifference`) and saved as an HTML page or a PDF (WebKit) with
/// insertions and deletions highlighted. The visual mode renders both PDFs' pages, finds the
/// pixels that differ with Core Image and boxes the changed areas side by side.
public struct CompareDocumentsTool: FileTool {
    public struct Options: ToolOptions {
        /// "words", "lines" or "visual" (PDF pages as pictures).
        public var compare: String = "words"
        /// "html" or "pdf". The visual comparison is always a PDF.
        public var output: String = "html"
        /// Spaces and line breaks don't count as changes.
        public var ignoreWhitespace: Bool = true
        public var ignoreCase: Bool = false

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var lines = Options(); lines.compare = "lines"
            var pdf = Options(); pdf.output = "pdf"
            var visual = Options(); visual.compare = "visual"; visual.output = "pdf"
            return [
                ToolPreset("Highlight changes", detail: "The new text with edits marked, as a web page", Options()),
                ToolPreset("Line by line", detail: "Only changed lines, numbered", lines),
                ToolPreset("Report as PDF", detail: "Highlighted changes to print or send", pdf),
                ToolPreset("Spot changes in PDF pages", detail: "Pages side by side, changes boxed", visual),
            ]
        }
    }

    static let textExtensions: Set<String> = ["txt", "text", "md", "markdown", "csv", "tsv", "log", "json", "xml", "html", "htm"]
    static let richExtensions: Set<String> = ["docx", "docm", "dotx", "doc", "rtf", "odt"]

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "compare-documents",
        name: "Compare Documents",
        summary: "See what changed between two versions of a document, with insertions and deletions highlighted.",
        categories: [.files, .pdf],
        accepts: [.pdf, .other],
        mode: .combine,
        keywords: ["compare", "text compare", "diff", "difference", "compare pdf", "pdf compare", "compare word documents",
                   "track changes", "what changed", "redline", "versions", "compare text", "changes"],
        pickerRank: 70
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        guard job.inputs.count == 2 else {
            throw ToolFailure("Compare Documents needs exactly two files: the old version, then the new one.",
                              suggestion: job.inputs.count < 2 ? "Add the other version too." : "Remove all but the two versions to compare.")
        }
        let old = job.inputs[0], new = job.inputs[1]
        let compare = o.compare.lowercased()
        guard ["words", "lines", "visual"].contains(compare) else {
            throw ToolFailure("“\(o.compare)” isn't a way to compare.", suggestion: "Use words, lines or visual.")
        }
        let output = o.output.lowercased()
        guard ["html", "pdf"].contains(output) else {
            throw ToolFailure("“\(o.output)” isn't a report format.", suggestion: "Use html or pdf.")
        }
        let name = "\(old.deletingPathExtension().lastPathComponent) vs \(new.deletingPathExtension().lastPathComponent)"

        if compare == "visual" {
            guard old.pathExtension.lowercased() == "pdf", new.pathExtension.lowercased() == "pdf" else {
                throw ToolFailure("The visual comparison works on two PDFs.", suggestion: "Pick Highlight changes to compare the text instead.")
            }
            return try await Self.visual(old: old, new: new, to: job.output(named: name + ".pdf"), progress: job.progress)
        }

        let oldText = try await Self.text(of: old)
        job.progress(0.2)
        let newText = try await Self.text(of: new)
        job.progress(0.4)
        let options = TextDiff.Options(ignoreWhitespace: o.ignoreWhitespace, ignoreCase: o.ignoreCase)
        let (html, summary) = TextDiff.report(old: oldText, new: newText, oldName: old.lastPathComponent, newName: new.lastPathComponent,
                                              style: compare == "lines" ? .lines : .words, options: options)
        try Task.checkCancellation()
        guard !summary.isIdentical else {
            throw ToolSkip("No differences: “\(old.lastPathComponent)” and “\(new.lastPathComponent)” have the same text"
                + (o.ignoreWhitespace ? " (spacing aside)." : "."))
        }
        job.progress(0.6)

        let out: URL
        if output == "pdf" {
            out = job.output(named: name + ".pdf")
            let size = Locale.current.region?.identifier == "US" ? PDFImageHelpers.letter : PDFImageHelpers.a4
            _ = try await MarkdownToPDFTool.renderPDF(html: html, title: "Changes: \(name)", baseURL: nil, pageSize: size,
                                                      pageNumbers: true, offline: true, to: out)
        } else {
            out = job.output(named: name + ".html")
            try DocumentSupport.write(html, to: out)
        }
        job.progress(1)
        var notes = [summary.wordsText + "."]
        if compare == "lines" { notes.append(summary.linesText + ".") }
        notes.append("Compared “\(old.lastPathComponent)” (old) with “\(new.lastPathComponent)” (new). Add the files the other way round to swap them.")
        if [old, new].contains(where: { $0.pathExtension.lowercased() == "pdf" }) {
            notes.append("PDFs are compared by their text; pictures and layout aren't. Use Spot changes in PDF pages for those.")
        }
        return ToolProduct(file: out, notes: notes, detail: compare == "lines" ? "Line by line" : "Word by word")
    }

    // MARK: Text

    /// The plain text of a document.
    static func text(of url: URL) async throws -> String {
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" {
            guard let doc = PDFDocument(url: url) else { throw ToolFailure.unreadable(url) }
            if doc.isLocked {
                throw ToolFailure("“\(url.lastPathComponent)” is locked with a password.", suggestion: "Unlock it with Add / Remove Password first.")
            }
            var pages: [String] = []
            for i in 0..<doc.pageCount {
                pages.append(doc.page(at: i)?.string ?? "")
            }
            let text = pages.joined(separator: "\n\n")
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ToolFailure("“\(url.lastPathComponent)” has no text to compare: it looks like a scan.",
                                  suggestion: "Run Make PDF Searchable on it first, or pick Spot changes in PDF pages.")
            }
            return text
        }
        if textExtensions.contains(ext) || DocumentSupport.markdownExtensions.contains(ext) {
            return try DocumentSupport.string(from: url)
        }
        if richExtensions.contains(ext) {
            return try await MainActor.run { try DocumentSupport.read(url).string }
        }
        throw ToolFailure("Compare Documents can't read “\(url.lastPathComponent)”.",
                          suggestion: "It compares text, Markdown, Word, RTF, OpenDocument and PDF files.")
    }

    // MARK: Visual

    static let renderScale: CGFloat = 1.5 // 108 dpi

    /// Renders both PDFs' pages, boxes what differs, and saves the pages side by side.
    static func visual(old: URL, new: URL, to out: URL, progress: ProgressSink) async throws -> ToolProduct {
        guard let a = PDFDocument(url: old) else { throw ToolFailure.unreadable(old) }
        guard let b = PDFDocument(url: new) else { throw ToolFailure.unreadable(new) }
        for (doc, url) in [(a, old), (b, new)] where doc.isLocked {
            throw ToolFailure("“\(url.lastPathComponent)” is locked with a password.", suggestion: "Unlock it with Add / Remove Password first.")
        }
        let count = max(a.pageCount, b.pageCount)
        guard count > 0 else { throw ToolFailure("These PDFs have no pages.") }
        let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let pdf = CGContext(out as CFURL, mediaBox: &box, nil) else {
            throw ToolFailure("Couldn't create the report.", suggestion: "Check the disk has free space.")
        }
        var changedPages: [Int] = []
        var areas = 0
        for i in 0..<count {
            try Task.checkCancellation()
            let pa = i < a.pageCount ? a.page(at: i) : nil
            let pb = i < b.pageCount ? b.page(at: i) : nil
            // Both pages at the new page's size, so the same spot lines up.
            let imageB = pb.flatMap { render($0, size: nil) }
            let imageA = pa.flatMap { render($0, size: imageB.map { CGSize(width: $0.width, height: $0.height) }) }
            let shown = imageB ?? imageA
            let pixel = CGSize(width: shown?.width ?? 918, height: shown?.height ?? 1188)
            var boxes: [ChangedAreas.Box] = []
            if let imageA, let imageB {
                boxes = differences(imageA, imageB, context: context)
            }
            let onlyOne = (imageA == nil) != (imageB == nil)
            if !boxes.isEmpty || onlyOne {
                changedPages.append(i + 1)
                areas += boxes.count
            }
            drawSheet(in: pdf, page: i + 1, old: imageA, new: imageB, pixelSize: pixel, boxes: boxes,
                      oldName: old.lastPathComponent, newName: new.lastPathComponent)
            progress(Double(i + 1) / Double(count) * 0.97)
        }
        pdf.closePDF()
        guard !changedPages.isEmpty else {
            try? FileManager.default.removeItem(at: out)
            throw ToolSkip("No differences: every page of the two PDFs looks the same.")
        }
        progress(1)
        let list = changedPages.count > 12 ? changedPages.prefix(12).map(String.init).joined(separator: ", ") + "…"
            : changedPages.map(String.init).joined(separator: ", ")
        var notes = ["Changes on \(changedPages.count == 1 ? "page" : "pages") \(list)."]
        if a.pageCount != b.pageCount {
            notes.append("The old version has \(a.pageCount) page\(a.pageCount == 1 ? "" : "s"), the new one \(b.pageCount).")
        }
        notes.append("Pages are compared as pictures: text that moved down a line marks everything after it.")
        return ToolProduct(file: out, notes: notes, detail: "\(areas) changed area\(areas == 1 ? "" : "s") · Core Image")
    }

    /// A page drawn upright on white, stretched to `size` when given.
    static func render(_ page: PDFPage, size: CGSize?) -> CGImage? {
        guard let image = try? PDFSupport.image(of: page, dpi: 72 * renderScale) else { return nil }
        guard let size, Int(size.width) != image.width || Int(size.height) != image.height else { return image }
        guard let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(origin: .zero, size: size))
        return ctx.makeImage()
    }

    /// The changed areas between two same-size pictures, in pixels from the top-left: Core
    /// Image's difference blend, then `ChangedAreas` groups the pixels that differ.
    static func differences(_ a: CGImage, _ b: CGImage, context: CIContext) -> [ChangedAreas.Box] {
        let ciA = CIImage(cgImage: a), ciB = CIImage(cgImage: b)
        guard let filter = CIFilter(name: "CIDifferenceBlendMode") else { return [] }
        filter.setValue(ciB, forKey: kCIInputImageKey)
        filter.setValue(ciA, forKey: kCIInputBackgroundImageKey)
        guard let diff = filter.outputImage?.cropped(to: ciA.extent),
              let image = context.createCGImage(diff, from: ciA.extent) else { return [] }
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let data = ctx.data else { return [] }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let px = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        // A bitmap context's first row in memory is the top of the picture.
        return ChangedAreas.boxes(width: w, height: h, cell: 6, minPixels: 3, padding: 4) { x, y in
            let o = (y * w + x) * 4
            return max(px[o], px[o + 1], px[o + 2]) > 48
        }
    }

    /// One report page: the old page on the left, the new one on the right, changes boxed in red.
    static func drawSheet(in pdf: CGContext, page: Int, old: CGImage?, new: CGImage?, pixelSize: CGSize, boxes: [ChangedAreas.Box],
                          oldName: String, newName: String) {
        let scale = 1 / renderScale
        let pageSize = CGSize(width: pixelSize.width * scale, height: pixelSize.height * scale)
        let gap: CGFloat = 24, header: CGFloat = 44, margin: CGFloat = 24
        var media = CGRect(x: 0, y: 0, width: margin * 2 + pageSize.width * 2 + gap, height: margin * 2 + pageSize.height + header)
        pdf.beginPage(mediaBox: &media)
        pdf.setFillColor(CGColor(gray: 0.95, alpha: 1))
        pdf.fill(media)
        let red = CGColor(red: 0.89, green: 0.16, blue: 0.13, alpha: 1)
        for (index, image) in [old, new].enumerated() {
            let origin = CGPoint(x: margin + CGFloat(index) * (pageSize.width + gap), y: margin)
            let frame = CGRect(origin: origin, size: pageSize)
            label(index == 0 ? "Before · \(oldName) · page \(page)" : "After · \(newName) · page \(page)",
                  at: CGPoint(x: origin.x, y: margin + pageSize.height + 14), in: pdf)
            if let image {
                pdf.draw(image, in: frame)
            } else {
                pdf.setFillColor(CGColor(gray: 1, alpha: 1))
                pdf.fill(frame)
                label(index == 0 ? "No page \(page) in the old version" : "No page \(page) in the new version",
                      at: CGPoint(x: frame.minX + 24, y: frame.midY), in: pdf, colour: red)
            }
            pdf.setStrokeColor(CGColor(gray: 0.75, alpha: 1))
            pdf.setLineWidth(0.5)
            pdf.stroke(frame)
            guard image != nil else { continue }
            pdf.setStrokeColor(red)
            pdf.setFillColor(red.copy(alpha: 0.08) ?? red)
            pdf.setLineWidth(1.5)
            for b in boxes {
                // Pixels from the top-left → points from the bottom-left of this frame.
                let r = CGRect(x: frame.minX + CGFloat(b.x) * scale,
                               y: frame.minY + pageSize.height - CGFloat(b.y + b.height) * scale,
                               width: CGFloat(b.width) * scale, height: CGFloat(b.height) * scale)
                pdf.fill(r)
                pdf.stroke(r)
            }
        }
        pdf.endPage()
    }

    static func label(_ text: String, at point: CGPoint, in ctx: CGContext, colour: CGColor = CGColor(gray: 0.2, alpha: 1)) {
        let font = CTFontCreateWithName("Helvetica" as CFString, 11, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): colour,
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs) as CFAttributedString)
        ctx.saveGState()
        ctx.textPosition = point
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
}
