import CoreGraphics
import Foundation
import FitCore
import PDFKit

/// Add Page Numbers: draws "1", "Page 1", "Page 1 of 9" or "1 / 9" on each page as real vector
/// text (selectable, sharp at any zoom). Pages are redrawn like Sign PDF does, so form fields on
/// numbered pages are flattened; web links are kept.
public struct AddPageNumbersTool: FileTool {
    public struct Options: ToolOptions {
        /// "bottom-center", "bottom-right", "bottom-left", "top-center", "top-right" or "top-left".
        public var position: String = "bottom-center"
        /// "n" → 1, "page-n" → Page 1, "page-n-of-total" → Page 1 of 9, "n-of-total" → 1 / 9.
        public var format: String = "n"
        /// The number the first page gets. Every page counts, so with the cover skipped the next
        /// page shows 2; start at 0 to number it 1.
        public var startAt: Int = 1
        /// Leave the first page (a cover) without a number.
        public var skipFirstPage: Bool = false
        /// Text size in points.
        public var fontSize: Int = 11
        /// Distance from the page edge, in points (72 = 1 inch).
        public var margin: Int = 28
        public var password: String = ""

        public init() {}

        public static var presets: [ToolPreset<AddPageNumbersTool.Options>] {
            var ofTotal = Options(); ofTotal.format = "page-n-of-total"; ofTotal.position = "bottom-right"
            var cover = Options(); cover.skipFirstPage = true; cover.startAt = 0
            var top = Options(); top.position = "top-right"; top.format = "page-n"
            return [
                ToolPreset("Bottom centre", detail: "1, 2, 3", Options()),
                ToolPreset("Page 1 of N", detail: "Bottom right", ofTotal),
                ToolPreset("Skip the cover", detail: "Second page is 1", cover),
                ToolPreset("Top right", detail: "Page 1, Page 2", top),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "add-page-numbers",
        name: "Add Page Numbers",
        summary: "Number the pages of a PDF, in the corner or centre you choose.",
        categories: [.pdf],
        accepts: [.pdf],
        keywords: ["page numbers", "numbering", "paginate", "footer", "header", "bates"],
        pickerRank: 45
    )

    public init() {}

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let opts = job.options
        guard (4...144).contains(opts.fontSize) else {
            throw ToolFailure("A text size of \(opts.fontSize) pt is out of range.", suggestion: "Use 8 to 24 pt.")
        }
        guard opts.margin >= 0 else { throw ToolFailure("The margin can't be negative.") }
        guard opts.startAt >= 0 else { throw ToolFailure("Page numbers start at 0 or more.") }
        let position = opts.position.lowercased()
        guard Self.positions.contains(position) else {
            throw ToolFailure("“\(opts.position)” isn't a position.", suggestion: "Use bottom-center, bottom-right, bottom-left, top-center, top-right or top-left.")
        }

        let doc = try PDFSupport.open(job.input, password: opts.password.isEmpty ? nil : opts.password)
        let count = doc.pageCount
        let first = opts.skipFirstPage ? 1 : 0
        guard first < count else {
            throw ToolSkip("This PDF has only one page, and it's set to be skipped.")
        }
        let total = opts.startAt + count - 1

        var keepAlive: [PDFDocument] = []
        var droppedLinks = 0
        for index in first..<count {
            try Task.checkCancellation()
            let label = try Self.label(number: opts.startAt + index, total: total, format: opts.format)
            droppedLinks += try PDFPageOverlay.rebuild(index, in: doc, keepAlive: &keepAlive) { ctx, size in
                Self.drawNumber(label, in: ctx, pageSize: size, position: position,
                                fontSize: CGFloat(opts.fontSize), margin: CGFloat(opts.margin))
            }
            job.progress(Double(index - first + 1) / Double(count - first) * 0.9)
        }

        let out = job.output(for: job.input, suffix: "-numbered", ext: "pdf")
        try PDFSupport.write(doc, to: out, expectedPages: count)
        _ = keepAlive.count
        let numbered = count - first
        var notes = ["Numbered \(numbered) page\(numbered == 1 ? "" : "s")."]
        if droppedLinks > 0 {
            notes.append("\(droppedLinks) link\(droppedLinks == 1 ? "" : "s") to other pages no longer work; web links still do.")
        }
        return ToolProduct(file: out, notes: notes)
    }

    static let positions = ["bottom-center", "bottom-right", "bottom-left", "top-center", "top-right", "top-left"]

    /// The text for one page: "7", "Page 7", "Page 7 of 9" or "7 / 9".
    static func label(number: Int, total: Int, format: String) throws -> String {
        switch format.lowercased() {
        case "n": return "\(number)"
        case "page-n": return "Page \(number)"
        case "page-n-of-total": return "Page \(number) of \(total)"
        case "n-of-total": return "\(number) / \(total)"
        default:
            throw ToolFailure("“\(format)” isn't a page number format.", suggestion: "Use n, page-n, page-n-of-total or n-of-total.")
        }
    }

    static func drawNumber(_ text: String, in ctx: CGContext, pageSize: CGSize, position: String,
                           fontSize: CGFloat, margin: CGFloat) {
        let line = PDFPageOverlay.line(text, fontSize: fontSize)
        let m = PDFPageOverlay.metrics(line)
        let inset = min(margin, max(0, min(pageSize.width, pageSize.height) / 2 - fontSize))
        let x: CGFloat
        if position.hasSuffix("left") {
            x = inset
        } else if position.hasSuffix("right") {
            x = pageSize.width - inset - m.width
        } else {
            x = (pageSize.width - m.width) / 2
        }
        let y = position.hasPrefix("top") ? pageSize.height - inset - m.ascent : inset + m.descent
        PDFPageOverlay.draw(line, at: CGPoint(x: max(0, x), y: y), in: ctx)
    }
}
