import Foundation
import FitCore
import PDFKit

/// Split / Extract Pages: by ranges ("1-3, 7" → one file per part), every N pages, or one file per page.
public struct SplitPDFTool: FileTool {
    public struct Options: ToolOptions {
        /// "ranges", "every" or "each".
        public var mode: String = "each"
        /// Used when mode is "ranges": each comma-separated part becomes one file.
        public var ranges: String = "1"
        /// Used when mode is "every".
        public var every: Int = 2
        public var password: String = ""

        public init() {}

        public static var presets: [ToolPreset<SplitPDFTool.Options>] {
            var each = Options(); each.mode = "each"
            var two = Options(); two.mode = "every"; two.every = 2
            var first = Options(); first.mode = "ranges"; first.ranges = "1"
            return [
                ToolPreset("One file per page", each),
                ToolPreset("Every 2 pages", two),
                ToolPreset("First page only", first),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "split-pdf",
        name: "Split / Extract Pages",
        summary: "Pull pages out of a PDF, or split it into several files.",
        categories: [.pdf],
        accepts: [.pdf],
        keywords: ["extract", "separate", "pages", "ranges"],
        pickerRank: 20
    )

    public init() {}

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let opts = job.options
        let doc = try PDFSupport.open(job.input, password: opts.password.isEmpty ? nil : opts.password)
        let count = doc.pageCount

        let groups: [ClosedRange<Int>]
        switch opts.mode.lowercased() {
        case "ranges", "range", "extract":
            groups = try PageSelection.ranges(opts.ranges, pageCount: count)
        case "every":
            guard opts.every >= 1 else { throw ToolFailure("“Every” needs a number of pages of 1 or more.") }
            groups = PageSelection.chunks(pageCount: count, every: opts.every)
        default:
            groups = PageSelection.chunks(pageCount: count, every: 1)
        }
        if groups.count == 1 && groups[0] == 1...count {
            throw ToolSkip("That selection is the whole PDF, so there's nothing to split out.")
        }

        let digits = max(2, String(count).count)
        var files: [ProducedFile] = []
        for (i, range) in groups.enumerated() {
            try Task.checkCancellation()
            let part = PDFDocument()
            for p in range {
                guard let page = doc.page(at: p - 1) else { continue }
                part.insert(PDFSupport.copy(page), at: part.pageCount)
            }
            let label: String
            if range.count == 1 {
                let n = String(range.lowerBound)
                label = "-page-" + String(repeating: "0", count: max(0, digits - n.count)) + n
            } else {
                label = "-pages-\(PageSelection.label(range))"
            }
            let url = job.output(for: job.input, suffix: label, ext: "pdf")
            try PDFSupport.write(part, to: url, expectedPages: range.count)
            files.append(ProducedFile(url: url))
            job.progress(Double(i + 1) / Double(groups.count))
        }
        return ToolProduct(files: files, notes: ["\(files.count) file\(files.count == 1 ? "" : "s") from \(count) pages."])
    }
}
