import CoreGraphics
import Foundation
import FitCore
import PDFKit

/// PDF Booklet & N-up: lays pages out on printer sheets with Core Graphics. "booklet" puts two
/// pages side by side in saddle-stitch order, so the printed stack folds into a booklet; "2" to
/// "9" put that many pages on each sheet in reading order. Pages stay vector and selectable.
public struct BookletNUpTool: FileTool {
    public struct Options: ToolOptions {
        /// "booklet", "2", "4", "6" or "9".
        public var layout: String = "booklet"
        /// "same" (the size of the pages; for a booklet, two pages wide), "a4", "letter", "a3" or "tabloid".
        public var sheet: String = "same"
        /// Several pages per sheet: "across" (left to right, then down) or "down" (top to bottom, then across).
        public var order: String = "across"
        /// Booklets: "left" (most languages) or "right" (Arabic, Hebrew, Japanese).
        public var binding: String = "left"
        /// Draw a thin line round each page.
        public var borders: Bool = false
        /// Space round the edge of each sheet, in points (72 = 1 inch).
        public var margin: Int = 18
        public var password: String = ""

        public init() {}

        public static var presets: [ToolPreset<BookletNUpTool.Options>] {
            var a4Booklet = Options(); a4Booklet.sheet = "a4"
            var letterBooklet = Options(); letterBooklet.sheet = "letter"
            var two = Options(); two.layout = "2"; two.sheet = PaperSize.defaultID()
            var four = Options(); four.layout = "4"; four.sheet = PaperSize.defaultID(); four.borders = true
            var nine = Options(); nine.layout = "9"; nine.sheet = PaperSize.defaultID(); nine.borders = true; nine.margin = 12
            return [
                ToolPreset("Booklet", detail: "Folds in half, same page size", Options()),
                ToolPreset("A4 booklet", detail: "A5 pages on A4 sheets", a4Booklet),
                ToolPreset("Letter booklet", letterBooklet),
                ToolPreset("2 per sheet", two),
                ToolPreset("4 per sheet", detail: "With borders", four),
                ToolPreset("9 per sheet", detail: "Handouts and proofs", nine),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "pdf-booklet",
        name: "PDF Booklet & N-up",
        summary: "Lay out a PDF as a fold-in-half booklet, or with 2, 4, 6 or 9 pages on each sheet.",
        categories: [.pdf],
        accepts: [.pdf],
        keywords: ["booklet", "saddle stitch", "imposition", "n-up", "2-up", "4-up", "pages per sheet", "handout",
                   "zine", "fold", "print booklet"],
        pickerRank: 55
    )

    public init() {}

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let opts = job.options
        let layout = opts.layout.trimmingCharacters(in: .whitespaces).lowercased()
        let perSheet: Int
        switch layout {
        case "booklet": perSheet = 2
        case "2", "4", "6", "9": perSheet = Int(layout) ?? 2
        default: throw ToolFailure("“\(opts.layout)” isn't a layout.", suggestion: "Use booklet, 2, 4, 6 or 9.")
        }
        let sheetChoice = opts.sheet.trimmingCharacters(in: .whitespaces).lowercased()
        let paper: PaperSize.Named?
        if sheetChoice == "same" {
            paper = nil
        } else if let named = PaperSize.named(sheetChoice) {
            paper = named
        } else {
            throw ToolFailure("“\(opts.sheet)” isn't a sheet size.", suggestion: "Use same, a4, letter, a3 or tabloid.")
        }
        let order = opts.order.lowercased() == "down" ? "down" : "across"
        let rightToLeft = opts.binding.lowercased() == "right"
        let margin = Double(max(0, min(opts.margin, 144)))

        let doc = try PDFSupport.open(job.input, password: opts.password.isEmpty ? nil : opts.password)
        let count = doc.pageCount
        guard count > 0, let firstPage = doc.page(at: 0), let firstCG = firstPage.pageRef else {
            throw ToolFailure("This PDF has no pages.")
        }
        guard layout != "booklet" || count > 1 else {
            throw ToolSkip("A booklet needs at least two pages.")
        }
        guard layout == "booklet" || count > 1 else {
            throw ToolSkip("There's only one page, so there's nothing to put side by side.")
        }
        let pageSize = PDFSupport.displaySize(of: firstCG)
        let page = (width: Double(pageSize.width), height: Double(pageSize.height))

        // Work out the sheet and the cells on it.
        let sheet: (width: Double, height: Double)
        let cells: [PageRect]
        let gap = layout == "booklet" ? 0 : max(6, margin / 2)
        if layout == "booklet" {
            if let paper {
                // Two pages side by side: the sheet is landscape.
                sheet = (max(paper.width, paper.height), min(paper.width, paper.height))
            } else {
                sheet = (page.width * 2, page.height)
            }
            let grid = Imposition.Grid(columns: 2, rows: 1, landscape: true)
            let edge = paper == nil ? 0 : margin
            cells = Imposition.cells(grid, width: sheet.width, height: sheet.height, margin: edge, gap: 0)
        } else {
            var base = page
            if let paper { base = (paper.width, paper.height) }
            let grid = Imposition.grid(perSheet: perSheet, page: page, sheet: base, margin: margin, gap: gap)
            let long = max(base.width, base.height), short = min(base.width, base.height)
            sheet = grid.landscape ? (long, short) : (short, long)
            cells = Imposition.cells(grid, width: sheet.width, height: sheet.height, margin: margin, gap: gap, order: order)
        }

        // Which page goes in each cell of each sheet side.
        var sides: [[Int?]] = []
        if layout == "booklet" {
            sides = Imposition.booklet(pageCount: count, rightToLeft: rightToLeft).map { [$0.left, $0.right] }
        } else {
            var index = 0
            while index < count {
                sides.append((0..<perSheet).map { index + $0 < count ? index + $0 : nil })
                index += perSheet
            }
        }

        let suffix = layout == "booklet" ? "-booklet" : "-\(perSheet)-up"
        let out = job.output(for: job.input, suffix: suffix, ext: "pdf")
        let writer = try PDFPageWriter(url: out)
        for (n, side) in sides.enumerated() {
            try Task.checkCancellation()
            writer.addPage(width: CGFloat(sheet.width), height: CGFloat(sheet.height)) { ctx in
                for (slot, index) in side.enumerated() {
                    guard slot < cells.count, let index, let pdfPage = doc.page(at: index), let cg = pdfPage.pageRef else { continue }
                    let shown = PDFSupport.displaySize(of: cg)
                    let cell = cells[slot]
                    var placed = PaperSize.place(width: Double(shown.width), height: Double(shown.height), in: cell, mode: "fit")
                    if layout == "booklet" {
                        // Pages meet at the fold rather than floating in the middle of each half.
                        let leftHalf = slot == 0
                        placed = PageRect(x: leftHalf ? cell.x + cell.width - placed.width : cell.x,
                                          y: placed.y, width: placed.width, height: placed.height)
                    }
                    ctx.saveGState()
                    ctx.clip(to: PDFSupport.cgRect(placed))
                    PDFSupport.draw(pdfPage, into: PDFSupport.cgRect(placed), in: ctx)
                    ctx.restoreGState()
                    if opts.borders {
                        ctx.setStrokeColor(CGColor(gray: 0.6, alpha: 1))
                        ctx.setLineWidth(0.5)
                        ctx.stroke(PDFSupport.cgRect(placed).insetBy(dx: 0.25, dy: 0.25))
                    }
                }
            }
            job.progress(Double(n + 1) / Double(sides.count) * 0.9)
        }
        try writer.finish()

        let sheetName = PaperSize.describe(width: sheet.width, height: sheet.height)
        var notes: [String] = []
        if layout == "booklet" {
            let sheets = sides.count / 2
            let blanks = sheets * 4 - count
            notes.append("\(count) pages on \(sheets) sheet\(sheets == 1 ? "" : "s") of \(sheetName), printed on both sides.")
            notes.append("Print it double-sided, flipping on the short edge, then fold the stack in half.")
            if blanks > 0 { notes.append("Added \(blanks) blank page\(blanks == 1 ? "" : "s") at the end to make a multiple of 4.") }
        } else {
            notes.append("\(count) pages on \(sides.count) sheet\(sides.count == 1 ? "" : "s") of \(sheetName), \(perSheet) to a sheet.")
        }
        if doc.pageCount > 1, let last = doc.page(at: count - 1)?.pageRef {
            let lastSize = PDFSupport.displaySize(of: last)
            if abs(lastSize.width - pageSize.width) > 1 || abs(lastSize.height - pageSize.height) > 1 {
                notes.append("The pages aren't all the same size; each is scaled to fit its place.")
            }
        }
        return ToolProduct(file: out, notes: notes)
    }
}
