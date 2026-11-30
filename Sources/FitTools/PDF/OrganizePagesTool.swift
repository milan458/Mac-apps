import Foundation
import FitCore
import PDFKit

/// Organize & Delete Pages. The engine behind the thumbnail grid: reorder, rotate, delete.
/// Always saves a new file.
public struct OrganizePagesTool: FileTool {
    public struct Options: ToolOptions {
        /// New page order using original page numbers, e.g. "3, 1-2". "all" keeps the order.
        public var order: String = "all"
        /// Original page numbers to remove, e.g. "2, 5-6".
        public var delete: String = ""
        /// Rotations by original page number, e.g. "1:90, 3:180" (clockwise, multiples of 90).
        public var rotate: String = ""
        public var password: String = ""

        public init() {}
    }

    public let descriptor = ToolDescriptor(
        id: "organize-pages",
        name: "Organize & Delete Pages",
        summary: "Reorder, rotate and delete pages, saved as a new PDF.",
        categories: [.pdf],
        accepts: [.pdf],
        keywords: ["reorder", "rotate", "delete", "remove pages", "arrange"],
        pickerRank: 25
    )

    public init() {}

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let opts = job.options
        let doc = try PDFSupport.open(job.input, password: opts.password.isEmpty ? nil : opts.password)
        let count = doc.pageCount

        let order = try PageSelection.pages(opts.order, pageCount: count)
        let deleteText = opts.delete.trimmingCharacters(in: .whitespaces)
        let deleted = deleteText.isEmpty ? Set<Int>() : Set(try PageSelection.pages(deleteText, pageCount: count))
        let rotations = try Self.parseRotations(opts.rotate, pageCount: count)
        let kept = order.filter { !deleted.contains($0) }

        guard !kept.isEmpty else {
            throw ToolFailure("That would delete every page.", suggestion: "Keep at least one page.")
        }
        if kept == Array(1...count) && rotations.values.allSatisfy({ $0 % 360 == 0 }) {
            throw ToolSkip("Nothing to change: the pages are already in that order.")
        }

        let result = PDFDocument()
        for (i, number) in kept.enumerated() {
            guard let original = doc.page(at: number - 1) else { continue }
            let page = PDFSupport.copy(original)
            if let r = rotations[number] {
                page.rotation = ((page.rotation + r) % 360 + 360) % 360
            }
            result.insert(page, at: result.pageCount)
            job.progress(Double(i + 1) / Double(kept.count) * 0.9)
        }

        let out = job.output(for: job.input, suffix: "-organized", ext: "pdf")
        try PDFSupport.write(result, to: out, expectedPages: kept.count)
        var notes: [String] = []
        if !deleted.isEmpty { notes.append("Removed \(count - kept.count) page\(count - kept.count == 1 ? "" : "s").") }
        return ToolProduct(file: out, notes: notes)
    }

    /// "1:90, 3:-90" → [1: 90, 3: 270].
    static func parseRotations(_ text: String, pageCount: Int) throws -> [Int: Int] {
        var out: [Int: Int] = [:]
        for raw in text.split(whereSeparator: { $0 == "," || $0 == ";" }) {
            let part = raw.trimmingCharacters(in: .whitespaces)
            if part.isEmpty { continue }
            let bits = part.split(separator: ":").map { $0.trimmingCharacters(in: .whitespaces) }
            guard bits.count == 2, let degrees = Int(bits[1]), degrees % 90 == 0 else {
                throw ToolFailure("“\(part)” isn't a rotation.", suggestion: "Write page:degrees, like 1:90 or 3:180.")
            }
            for page in try PageSelection.pages(bits[0], pageCount: pageCount) {
                out[page] = (((out[page] ?? 0) + degrees) % 360 + 360) % 360
            }
        }
        return out
    }
}
