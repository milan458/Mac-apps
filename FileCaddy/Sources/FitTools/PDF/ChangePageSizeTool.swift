import CoreGraphics
import Foundation
import FitCore
import PDFKit

/// Change PDF Page Size: redraws each page onto A4, Letter or a custom size with Core Graphics,
/// scaling the content to fit (or to fill, or not at all). Text and drawings stay vector and
/// selectable. Links and form fields inside the pages aren't carried over.
public struct ChangePageSizeTool: FileTool {
    public struct Options: ToolOptions {
        /// "a4", "letter", "a3", "a5", "legal", "tabloid" or "custom".
        public var size: String = PaperSize.defaultID()
        /// For "custom": e.g. "210 x 297 mm", "8.5 x 11 in", "400 x 600" (points).
        public var customSize: String = ""
        /// "auto" (each page keeps its own orientation), "portrait" or "landscape".
        public var orientation: String = "auto"
        /// "fit" (scale to fit, nothing cut off), "fill" (scale to cover, edges cut off) or "actual" (keep the size, centred).
        public var scaling: String = "fit"
        /// Space to leave around the content, in points (72 = 1 inch).
        public var margin: Int = 0
        /// Pages to change ("all", "1-3, 7"); the others keep their size.
        public var pages: String = "all"
        public var password: String = ""

        public init() {}

        public static var presets: [ToolPreset<ChangePageSizeTool.Options>] {
            var a4 = Options(); a4.size = "a4"
            var letter = Options(); letter.size = "letter"
            var a5 = Options(); a5.size = "a5"
            var printable = Options(); printable.size = PaperSize.defaultID(); printable.margin = 18
            return [
                ToolPreset("A4", a4),
                ToolPreset("Letter", letter),
                ToolPreset("A5", a5),
                ToolPreset("Fit for printing", detail: "Quarter-inch margin", printable),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "change-page-size",
        name: "Change PDF Page Size",
        summary: "Resize PDF pages to A4, Letter or a custom size, scaling the content to fit.",
        categories: [.pdf],
        accepts: [.pdf],
        keywords: ["page size", "paper size", "resize pdf", "a4", "letter", "scale pages", "fit to page", "legal", "a5"],
        pickerRank: 50
    )

    public init() {}

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let opts = job.options
        let size = opts.size.trimmingCharacters(in: .whitespaces).lowercased()
        let paper: (width: Double, height: Double)
        if size == "custom" {
            guard !opts.customSize.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw ToolFailure("Type a custom size first.", suggestion: "For example 210 x 297 mm or 8.5 x 11 in.")
            }
            paper = try PaperSize.parse(opts.customSize)
        } else {
            guard let named = PaperSize.named(size) else {
                throw ToolFailure("“\(opts.size)” isn't a paper size.", suggestion: "Use a4, letter, a3, a5, legal, tabloid or custom.")
            }
            paper = (named.width, named.height)
        }
        let orientation = opts.orientation.lowercased()
        guard ["auto", "portrait", "landscape"].contains(orientation) else {
            throw ToolFailure("“\(opts.orientation)” isn't an orientation.", suggestion: "Use auto, portrait or landscape.")
        }
        let scaling = opts.scaling.lowercased()
        guard ["fit", "fill", "actual"].contains(scaling) else {
            throw ToolFailure("“\(opts.scaling)” isn't a way to scale.", suggestion: "Use fit, fill or actual.")
        }
        let margin = Double(max(0, opts.margin))
        guard margin * 2 < min(paper.width, paper.height) - 36 else {
            throw ToolFailure("A \(opts.margin) pt margin leaves no room on the page.", suggestion: "Use a smaller margin.")
        }

        let doc = try PDFSupport.open(job.input, password: opts.password.isEmpty ? nil : opts.password)
        let count = doc.pageCount
        let targets = Set(try PageSelection.pages(opts.pages, pageCount: count))

        // Work out every page's new size first, so a PDF that's already right is left alone.
        var plans: [(page: PDFPage, sheet: CGSize, changed: Bool)] = []
        var changed = 0
        var hasLinks = false
        for index in 0..<count {
            guard let page = doc.page(at: index), let cg = page.pageRef else { continue }
            if page.annotations.contains(where: { $0.type == "Link" || $0.type == "Widget" }) { hasLinks = true }
            let shown = PDFSupport.displaySize(of: cg)
            guard targets.contains(index + 1) else {
                plans.append((page, shown, false))
                continue
            }
            let sheet: (width: Double, height: Double)
            switch orientation {
            case "portrait": sheet = (min(paper.width, paper.height), max(paper.width, paper.height))
            case "landscape": sheet = (max(paper.width, paper.height), min(paper.width, paper.height))
            default: sheet = PaperSize.oriented(paper, like: Double(shown.width), Double(shown.height))
            }
            let same = abs(Double(shown.width) - sheet.width) < 1 && abs(Double(shown.height) - sheet.height) < 1
            let differs = !same || margin > 0
            if differs { changed += 1 }
            plans.append((page, CGSize(width: sheet.width, height: sheet.height), differs))
        }
        guard changed > 0 else {
            throw ToolSkip("Already \(PaperSize.describe(width: paper.width, height: paper.height)): the chosen pages are that size.")
        }

        let suffix = size == "custom" ? "-resized" : "-\(size)"
        let out = job.output(for: job.input, suffix: suffix, ext: "pdf")
        let writer = try PDFPageWriter(url: out)
        for (n, plan) in plans.enumerated() {
            try Task.checkCancellation()
            guard let cg = plan.page.pageRef else { continue }
            let shown = PDFSupport.displaySize(of: cg)
            writer.addPage(width: plan.sheet.width, height: plan.sheet.height) { ctx in
                if plan.changed {
                    let box = PageRect(x: margin, y: margin, width: Double(plan.sheet.width) - 2 * margin,
                                       height: Double(plan.sheet.height) - 2 * margin)
                    let placed = PaperSize.place(width: Double(shown.width), height: Double(shown.height), in: box, mode: scaling)
                    if scaling == "fill" { ctx.clip(to: PDFSupport.cgRect(box)) }
                    PDFSupport.draw(plan.page, into: PDFSupport.cgRect(placed), in: ctx)
                } else {
                    PDFSupport.draw(plan.page, into: CGRect(origin: .zero, size: shown), in: ctx)
                }
            }
            job.progress(Double(n + 1) / Double(plans.count) * 0.9)
        }
        try writer.finish()

        let target = PaperSize.describe(width: paper.width, height: paper.height)
        var notes = ["\(changed) page\(changed == 1 ? "" : "s") now \(target)."]
        if let first = plans.first, let cg = first.page.pageRef {
            let was = PDFSupport.displaySize(of: cg)
            notes.append("Was \(PaperSize.describe(width: Double(was.width), height: Double(was.height))).")
        }
        if scaling == "fill" { notes.append("Edges that didn't fit the new shape were cut off.") }
        if hasLinks { notes.append("Links and form fields inside the pages aren't kept; the text stays selectable.") }
        return ToolProduct(file: out, notes: notes)
    }
}
