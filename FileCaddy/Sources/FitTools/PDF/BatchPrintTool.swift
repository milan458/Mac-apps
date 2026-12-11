import AppKit
import CoreGraphics
import Foundation
import FitCore
import PDFKit

/// Batch Print: prints many PDFs, images and documents with the same settings. Each file is
/// turned into a PDF laid out on the paper (Core Graphics for PDFs and images, NSLayoutManager
/// page by page for .txt, .rtf, .doc, .docx and .odt) and handed to the printer with `PMPrinterPrintWithFile`.
/// In the app the print dialog is shown once before the run; the CLI takes a printer by name.
public struct BatchPrintTool: FileTool {
    public struct Options: ToolOptions {
        /// The printer's name as macOS shows it. Empty = the dialog's choice, or the default printer.
        public var printer: String = ""
        public var copies: Int = 1
        /// "off", "long" (pages turn like a book) or "short" (pages turn like a notepad).
        public var twoSided: String = "off"
        /// Scale pages and pictures to fit the paper.
        public var fitToPaper: Bool = true
        /// "auto" (the printer's paper), "a4" or "letter".
        public var paper: String = "auto"
        /// Set by the app after its print dialog; holds the dialog's other settings for this run.
        public var dialog: String = ""

        public init() {}

        public static var presets: [ToolPreset<BatchPrintTool.Options>] {
            var duplex = Options(); duplex.twoSided = "long"
            var two = Options(); two.copies = 2
            var asIs = Options(); asIs.fitToPaper = false
            return [
                ToolPreset("One copy of each", Options()),
                ToolPreset("Two-sided", detail: "Both sides of the paper", duplex),
                ToolPreset("Two copies of each", two),
                ToolPreset("Actual size", detail: "Nothing scaled", asIs),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "batch-print",
        name: "Batch Print",
        summary: "Print many PDFs, pictures and documents at once with the same settings.",
        categories: [.pdf],
        accepts: [.pdf, .image, .other],
        keywords: ["print", "printer", "print all", "print many", "batch print", "print folder", "duplex", "two-sided", "copies"],
        pickerRank: 90,
        maxParallel: 1
    )

    public init() {}

    static let textExtensions: Set<String> = ["txt", "text", "md", "markdown", "csv", "log"]
    static let documentTypes: [String: NSAttributedString.DocumentType] = [
        "rtf": .rtf, "doc": .docFormat, "docx": .officeOpenXML, "odt": .openDocument,
    ]

    /// Whether Batch Print can print this file.
    public static func canPrint(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        let kind = FileKind.of(url)
        return kind == .pdf || kind == .image || textExtensions.contains(ext) || documentTypes[ext] != nil
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let opts = job.options
        let input = job.input
        guard Self.canPrint(input) else {
            let ext = input.pathExtension.lowercased()
            if ["html", "htm", "webloc", "url"].contains(ext) {
                throw ToolSkip("Web pages aren't printed here; make a PDF of “\(input.lastPathComponent)” with Web Page to PDF first.")
            }
            throw ToolSkip("Batch Print prints PDFs, pictures and documents (.txt, .rtf, .doc, .docx, .odt), not “\(input.lastPathComponent)”.")
        }
        guard (1...99).contains(opts.copies) else {
            throw ToolFailure("\(opts.copies) isn't a number of copies.", suggestion: "Use 1 to 99.")
        }
        guard ["off", "long", "short"].contains(opts.twoSided.lowercased()) else {
            throw ToolFailure("“\(opts.twoSided)” isn't a two-sided setting.", suggestion: "Use off, long or short.")
        }
        let target = try await Self.target(opts)
        job.progress(0.1)
        let pdf = try await Self.printablePDF(for: input, paper: opts.fitToPaper ? target.paper : nil, scratch: job.scratchFile(ext: "pdf"))
        job.progress(0.7)
        try Task.checkCancellation()
        try await Self.send(pdf, name: input.lastPathComponent, options: opts)

        var details: [String] = []
        details.append(opts.copies == 1 ? "1 copy" : "\(opts.copies) copies")
        if opts.twoSided.lowercased() != "off" { details.append("two-sided") }
        if opts.fitToPaper { details.append("fitted to \(PaperSize.describe(width: Double(target.paper.width), height: Double(target.paper.height)))") }
        let text = "Sent “\(input.lastPathComponent)” to “\(target.name)”: \(details.joined(separator: ", "))."
        return ToolProduct(notes: [text, "Follow the printing in the printer's queue in the Dock."], text: text)
    }

    // MARK: Printer

    /// The printer's name and paper, worked out on the main thread.
    @MainActor
    static func target(_ opts: Options) throws -> (name: String, paper: CGSize) {
        let info = try printInfo(opts)
        return (info.printer.name, info.paperSize)
    }

    /// Print settings from the app's dialog (or the defaults), with the printer, copies,
    /// two-sided printing and paper from `opts`.
    @MainActor
    static func printInfo(_ opts: Options) throws -> NSPrintInfo {
        let names = NSPrinter.printerNames
        guard !names.isEmpty else {
            throw ToolFailure("No printer is set up on this Mac.",
                              suggestion: "Add one in System Settings › Printers & Scanners, then try again.")
        }
        // The dialog's settings live only for this run of the app; without them the printer,
        // copies and two-sided options (which the app copies from the dialog) still apply.
        let info: NSPrintInfo
        if let chosen = BatchPrintSetup.info(for: opts.dialog) {
            info = (chosen.copy() as? NSPrintInfo) ?? chosen
        } else {
            info = NSPrintInfo(dictionary: [:])
        }
        let wanted = opts.printer.trimmingCharacters(in: .whitespaces)
        if !wanted.isEmpty {
            guard let match = names.first(where: { $0.caseInsensitiveCompare(wanted) == .orderedSame }),
                  let printer = NSPrinter(name: match) else {
                throw ToolFailure("There's no printer called “\(wanted)”.", suggestion: "Printers on this Mac: \(names.joined(separator: ", ")).")
            }
            info.printer = printer
        }
        let settings = OpaquePointer(info.pmPrintSettings())
        _ = PMSetCopies(settings, UInt32(max(1, min(99, opts.copies))), false)
        let duplex: PMDuplexMode
        switch opts.twoSided.lowercased() {
        case "long": duplex = PMDuplexMode(kPMDuplexNoTumble)
        case "short": duplex = PMDuplexMode(kPMDuplexTumble)
        default: duplex = PMDuplexMode(kPMDuplexNone)
        }
        _ = PMSetDuplex(settings, duplex)
        info.updateFromPMPrintSettings()
        switch opts.paper.lowercased() {
        case "a4", "letter":
            if let named = PaperSize.named(opts.paper.lowercased()) { info.paperSize = NSSize(width: named.width, height: named.height) }
        case "auto": break
        default:
            throw ToolFailure("“\(opts.paper)” isn't a paper size here.", suggestion: "Use auto, a4 or letter.")
        }
        return info
    }

    @MainActor
    static func send(_ pdf: URL, name: String, options opts: Options) throws {
        let info = try printInfo(opts)
        let session = OpaquePointer(info.pmPrintSession())
        var printer: PMPrinter?
        guard PMSessionGetCurrentPrinter(session, &printer) == 0, let printer else {
            throw ToolFailure("Couldn't reach the printer “\(info.printer.name)”.", suggestion: "Check it's switched on and connected.")
        }
        let settings = OpaquePointer(info.pmPrintSettings())
        let format = OpaquePointer(info.pmPageFormat())
        let status = PMPrinterPrintWithFile(printer, settings, format, "application/pdf" as CFString, pdf as CFURL)
        guard status == 0 else {
            throw ToolFailure("The printer didn't take “\(name)” (error \(status)).",
                              suggestion: "Check the printer is switched on and has no error showing, then try again.")
        }
    }

    // MARK: Making a PDF to print

    /// A PDF of `url` ready to print: pages and pictures fitted to `paper` (when given),
    /// documents laid out on it. A PDF that needs no change is returned as it is.
    public static func printablePDF(for url: URL, paper: CGSize?, scratch: URL) async throws -> URL {
        let ext = url.pathExtension.lowercased()
        switch FileKind.of(url) {
        case .pdf:
            guard let paper else {
                _ = try PDFSupport.open(url)
                return url
            }
            return try fitPDF(url, paper: paper, to: scratch)
        case .image:
            return try imagePDF(url, paper: paper, to: scratch)
        default:
            guard textExtensions.contains(ext) || documentTypes[ext] != nil else {
                throw ToolSkip("“\(url.lastPathComponent)” isn't a document Batch Print can lay out.")
            }
            try await documentPDF(url, paper: paper ?? defaultPaper(), to: scratch)
            return scratch
        }
    }

    static func defaultPaper() -> CGSize {
        let named = PaperSize.named(PaperSize.defaultID()) ?? PaperSize.named("a4")!
        return CGSize(width: named.width, height: named.height)
    }

    /// Each page on a sheet of `paper` turned the same way as the page, scaled to fit inside a
    /// small margin. Pages already that size are kept as they are.
    static func fitPDF(_ url: URL, paper: CGSize, to out: URL) throws -> URL {
        let doc = try PDFSupport.open(url)
        var needsChange = false
        for i in 0..<doc.pageCount {
            guard let cg = doc.page(at: i)?.pageRef else { continue }
            let shown = PDFSupport.displaySize(of: cg)
            let sheet = PaperSize.oriented((Double(paper.width), Double(paper.height)), like: Double(shown.width), Double(shown.height))
            if abs(Double(shown.width) - sheet.width) > 2 || abs(Double(shown.height) - sheet.height) > 2 { needsChange = true }
        }
        guard needsChange else { return url }
        let writer = try PDFPageWriter(url: out)
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i), let cg = page.pageRef else { continue }
            let shown = PDFSupport.displaySize(of: cg)
            let sheet = PaperSize.oriented((Double(paper.width), Double(paper.height)), like: Double(shown.width), Double(shown.height))
            let box = PageRect(x: 12, y: 12, width: sheet.width - 24, height: sheet.height - 24)
            let placed = PaperSize.place(width: Double(shown.width), height: Double(shown.height), in: box, mode: "fit")
            writer.addPage(width: CGFloat(sheet.width), height: CGFloat(sheet.height)) { ctx in
                PDFSupport.draw(page, into: PDFSupport.cgRect(placed), in: ctx)
            }
        }
        try writer.finish()
        return out
    }

    /// A one-page PDF of a picture: on `paper` (turned to suit the picture) inside a margin,
    /// or at its own size when `paper` is nil.
    static func imagePDF(_ url: URL, paper: CGSize?, to out: URL) throws -> URL {
        let loaded = try ImageIOSupport.load(url, maxPixelSize: 6000)
        let w = Double(loaded.width), h = Double(loaded.height)
        let sheet: (width: Double, height: Double)
        let rect: PageRect
        if let paper {
            sheet = PaperSize.oriented((Double(paper.width), Double(paper.height)), like: w, h)
            let box = PageRect(x: 18, y: 18, width: sheet.width - 36, height: sheet.height - 36)
            rect = PaperSize.place(width: w, height: h, in: box, mode: "fit")
        } else {
            let dpi = max(72, PDFImageHelpers.dpi(of: url))
            sheet = (w * 72 / dpi, h * 72 / dpi)
            rect = PageRect(x: 0, y: 0, width: sheet.width, height: sheet.height)
        }
        let image = PDFImageHelpers.jpegBackedImage(loaded.image, quality: 0.92) ?? loaded.image
        let writer = try PDFPageWriter(url: out)
        writer.addPage(width: CGFloat(sheet.width), height: CGFloat(sheet.height)) { ctx in
            ctx.interpolationQuality = .high
            ctx.draw(image, in: PDFSupport.cgRect(rect))
        }
        try writer.finish()
        return out
    }

    @MainActor
    static func plainText(_ url: URL) throws -> NSAttributedString {
        let data: Data
        do { data = try Data(contentsOf: url) } catch {
            throw ToolFailure("Couldn't read “\(url.lastPathComponent)”.", suggestion: error.localizedDescription)
        }
        let string = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .utf16)
            ?? String(data: data, encoding: .windowsCP1252)
            ?? String(decoding: data, as: UTF8.self)
        let font = NSFont.monospacedSystemFont(ofSize: 10, weight: .regular)
        return NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: NSColor.black])
    }

    @MainActor
    static func loadDocument(_ url: URL) throws -> NSAttributedString {
        let ext = url.pathExtension.lowercased()
        guard let type = documentTypes[ext] else {
            throw ToolSkip("“\(url.lastPathComponent)” isn't a document Batch Print can lay out.")
        }
        do {
            return try NSAttributedString(url: url, options: [.documentType: type], documentAttributes: nil)
        } catch {
            throw ToolFailure("Couldn't read “\(url.lastPathComponent)”.",
                              suggestion: "Open it in Pages or TextEdit and save it again, or save it as a PDF.")
        }
    }

    /// Lays a document out on pages of `paper` with 0.75-inch margins and writes them as a PDF.
    @MainActor
    static func documentPDF(_ url: URL, paper: CGSize, to out: URL) throws {
        let ext = url.pathExtension.lowercased()
        let text = try (textExtensions.contains(ext) ? plainText(url) : loadDocument(url))
        let margin: CGFloat = 54
        let area = CGSize(width: paper.width - 2 * margin, height: paper.height - 2 * margin)
        let storage = NSTextStorage(attributedString: text.length > 0 ? text : NSAttributedString(string: " "))
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        // One text container per page, until every glyph has a place.
        var pages: [NSRange] = []
        let total = layout.numberOfGlyphs
        var laidOut = 0
        repeat {
            let container = NSTextContainer(size: area)
            container.lineFragmentPadding = 0
            layout.addTextContainer(container)
            let range = layout.glyphRange(for: container)
            if range.length == 0 && !pages.isEmpty { break }
            pages.append(range)
            laidOut = NSMaxRange(range)
        } while laidOut < total && pages.count < 5000

        let writer = try PDFPageWriter(url: out)
        for range in pages {
            writer.addPage(width: paper.width, height: paper.height) { ctx in
                ctx.saveGState()
                ctx.translateBy(x: 0, y: paper.height)
                ctx.scaleBy(x: 1, y: -1)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
                let origin = CGPoint(x: margin, y: margin)
                layout.drawBackground(forGlyphRange: range, at: origin)
                layout.drawGlyphs(forGlyphRange: range, at: origin)
                NSGraphicsContext.restoreGraphicsState()
                ctx.restoreGState()
            }
        }
        try writer.finish()
        guard let made = PDFDocument(url: out), made.pageCount > 0 else {
            throw ToolFailure("Couldn't lay out the document for printing.", suggestion: "Save it as a PDF and print that instead.")
        }
    }
}

/// Print settings chosen in the app's print dialog, kept in memory for one run. The app shows
/// the dialog once, registers its result here and passes the token in `BatchPrintTool.Options.dialog`.
@MainActor
public enum BatchPrintSetup {
    private static var stored: [String: NSPrintInfo] = [:]

    public static func register(_ info: NSPrintInfo) -> String {
        let token = UUID().uuidString
        if stored.count > 20 { stored.removeAll() }
        stored[token] = info.copy() as? NSPrintInfo ?? info
        return token
    }

    public static func info(for token: String) -> NSPrintInfo? {
        stored[token]
    }
}
