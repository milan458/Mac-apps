import CoreGraphics
import Foundation
import FitCore
import PDFKit

/// Scan Document: photos of paper (or an iPhone scan through Continuity Camera) into a straight,
/// clean PDF. Each photo's sheet is found (Vision's document detection, then rectangle detection,
/// then plain brightness), squared up with Core Image's perspective correction, straightened,
/// whitened and optionally made searchable with on-device text recognition.
public struct ScanDocumentTool: FileTool {
    public struct Options: ToolOptions {
        /// "colour" (paper made white, colours kept), "grey", "bw" or "original" (squared up only).
        public var look: String = "colour"
        /// Find the sheet in each photo and square it up.
        public var squareUp: Bool = true
        /// Recognise the text so the PDF can be searched and copied (on this Mac).
        public var searchable: Bool = true
        /// "auto" (A4 or Letter when the sheet is that shape, else the sheet's own shape), "a4",
        /// "letter" or "fit" (the sheet's own shape).
        public var pageSize: String = "auto"
        /// A PDF for each photo instead of one PDF with a page per photo.
        public var separate: Bool = false
        /// JPEG quality of the pages (0…1). Black and white pages are stored losslessly.
        public var quality: Double = 0.75
        /// Comma-separated recognition languages, e.g. "en-US, de-DE". Empty = detect automatically.
        public var languages: String = ""
        /// Output file name without extension. Empty = "<first photo>-scan".
        public var outputName: String = ""

        public init() {}

        public static var presets: [ToolPreset<ScanDocumentTool.Options>] {
            var grey = Options(); grey.look = "grey"
            var bw = Options(); bw.look = "bw"
            var receipt = Options(); receipt.look = "grey"; receipt.pageSize = "fit"
            var asIs = Options(); asIs.look = "original"
            return [
                ToolPreset("Document", detail: "White paper, colours kept", Options()),
                ToolPreset("Grey", detail: "Smaller, for text", grey),
                ToolPreset("Black and white", detail: "Smallest, crisp text", bw),
                ToolPreset("Receipts", detail: "Grey, page the shape of the receipt", receipt),
                ToolPreset("Photo as it is", detail: "Squared up only", asIs),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "scan-document",
        name: "Scan Document",
        summary: "Turn photos of paper into a straight, clean PDF, or scan with your iPhone's camera.",
        categories: [.pdf],
        accepts: [.image, .pdf],
        mode: .combine,
        keywords: ["scan", "scanner", "document scanner", "photo to pdf", "receipt", "continuity camera", "iphone camera",
                   "straighten", "perspective", "whiteboard", "paper"],
        pickerRank: 35
    )

    public init() {}

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let opts = job.options
        let look = try ScanImaging.Look(option: opts.look)
        let pageSize = opts.pageSize.lowercased()
        guard ["auto", "a4", "letter", "fit"].contains(pageSize) else {
            throw ToolFailure("“\(opts.pageSize)” isn't a page size.", suggestion: "Use auto, a4, letter or fit.")
        }
        let quality = min(max(opts.quality, 0.2), 1)
        let languages = opts.languages.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }

        var files: [ProducedFile] = []
        var writer: PDFPageWriter?
        var squared = 0, photos = 0, unfound = 0, turned = 0, withText = 0, pages = 0

        func newWriter(for input: URL) throws -> PDFPageWriter {
            let name = opts.outputName.trimmingCharacters(in: .whitespaces)
            let fileName: String
            if opts.separate || name.isEmpty {
                fileName = OutputNaming.fileName(for: input, suffix: "-scan", ext: "pdf")
            } else {
                fileName = OutputNaming.sanitize(name) + ".pdf"
            }
            var url = job.output(named: fileName)
            if FileManager.default.fileExists(atPath: url.path) { url = job.scratchFile(ext: "pdf") }
            files.append(ProducedFile(url: url, preferredName: fileName))
            return try PDFPageWriter(url: url)
        }

        func addPage(_ cleaned: ScanImaging.Cleaned) throws {
            guard let current = writer else { return }
            let lines = opts.searchable ? ScanImaging.recognize(cleaned, languages: languages) : []
            if !lines.isEmpty { withText += 1 }
            let size = Self.pageSize(pageSize, imageWidth: cleaned.image.width, imageHeight: cleaned.image.height)
            let box = PageRect(x: 0, y: 0, width: Double(size.width), height: Double(size.height))
            let rect = PaperSize.place(width: Double(cleaned.image.width), height: Double(cleaned.image.height), in: box, mode: "fit")
            current.addPage(width: size.width, height: size.height) { ctx in
                ctx.setFillColor(ScanImaging.white)
                ctx.fill(CGRect(origin: .zero, size: size))
                ScanImaging.draw(cleaned, in: ctx, rect: PDFSupport.cgRect(rect), quality: quality, lines: lines)
            }
            if cleaned.turned != 0 { turned += 1 }
            pages += 1
        }

        for (n, input) in job.inputs.enumerated() {
            try Task.checkCancellation()
            if writer == nil || opts.separate {
                try writer?.finish()
                writer = try newWriter(for: input)
            }
            if FileKind.of(input) == .pdf {
                // An iPhone scan (Continuity Camera) or a scanned PDF: already cut to the page.
                let doc = try PDFSupport.open(input)
                for i in 0..<doc.pageCount {
                    try Task.checkCancellation()
                    guard let page = doc.page(at: i) else { continue }
                    let image = try PDFSupport.image(of: page, dpi: 200)
                    try addPage(ScanImaging.clean(image, look: look, whiten: true, straighten: look != .original,
                                                  despeckle: look != .original, dpi: 200))
                    job.progress((Double(n) + Double(i + 1) / Double(doc.pageCount)) / Double(job.inputs.count) * 0.95)
                }
            } else {
                photos += 1
                var image = try ImageIOSupport.load(input, maxPixelSize: 4200).image
                if opts.squareUp {
                    if let corners = ScanImaging.findSheet(in: image), let flat = ScanImaging.squaredUp(image, corners: corners) {
                        image = flat
                        squared += 1
                    } else {
                        unfound += 1
                    }
                }
                job.progress((Double(n) + 0.4) / Double(job.inputs.count) * 0.95)
                // The long side of a sheet of A4 or Letter is about 11 inches.
                let dpi = min(400, max(100, Double(max(image.width, image.height)) / 11))
                try addPage(ScanImaging.clean(image, look: look, whiten: true, straighten: look != .original,
                                              despeckle: look != .original, dpi: dpi))
                job.progress(Double(n + 1) / Double(job.inputs.count) * 0.95)
            }
        }
        try writer?.finish()
        guard pages > 0 else { throw ToolFailure("None of the files had a page to scan.") }

        var notes = ["\(pages) page\(pages == 1 ? "" : "s")" + (files.count > 1 ? " in \(files.count) PDFs." : ".")]
        if squared > 0 { notes.append("Squared up \(squared) of \(photos) photo\(photos == 1 ? "" : "s").") }
        if unfound > 0 {
            notes.append("Couldn't find the edges of the paper in \(unfound) photo\(unfound == 1 ? "" : "s"), so \(unfound == 1 ? "it was" : "they were") kept whole. A darker background behind the paper helps.")
        }
        if turned > 0 { notes.append("Straightened \(turned) tilted page\(turned == 1 ? "" : "s").") }
        if opts.searchable {
            notes.append(withText > 0 ? "Text recognised on this Mac, so you can search and copy it."
                                      : "No text was found to make searchable.")
        }
        return ToolProduct(files: files, notes: notes, detail: "Vision page detection, Core Image perspective correction")
    }

    /// The page for a cleaned image of `imageWidth`×`imageHeight` pixels.
    static func pageSize(_ choice: String, imageWidth: Int, imageHeight: Int) -> CGSize {
        let w = Double(max(1, imageWidth)), h = Double(max(1, imageHeight))
        let ratio = max(w, h) / min(w, h)
        let a4 = PaperSize.named("a4")!, letter = PaperSize.named("letter")!
        var paper: PaperSize.Named?
        switch choice {
        case "a4": paper = a4
        case "letter": paper = letter
        case "auto":
            let a4Gap = abs(ratio - a4.height / a4.width), letterGap = abs(ratio - letter.height / letter.width)
            if min(a4Gap, letterGap) <= 0.07 { paper = a4Gap <= letterGap ? a4 : letter }
        default: break
        }
        if let paper {
            let sized = PaperSize.oriented((paper.width, paper.height), like: w, h)
            return CGSize(width: sized.width, height: sized.height)
        }
        // The sheet's own shape, with its long side as long as A4's.
        let long = a4.height
        return w >= h ? CGSize(width: long, height: long * h / w) : CGSize(width: long * w / h, height: long)
    }
}
