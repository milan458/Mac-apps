import Foundation
import FitCore
import PDFKit

/// Combine Odd & Even Pages: a one-sided document feeder scans all the fronts, then (after the
/// stack is turned over) all the backs. This puts them back in reading order: front 1, back 1,
/// front 2… Takes two PDFs (fronts, then backs) or one PDF holding the fronts followed by the backs.
public struct CombineOddEvenTool: FileTool {
    public struct Options: ToolOptions {
        /// The backs were scanned by turning the stack over, so they run last page first.
        public var reverseBacks: Bool = true
        /// Leave out backs that are blank (one-sided sheets in the stack).
        public var removeBlankBacks: Bool = false
        /// Output file name without extension. Empty = "<fronts>-combined".
        public var outputName: String = ""

        public init() {}

        public static var presets: [ToolPreset<CombineOddEvenTool.Options>] {
            var sameOrder = Options(); sameOrder.reverseBacks = false
            var noBlanks = Options(); noBlanks.removeBlankBacks = true
            return [
                ToolPreset("Stack turned over", detail: "Backs last page first", Options()),
                ToolPreset("Backs in the same order", sameOrder),
                ToolPreset("Leave out blank backs", noBlanks),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "combine-odd-even",
        name: "Combine Odd & Even Pages",
        summary: "Merge separately scanned fronts and backs into one PDF in the right order.",
        categories: [.pdf],
        accepts: [.pdf],
        mode: .combine,
        keywords: ["odd", "even", "interleave", "duplex", "double-sided", "two-sided", "fronts and backs", "collate", "scanner"],
        pickerRank: 55
    )

    public init() {}

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let opts = job.options
        guard job.inputs.count <= 2 else {
            throw ToolFailure("Add two PDFs: the fronts first, then the backs.",
                              suggestion: "Or add one PDF with all the fronts followed by all the backs.")
        }
        let first = try PDFSupport.open(job.inputs[0])
        var second: PDFDocument?
        if job.inputs.count == 2 { second = try PDFSupport.open(job.inputs[1]) }
        let sources: [PDFDocument]
        let backStart: Int
        let fronts: Int, backs: Int
        if let second {
            sources = [first, second]
            fronts = first.pageCount
            backs = second.pageCount
            backStart = 0
        } else {
            sources = [first]
            let halves = try Imposition.halves(pageCount: first.pageCount)
            fronts = halves.fronts
            backs = halves.backs
            backStart = fronts
        }
        let order = try Imposition.interleave(fronts: fronts, backs: backs, reverseBacks: opts.reverseBacks)

        let combined = PDFDocument()
        var skipped = 0
        for (n, ref) in order.enumerated() {
            try Task.checkCancellation()
            let source = ref.file == 0 ? sources[0] : sources[sources.count - 1]
            let index = ref.file == 0 ? ref.index : backStart + ref.index
            guard let page = source.page(at: index) else { continue }
            if ref.file == 1 && opts.removeBlankBacks && !PDFSupport.hasText(page) && ScanImaging.isBlank(page) {
                skipped += 1
                continue
            }
            combined.insert(PDFSupport.copy(page), at: combined.pageCount)
            job.progress(Double(n + 1) / Double(order.count) * 0.9)
        }
        guard combined.pageCount > 0 else { throw ToolFailure("There were no pages to combine.") }

        let name = opts.outputName.trimmingCharacters(in: .whitespaces)
        let fileName = name.isEmpty
            ? OutputNaming.fileName(for: job.inputs[0], suffix: "-combined", ext: "pdf")
            : OutputNaming.sanitize(name) + ".pdf"
        let out = job.output(named: fileName)
        try PDFSupport.write(combined, to: out, expectedPages: combined.pageCount)
        _ = sources.count
        var notes = ["\(combined.pageCount) pages: \(fronts) front\(fronts == 1 ? "" : "s") and \(backs) back\(backs == 1 ? "" : "s")"
                     + (opts.reverseBacks ? ", backs taken last to first." : ".")]
        if job.inputs.count == 1 { notes.append("The first \(fronts) pages were taken as the fronts and the rest as the backs.") }
        if backs == fronts - 1 { notes.append("The last sheet has nothing on its back.") }
        if skipped > 0 { notes.append("Left out \(skipped) blank back\(skipped == 1 ? "" : "s").") }
        return ToolProduct(file: out, notes: notes)
    }
}
