import CoreGraphics
import CoreText
import Foundation
import FitCore
import PDFKit

/// Make PDF Searchable: OCRs image-only pages on-device and adds an invisible text layer,
/// so the PDF can be searched, selected and copied. Pages that already have text are left alone.
public struct MakeSearchableTool: FileTool {
    public struct Options: ToolOptions {
        /// Comma-separated recognition languages, e.g. "en-US, de-DE". Empty = detect automatically.
        public var languages: String = ""
        /// Resolution pages are rendered at for recognition.
        public var dpi: Double = 300
        /// Leave pages that already have selectable text untouched.
        public var skipPagesWithText: Bool = true
        public var password: String = ""

        public init() {}
    }

    public let descriptor = ToolDescriptor(
        id: "make-searchable",
        name: "Make PDF Searchable",
        summary: "Recognise text in scanned PDFs so you can search and copy it.",
        categories: [.pdf],
        accepts: [.pdf],
        keywords: ["ocr", "scan", "searchable", "text layer", "recognize"],
        pickerRank: 50,
        maxParallel: 2
    )

    public init() {}

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let opts = job.options
        let doc = try PDFSupport.open(job.input, password: opts.password.isEmpty ? nil : opts.password)
        let count = doc.pageCount
        let languages = opts.languages.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let dpi = CGFloat(min(max(opts.dpi, 100), 600))

        var targets: [Int] = []
        for i in 0..<count {
            guard let page = doc.page(at: i) else { continue }
            if opts.skipPagesWithText && PDFSupport.hasText(page) { continue }
            targets.append(i)
        }
        guard !targets.isEmpty else {
            throw ToolSkip("Already searchable: every page already has selectable text.")
        }

        var recognised = 0
        var keepAlive: [PDFDocument] = []
        for (n, index) in targets.enumerated() {
            try Task.checkCancellation()
            guard let page = doc.page(at: index) else { continue }
            let image = try PDFSupport.image(of: page, dpi: dpi)
            let lines = try VisionText.recognize(image, languages: languages)
            job.progress((Double(n) + 0.8) / Double(targets.count) * 0.95)
            guard !lines.isEmpty else { continue }
            let rebuilt = try PDFSupport.redraw(page) { ctx, size in
                Self.drawInvisibleText(lines, in: ctx, pageSize: size)
            }
            keepAlive.append(rebuilt)
            PDFSupport.replacePage(at: index, in: doc, with: rebuilt)
            recognised += 1
        }
        guard recognised > 0 else {
            throw ToolSkip("No text was found to recognise on the scanned pages.")
        }

        let out = job.output(for: job.input, suffix: "-searchable", ext: "pdf")
        try PDFSupport.write(doc, to: out, expectedPages: count)
        _ = keepAlive.count
        var notes = ["Recognised text on \(recognised) page\(recognised == 1 ? "" : "s")."]
        if targets.count < count {
            notes.append("\(count - targets.count) page\(count - targets.count == 1 ? "" : "s") already had text and were left as they were.")
        }
        return ToolProduct(files: [ProducedFile(url: out)], notes: notes, detail: "On-device text recognition (Vision)")
    }

    /// Draws each recognised line as invisible text stretched to its box, so selection and
    /// search line up with what's visible on the page.
    static func drawInvisibleText(_ lines: [VisionText.Line], in ctx: CGContext, pageSize: CGSize) {
        ctx.saveGState()
        ctx.setTextDrawingMode(.invisible)
        for line in lines {
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let rect = CGRect(x: line.box.minX * pageSize.width, y: line.box.minY * pageSize.height,
                              width: line.box.width * pageSize.width, height: line.box.height * pageSize.height)
            guard rect.width > 1, rect.height > 1 else { continue }
            let fontSize = max(1, rect.height * 0.85)
            let font = CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
            let attrs: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
            ]
            let ctLine = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs) as CFAttributedString)
            let lineWidth = CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil))
            guard lineWidth > 0 else { continue }
            ctx.textMatrix = CGAffineTransform(scaleX: rect.width / lineWidth, y: 1)
            ctx.textPosition = CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.2)
            CTLineDraw(ctLine, ctx)
        }
        ctx.restoreGState()
    }
}
