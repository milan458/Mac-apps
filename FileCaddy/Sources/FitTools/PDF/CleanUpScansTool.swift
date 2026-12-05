import CoreGraphics
import Foundation
import FitCore
import PDFKit

/// Clean Up Scans: straightens tilted pages, evens out shadows and makes the paper white, removes
/// specks and drops blank pages, in scanned PDFs and in scanned images. PDF pages with real text
/// and no full-page scan are left as they are. Pages that had a text layer get one again.
public struct CleanUpScansTool: FileTool {
    public struct Options: ToolOptions {
        /// "colour" (pages without colour are stored grey), "grey" or "bw".
        public var look: String = "colour"
        /// Even out shadows and make the paper white.
        public var whiten: Bool = true
        /// Turn tilted pages straight.
        public var straighten: Bool = true
        /// Remove small specks of dust and noise.
        public var removeSpecks: Bool = true
        /// PDFs: drop pages that are blank.
        public var removeBlankPages: Bool = true
        /// Recognise text on cleaned pages so they can be searched (pages that already had text always keep it).
        public var searchable: Bool = false
        /// JPEG quality of cleaned pages (0…1). Black and white pages are stored losslessly.
        public var quality: Double = 0.75
        public var password: String = ""

        public init() {}

        public static var presets: [ToolPreset<CleanUpScansTool.Options>] {
            var bw = Options(); bw.look = "bw"
            var searchable = Options(); searchable.searchable = true
            var keepBlank = Options(); keepBlank.removeBlankPages = false
            return [
                ToolPreset("Clean up", detail: "Straight, white, no blank pages", Options()),
                ToolPreset("Black and white", detail: "Crisp text, smallest", bw),
                ToolPreset("Clean up and make searchable", searchable),
                ToolPreset("Keep blank pages", keepBlank),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "clean-up-scans",
        name: "Clean Up Scans",
        summary: "Straighten scanned pages, whiten the background, remove specks and drop blank pages.",
        categories: [.pdf],
        accepts: [.pdf, .image],
        keywords: ["deskew", "straighten", "whiten", "scan", "remove shadows", "despeckle", "blank pages", "clean scan", "tilted"],
        pickerRank: 45,
        maxParallel: 2
    )

    public init() {}

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let opts = job.options
        let look = try ScanImaging.Look(option: opts.look)
        guard look != .original else { throw ToolFailure("“\(opts.look)” isn't a look here.", suggestion: "Use colour, grey or bw.") }
        guard opts.whiten || opts.straighten || opts.removeSpecks || opts.removeBlankPages || look != .colour || opts.searchable else {
            throw ToolSkip("Nothing to do: every clean-up option is off.")
        }
        if FileKind.of(job.input) == .image { return try cleanImage(job, look: look) }
        return try cleanPDF(job, look: look)
    }

    private func cleanPDF(_ job: ToolJob<Options>, look: ScanImaging.Look) throws -> ToolProduct {
        let opts = job.options
        let doc = try PDFSupport.open(job.input, password: opts.password.isEmpty ? nil : opts.password)
        let count = doc.pageCount
        let quality = min(max(opts.quality, 0.2), 1)
        var keepAlive: [PDFDocument] = []
        var blank: [Int] = []
        var cleaned = 0, digital = 0, turned = 0, reread = 0

        for index in 0..<count {
            try Task.checkCancellation()
            defer { job.progress(Double(index + 1) / Double(count) * 0.92) }
            guard let page = doc.page(at: index), let cg = page.pageRef else { continue }
            let hadText = PDFSupport.hasText(page)
            let scanDPI = ScanImaging.scanResolution(of: page)
            if hadText && scanDPI == nil {
                digital += 1
                continue
            }
            if !hadText && opts.removeBlankPages && ScanImaging.isBlank(page) {
                blank.append(index)
                continue
            }
            let dpi = CGFloat(min(300, max(150, scanDPI ?? 200)))
            let image = try PDFSupport.image(of: page, dpi: dpi)
            let result = try ScanImaging.clean(image, look: look, whiten: opts.whiten, straighten: opts.straighten,
                                               despeckle: opts.removeSpecks, dpi: Double(dpi))
            if opts.removeBlankPages && result.blank && !hadText {
                blank.append(index)
                continue
            }
            let lines = (opts.searchable || hadText) ? ScanImaging.recognize(result, languages: []) : []
            if hadText { reread += 1 }
            let rebuilt = try ScanImaging.pageDocument(result, size: PDFSupport.displaySize(of: cg), quality: quality, lines: lines)
            keepAlive.append(rebuilt)
            PDFSupport.replacePage(at: index, in: doc, with: rebuilt)
            cleaned += 1
            if result.turned != 0 { turned += 1 }
        }

        var notes: [String] = []
        if !blank.isEmpty && blank.count == count {
            notes.append("Every page looks blank, so none were removed.")
            blank = []
        }
        for index in blank.sorted(by: >) { doc.removePage(at: index) }
        guard cleaned > 0 || !blank.isEmpty else {
            throw ToolSkip(digital == count ? "Nothing to clean up: every page has real text, so this isn't a scan."
                                            : "Nothing needed cleaning up.")
        }

        let out = job.output(for: job.input, suffix: "-cleaned", ext: "pdf")
        try PDFSupport.write(doc, to: out, expectedPages: doc.pageCount)
        _ = keepAlive.count
        notes.insert("Cleaned \(cleaned) page\(cleaned == 1 ? "" : "s").", at: 0)
        if turned > 0 { notes.append("Straightened \(turned) tilted page\(turned == 1 ? "" : "s").") }
        if !blank.isEmpty {
            let numbers = blank.sorted().map { String($0 + 1) }.joined(separator: ", ")
            notes.append("Removed \(blank.count) blank page\(blank.count == 1 ? "" : "s") (\(numbers)).")
        }
        if digital > 0 { notes.append("\(digital) page\(digital == 1 ? " has" : "s have") real text and \(digital == 1 ? "was" : "were") left as \(digital == 1 ? "it was" : "they were").") }
        if reread > 0 { notes.append("Text on scanned pages was recognised again so it stays searchable.") }
        return ToolProduct(file: out, notes: notes)
    }

    private func cleanImage(_ job: ToolJob<Options>, look: ScanImaging.Look) throws -> ToolProduct {
        let opts = job.options
        let loaded = try ImageIOSupport.load(job.input, maxPixelSize: 8000)
        let recorded = PDFImageHelpers.dpi(of: job.input)
        let dpi = recorded >= 100 ? min(600, recorded) : 200
        let result = try ScanImaging.clean(loaded.image, look: look, whiten: opts.whiten, straighten: opts.straighten,
                                           despeckle: opts.removeSpecks, dpi: dpi)
        job.progress(0.8)
        var format = loaded.format ?? .png
        if result.bilevel || !format.canWrite || format == .gif { format = .png }
        let out = job.output(for: job.input, suffix: "-cleaned", ext: format.fileExtension)
        try ImageIOSupport.write(result.image, to: out, format: format, quality: min(max(opts.quality, 0.2), 1))
        var notes: [String] = []
        if result.turned != 0 { notes.append(String(format: "Straightened by %.1f°.", abs(result.turned))) }
        if result.blank { notes.append("This page looks blank.") }
        if result.bilevel && loaded.format != .png { notes.append("Saved as PNG, which keeps black and white sharp.") }
        return ToolProduct(file: out, notes: notes)
    }
}
