import AppKit
import CoreGraphics
import CryptoKit
import Foundation
import FitCore
import PDFKit

/// PDF to Word: an editable .docx rebuilt from a PDF. PDFKit gives each line's text, size and
/// style; `PDFWordLayout` (FitCore) turns lines into headings, paragraphs, lists and tables (cells
/// found from the gaps between characters); pictures are the PDF's own images (the Extract PDF
/// Images engine), placed where the page drew them; scanned pages are read with Vision. The
/// .docx is written by `DOCXWriter` in FitCore, because AppKit's Word writer drops pictures.
/// The layout is rebuilt, not copied, and the result says so.
public struct PDFToWordTool: FileTool {
    public struct Options: ToolOptions {
        /// A page break wherever the PDF starts a new page.
        public var keepPageBreaks: Bool = false
        public var pictures: Bool = true
        /// Lines whose text lines up in columns become Word tables.
        public var tables: Bool = true
        /// Read pages that are only pictures of text (scans) with Live Text.
        public var ocr: Bool = true
        /// Pages to convert ("all", "1-3, 7").
        public var pages: String = "all"
        public var password: String = ""

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var breaks = Options(); breaks.keepPageBreaks = true
            var text = Options(); text.pictures = false
            var quick = Options(); quick.ocr = false
            return [
                ToolPreset("Editable text", detail: "Paragraphs, headings, tables and pictures", Options()),
                ToolPreset("Keep page breaks", detail: "Each PDF page starts a new page", breaks),
                ToolPreset("Text only (no pictures)", detail: "Smaller, just the words and tables", text),
                ToolPreset("Skip scanned pages", detail: "Faster; pages that are pictures are left out", quick),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "pdf-to-word",
        name: "PDF to Word",
        summary: "Turn a PDF into a Word file you can edit, with its headings, paragraphs, tables and pictures rebuilt.",
        categories: [.pdf],
        accepts: [.pdf],
        keywords: ["pdf to word", "pdf to docx", "pdf to doc", "convert pdf to word", "editable", "edit pdf text", "word",
                   "docx", "ocr", "scanned pdf to word"],
        pickerRank: 21,
        maxParallel: 2
    )

    /// Resolution scanned pages are read at.
    static let ocrDPI: CGFloat = 300

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let doc = try PDFSupport.open(input, password: o.password.isEmpty ? nil : o.password)
        let targets = Array(Set(try PageSelection.pages(o.pages, pageCount: doc.pageCount))).sorted()
        guard let firstPage = doc.page(at: (targets.first ?? 1) - 1) else { throw ToolFailure.unreadable(input) }

        return try withExtendedLifetime(doc) { () throws -> ToolProduct in
            var lines: [PDFWordLine] = []
            var pictures: [PDFWordPicture] = []
            var images: [DOCXPicture] = []
            var seenInMargins: [Data: Int] = [:]
            var scanned = 0, unreadScans = 0

            for (i, number) in targets.enumerated() {
                try Task.checkCancellation()
                guard let page = doc.page(at: number - 1) else { continue }
                let index = number - 1
                var isScan = false
                if PDFSupport.hasText(page) {
                    lines += Self.lines(on: page, index: index)
                } else if o.ocr {
                    job.status("Reading scanned page \(number) with Live Text…")
                    let found = try Self.recognisedLines(on: page, index: index)
                    if found.isEmpty { unreadScans += 1 } else { scanned += 1 }
                    lines += found
                    isScan = true
                } else {
                    unreadScans += 1
                    isScan = true
                }
                if o.pictures {
                    let bounds = page.bounds(for: .mediaBox)
                    for placed in PictureFinder.pictures(on: page) {
                        // A scan's page picture is the text just read; tiny marks are decoration.
                        let area = placed.rect.width * placed.rect.height
                        if isScan && area > bounds.width * bounds.height * 0.5 { continue }
                        if placed.rect.width < 12 || placed.rect.height < 12 { continue }
                        guard let picture = placed.picture else { continue }
                        let top = Double(bounds.maxY - placed.rect.maxY)
                        let inMargin = top < Double(bounds.height) * 0.12 || Double(bounds.maxY - placed.rect.minY) > Double(bounds.height) * 0.9
                        if inMargin {
                            // The same logo at the top or bottom of every page is a letterhead: keep it once.
                            let key = Data(SHA256.hash(data: picture.data))
                            seenInMargins[key, default: 0] += 1
                            if seenInMargins[key, default: 0] > 1 { continue }
                        }
                        images.append(picture)
                        pictures.append(PDFWordPicture(page: index, top: top, left: Double(placed.rect.minX - bounds.minX),
                                                       width: Double(placed.rect.width), height: Double(placed.rect.height),
                                                       index: images.count - 1))
                    }
                }
                job.progress(0.05 + 0.75 * Double(i + 1) / Double(targets.count))
            }

            let size = firstPage.bounds(for: .mediaBox).size
            let pageWidth = Double(max(size.width, 200)), pageHeight = Double(max(size.height, 200))
            let margin = min(72, pageWidth * 0.1)
            let textWidth = pageWidth - 2 * margin
            let layout = PDFWordLayout.layout(lines, pictures: pictures, textWidth: textWidth,
                                              options: .init(keepPageBreaks: o.keepPageBreaks, pictures: o.pictures, tables: o.tables))
            guard layout.blocks.contains(where: { if case .pageBreak = $0 { return false } else { return true } }) else {
                if unreadScans > 0 && !o.ocr {
                    throw ToolFailure("“\(input.lastPathComponent)” is scanned pages with no text layer.",
                                      suggestion: "Turn on “Read scanned pages” to read them with Live Text.")
                }
                throw ToolFailure("There's no text or pictures in “\(input.lastPathComponent)” to put in a Word file.",
                                  suggestion: "Check it opens in Preview and shows text you can select.")
            }
            let title = (doc.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let document = DOCXDocument(blocks: layout.blocks, pictures: images,
                                        title: title?.isEmpty == false ? title! : input.deletingPathExtension().lastPathComponent,
                                        pageWidth: pageWidth, pageHeight: pageHeight, margin: margin,
                                        bodySize: min(max(layout.bodySize, 8), 16))
            job.status("Writing the Word file…")
            let data = try DOCXWriter.package(document)
            try Self.check(data)
            let out = job.output(for: input, suffix: "", ext: "docx")
            do { try data.write(to: out) } catch {
                throw ToolFailure("Couldn't save the Word file.", suggestion: "Check there's free space on the disk.")
            }
            job.progress(0.98)

            var parts = ["\(DocumentSupport.plural(targets.count, "page")) rebuilt as an editable Word file"]
            var found: [String] = []
            if layout.headings > 0 { found.append(DocumentSupport.plural(layout.headings, "heading")) }
            if layout.tables > 0 { found.append(DocumentSupport.plural(layout.tables, "table")) }
            if layout.pictures > 0 { found.append(DocumentSupport.plural(layout.pictures, "picture")) }
            if !found.isEmpty { parts.append(found.joined(separator: ", ")) }
            var notes = [parts.joined(separator: ": ") + "."]
            notes.append("The layout is rebuilt, not copied: fonts, columns and exact positions may differ, and complex pages may need tidying.")
            if scanned > 0 { notes.append("Read \(DocumentSupport.plural(scanned, "scanned page")) with Live Text; check names and numbers.") }
            if unreadScans > 0 {
                notes.append(o.ocr ? "\(DocumentSupport.plural(unreadScans, "page")) had no text to read."
                                   : "Left out \(DocumentSupport.plural(unreadScans, "scanned page")) (Read scanned pages is off).")
            }
            return ToolProduct(file: out, notes: notes, detail: "PDFKit · Word written by FileCaddy" + (scanned > 0 ? " · Vision" : ""))
        }
    }

    /// The finished file must open as a Word package with a well-formed document.
    static func check(_ data: Data) throws {
        guard let zip = try? PackageZipReader(data: data), let xml = try? zip.data(named: "word/document.xml"),
              PackageXML.parse(xml) != nil else {
            throw ToolFailure("The Word file came out damaged, so it wasn't saved.", suggestion: "Please send us the PDF so we can fix this.")
        }
    }

    // MARK: Text

    /// Every line of a page's text with its cells, position, size and style (the Convert to
    /// Markdown reading, plus where the gaps between characters split a line into cells).
    static func lines(on page: PDFPage, index: Int) -> [PDFWordLine] {
        let bounds = page.bounds(for: .mediaBox)
        guard let all = page.selection(for: bounds) else { return [] }
        let pageText = (page.string ?? "") as NSString
        var charBoxes: [CGRect]?
        var lines: [PDFWordLine] = []
        for selection in all.selectionsByLine() {
            guard let string = selection.string, !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let box = selection.bounds(for: page)
            var runs: [MarkdownRun] = []
            var size: CGFloat = 0
            var sizeChars = 0, boldChars = 0, monoChars = 0, total = 0
            if let styled = selection.attributedString, styled.length > 0 {
                styled.enumerateAttributes(in: NSRange(location: 0, length: styled.length)) { attrs, range, _ in
                    let piece = (styled.string as NSString).substring(with: range).replacingOccurrences(of: "\n", with: " ")
                    guard !piece.isEmpty else { return }
                    let font = attrs[.font] as? NSFont
                    let traits = font?.fontDescriptor.symbolicTraits ?? []
                    let fontName = font?.fontName.lowercased() ?? ""
                    var run = MarkdownRun(piece)
                    run.bold = traits.contains(.bold) || fontName.contains("bold") || fontName.contains("black") || fontName.contains("heavy")
                    run.italic = traits.contains(.italic) || fontName.contains("italic") || fontName.contains("oblique")
                    let mono = traits.contains(.monoSpace) || ["courier", "menlo", "consolas", "monaco", "mono"].contains { fontName.contains($0) }
                    if let link = attrs[.link] as? URL { run.link = link.absoluteString }
                    if let link = attrs[.link] as? String { run.link = link }
                    runs.append(run)
                    let n = piece.trimmingCharacters(in: .whitespaces).count
                    total += n
                    if run.bold { boldChars += n }
                    if mono { monoChars += n }
                    if let f = font, n > sizeChars { size = f.pointSize; sizeChars = n }
                }
            }
            runs = PDFWordLayout.trimmed(runs)
            if runs.isEmpty { runs = [MarkdownRun(string.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces))] }
            let fontSize = size > 0 ? Double(size) : Double(box.height) * 0.8
            let bold = total > 0 && boldChars * 10 >= total * 9

            // Characters and their edges, to find wide gaps (table cells): the page's characters
            // whose middle falls inside this line's box, in reading order.
            if charBoxes == nil {
                charBoxes = (0..<pageText.length).map { page.characterBounds(at: $0) }
            }
            var found: [(index: Int, rect: CGRect)] = []
            for (i, b) in (charBoxes ?? []).enumerated() where b.width > 0 && b.height > 0 {
                guard b.midY >= box.minY, b.midY <= box.maxY, b.midX >= box.minX - 1, b.midX <= box.maxX + 1 else { continue }
                found.append((i, b))
            }
            if found.isEmpty {
                // No character boxes: feel along the line for which character is where.
                var spans: [Int: (minX: CGFloat, maxX: CGFloat)] = [:]
                var x = box.minX
                while x <= box.maxX {
                    let i = page.characterIndex(at: CGPoint(x: x, y: box.midY))
                    if i >= 0, i < pageText.length {
                        let old = spans[i] ?? (x, x)
                        spans[i] = (min(old.minX, x), max(old.maxX, x + 1))
                    }
                    x += 1
                }
                found = spans.map { (index: $0.key, rect: CGRect(x: $0.value.minX, y: box.minY, width: $0.value.maxX - $0.value.minX, height: box.height)) }
            }
            // PDFKit can hand back several rows of a table as one "line": split it by height.
            var rows: [[(index: Int, rect: CGRect)]] = []
            for c in found.sorted(by: { $0.rect.midY > $1.rect.midY }) {
                if let last = rows.last?.last, abs(last.rect.midY - c.rect.midY) < CGFloat(max(fontSize * 0.5, 2)) {
                    rows[rows.count - 1].append(c)
                } else {
                    rows.append([c])
                }
            }
            func characters(_ row: [(index: Int, rect: CGRect)]) -> [(text: String, left: Double, right: Double)] {
                var out: [(text: String, left: Double, right: Double)] = []
                var lastIndex: Int?
                for c in row.sorted(by: { $0.index < $1.index }) {
                    let left = Double(c.rect.minX - bounds.minX), right = Double(c.rect.maxX - bounds.minX)
                    if let last = lastIndex, c.index > last + 1 { out.append((" ", left, left)) }
                    out.append((pageText.substring(with: NSRange(location: c.index, length: 1)), left, right))
                    lastIndex = c.index
                }
                return out
            }
            let mono = total > 0 && monoChars == total
            if rows.count > 1 {
                for row in rows {
                    let cells = PDFWordLayout.cells(characters(row), gap: max(fontSize * 1.6, 8))
                    guard !cells.isEmpty else { continue }
                    let top = row.map { $0.rect.maxY }.max() ?? box.maxY, bottom = row.map { $0.rect.minY }.min() ?? box.minY
                    lines.append(PDFWordLine(cells: cells, page: index, top: Double(bounds.maxY - top), bottom: Double(bounds.maxY - bottom),
                                             pageWidth: Double(bounds.width), pageHeight: Double(bounds.height), fontSize: fontSize,
                                             bold: bold, monospace: mono))
                }
                continue
            }
            var cells = PDFWordLayout.cells(characters(rows.first ?? []), gap: max(fontSize * 1.6, 8))
            if cells.count <= 1 {
                cells = [PDFTextCell(x: Double(box.minX - bounds.minX), right: Double(box.maxX - bounds.minX), runs: runs)]
            } else if bold {
                cells = cells.map { cell in
                    var c = cell
                    c.runs = c.runs.map { var r = $0; r.bold = true; return r }
                    return c
                }
            }
            lines.append(PDFWordLine(cells: cells, page: index, top: Double(bounds.maxY - box.maxY), bottom: Double(bounds.maxY - box.minY),
                                     pageWidth: Double(bounds.width), pageHeight: Double(bounds.height), fontSize: fontSize,
                                     bold: bold, monospace: mono))
        }
        return PDFWordLayout.joinSameRow(lines)
    }

    /// A scanned page read with Vision, as lines (pieces at the same height become one row).
    static func recognisedLines(on page: PDFPage, index: Int) throws -> [PDFWordLine] {
        guard let cg = page.pageRef else { return [] }
        let size = PDFSupport.displaySize(of: cg)
        let image = try PDFSupport.image(of: page, dpi: ocrDPI)
        let found = try VisionText.recognize(image)
        let w = Double(size.width), h = Double(size.height)
        let pieces = found.compactMap { line -> PDFWordLine? in
            let text = line.text.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { return nil }
            let left = Double(line.box.minX) * w, right = Double(line.box.maxX) * w
            let top = (1 - Double(line.box.maxY)) * h, bottom = (1 - Double(line.box.minY)) * h
            // Vision's box is about a line high; round so one size of type reads as one size.
            let fontSize = max(4, ((bottom - top) * 0.8).rounded())
            return PDFWordLine(cells: [PDFTextCell(x: left, right: right, runs: [MarkdownRun(text)])], page: index, top: top,
                               bottom: bottom, pageWidth: w, pageHeight: h, fontSize: fontSize)
        }
        return PDFWordLayout.rows(pieces)
    }
}

/// Where a page draws its pictures: follows the page's drawing instructions (and the drawings
/// they reuse) keeping track of position and scale, and notes each image drawn and its rectangle.
final class PictureFinder {
    struct Placed {
        var rect: CGRect
        var picture: DOCXPicture?
    }

    private var ctm = CGAffineTransform.identity
    private var stack: [CGAffineTransform] = []
    private var depth = 0
    private var placed: [Placed] = []
    private var drawn = 0
    private let resources: CGPDFDictionaryRef?
    private let table: CGPDFOperatorTableRef
    static let maxPictures = 400

    private init(resources: CGPDFDictionaryRef?, table: CGPDFOperatorTableRef) {
        self.resources = resources
        self.table = table
    }

    static func pictures(on page: PDFPage) -> [Placed] {
        guard let cg = page.pageRef, let table = CGPDFOperatorTableCreate() else { return [] }
        defer { CGPDFOperatorTableRelease(table) }
        let finder = PictureFinder(resources: ExtractPDFImagesTool.resources(of: cg), table: table)
        CGPDFOperatorTableSetCallback(table, "q") { _, info in _ = PictureFinder.from(info)?.save() }
        CGPDFOperatorTableSetCallback(table, "Q") { _, info in _ = PictureFinder.from(info)?.restore() }
        CGPDFOperatorTableSetCallback(table, "cm") { scanner, info in _ = PictureFinder.from(info)?.concat(scanner) }
        CGPDFOperatorTableSetCallback(table, "Do") { scanner, info in _ = PictureFinder.from(info)?.draw(scanner) }
        let stream = CGPDFContentStreamCreateWithPage(cg)
        defer { CGPDFContentStreamRelease(stream) }
        withExtendedLifetime(finder) {
            let scanner = CGPDFScannerCreate(stream, table, Unmanaged.passUnretained(finder).toOpaque())
            CGPDFScannerScan(scanner)
            CGPDFScannerRelease(scanner)
        }
        return finder.placed
    }

    static func from(_ info: UnsafeMutableRawPointer?) -> PictureFinder? {
        guard let info else { return nil }
        return Unmanaged<PictureFinder>.fromOpaque(info).takeUnretainedValue()
    }

    func save() { stack.append(ctm) }

    func restore() { if let last = stack.popLast() { ctm = last } }

    func concat(_ scanner: CGPDFScannerRef) {
        var v = [CGPDFReal](repeating: 0, count: 6)
        for i in (0..<6).reversed() {
            var n: CGPDFReal = 0
            guard CGPDFScannerPopNumber(scanner, &n) else { return }
            v[i] = n
        }
        ctm = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5]).concatenating(ctm)
    }

    func draw(_ scanner: CGPDFScannerRef) {
        var namePointer: UnsafePointer<Int8>?
        guard CGPDFScannerPopName(scanner, &namePointer), let namePointer, drawn < Self.maxPictures else { return }
        let content = CGPDFScannerGetContentStream(scanner)
        guard let object = CGPDFContentStreamGetResource(content, "XObject", namePointer) else { return }
        var stream: CGPDFStreamRef?
        guard CGPDFObjectGetValue(object, .stream, &stream), let stream, let dict = CGPDFStreamGetDictionary(stream) else { return }
        switch ExtractPDFImagesTool.name(dict, "Subtype") {
        case "Image":
            if ExtractPDFImagesTool.bool(dict, "ImageMask") { return }
            drawn += 1
            let rect = CGRect(x: 0, y: 0, width: 1, height: 1).applying(ctm)
            let found = ExtractPDFImagesTool.FoundImage(stream: stream, resources: resources, page: 0)
            var picture: DOCXPicture?
            if let extracted = ExtractPDFImagesTool.extract(found, dict: dict, keepJPEG: true) {
                if extracted.ext == "jpg" || extracted.ext == "png" {
                    picture = DOCXPicture(data: extracted.data, ext: extracted.ext)
                } else if let png = ExtractPDFImagesTool.extract(found, dict: dict, keepJPEG: false) {
                    picture = DOCXPicture(data: png.data, ext: png.ext)
                }
            }
            placed.append(Placed(rect: rect, picture: picture))
        case "Form":
            guard depth < 8 else { return }
            var matrix = CGAffineTransform.identity
            var array: CGPDFArrayRef?
            if CGPDFDictionaryGetArray(dict, "Matrix", &array), let array, CGPDFArrayGetCount(array) == 6 {
                var v = [CGPDFReal](repeating: 0, count: 6)
                for i in 0..<6 {
                    var n: CGPDFReal = 0
                    if CGPDFArrayGetNumber(array, i, &n) { v[i] = n }
                }
                matrix = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5])
            }
            var formResources: CGPDFDictionaryRef?
            let hasOwn = CGPDFDictionaryGetDictionary(dict, "Resources", &formResources)
            guard let inner = (hasOwn ? formResources : nil) ?? resources else { return }
            let saved = ctm
            ctm = matrix.concatenating(ctm)
            depth += 1
            let formStream = CGPDFContentStreamCreateWithStream(stream, inner, content)
            let nested = CGPDFScannerCreate(formStream, table, Unmanaged.passUnretained(self).toOpaque())
            CGPDFScannerScan(nested)
            CGPDFScannerRelease(nested)
            CGPDFContentStreamRelease(formStream)
            depth -= 1
            ctm = saved
        default:
            return
        }
    }
}
