import CoreGraphics
import CoreText
import Foundation
import FitCore
import PDFKit

/// Excel to PDF: Numbers opens each spreadsheet (Excel or CSV) and exports it as a PDF, through
/// Apple Events like Convert Pages, Numbers & Keynote (`AppExport`). Without Numbers, CSV and
/// .xlsx files are laid out as tables by FileCaddy itself (`TablePDF`): values only, header row
/// repeated on each page, wide tables turned landscape.
public struct ExcelToPDFTool: FileTool {
    public struct Options: ToolOptions {
        /// "auto" (Numbers when it's installed, else FileCaddy's table), "numbers" or "table".
        public var engine: String = "auto"
        /// FileCaddy's table: "a4" or "letter".
        public var pageSize: String = "a4"
        /// FileCaddy's table: "auto", "portrait" or "landscape".
        public var orientation: String = "auto"
        /// FileCaddy's table: text size in points.
        public var fontSize: Int = 9

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var table = Options(); table.engine = "table"
            var landscape = Options(); landscape.engine = "table"; landscape.orientation = "landscape"
            var letter = Options(); letter.pageSize = "letter"
            var numbers = Options(); numbers.engine = "numbers"
            return [
                ToolPreset("PDF", detail: "Numbers when installed, else a plain table", Options()),
                ToolPreset("Plain table", detail: "No Numbers needed; values only", table),
                ToolPreset("Wide table, landscape", detail: "No Numbers needed", landscape),
                ToolPreset("Letter paper", letter),
                ToolPreset("Exactly as Numbers shows it", detail: "Needs Numbers", numbers),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "excel-to-pdf",
        name: "Excel to PDF",
        summary: "Turn Excel spreadsheets and CSV files into PDFs that fit the page. Uses Numbers, or lays out CSVs itself.",
        categories: [.pdf, .files],
        accepts: [.other],
        keywords: ["excel", "xlsx", "xls", "csv", "excel to pdf", "xlsx to pdf", "csv to pdf", "spreadsheet", "spreadsheet to pdf",
                   "numbers", "table", "sheet"],
        pickerRank: 24,
        maxParallel: 1
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let name = input.lastPathComponent
        let ext = input.pathExtension.lowercased()
        guard IWorkExport.app(forOfficeExtension: ext) == .numbers else {
            throw ToolSkip("Excel to PDF takes .xlsx, .xls and .csv files, not “\(name)”.")
        }
        let engine = o.engine.lowercased()
        guard ["auto", "numbers", "table"].contains(engine) else {
            throw ToolFailure("“\(o.engine)” isn't an engine.", suggestion: "Use auto, numbers or table.")
        }
        let tableReadable = ["csv", "tsv", "xlsx", "xlsm", "xltx"].contains(ext)
        let hasNumbers = AppExport.isInstalled(.numbers)
        let out = job.output(for: input, suffix: "", ext: "pdf")

        if engine == "numbers" || (engine == "auto" && (hasNumbers || !tableReadable)) {
            guard hasNumbers else {
                if !tableReadable {
                    throw ToolFailure("Excel to PDF uses Numbers to read old .xls files like “\(name)”, and Numbers isn't installed on this Mac.",
                                      suggestion: "Get Numbers free from the App Store, or save the file as .xlsx or .csv in Excel.")
                }
                throw ToolFailure("Numbers isn't installed on this Mac.",
                                  suggestion: "Get Numbers free from the App Store, or choose the Plain table preset.")
            }
            var notes = try await AppExport.export(job, input: input, app: .numbers, exportFormat: "PDF", properties: nil, to: out,
                                                   optionsNote: "")
            notes.insert("Exported by Numbers, as it lays out each sheet.", at: 0)
            return ToolProduct(file: out, notes: notes, detail: "Numbers · Apple Events")
        }

        guard tableReadable else {
            throw ToolFailure("FileCaddy's own table can't read old .xls files like “\(name)”.",
                              suggestion: "Choose the PDF preset to use Numbers, or save it as .xlsx or .csv in Excel.")
        }
        guard (6...24).contains(o.fontSize) else { throw ToolFailure("The text size must be between 6 and 24 points.") }
        let orientation = o.orientation.lowercased()
        guard ["auto", "portrait", "landscape"].contains(orientation) else {
            throw ToolFailure("“\(o.orientation)” isn't an orientation.", suggestion: "Use auto, portrait or landscape.")
        }
        let paper = try DocumentSupport.pageSize(o.pageSize)
        job.status("Laying out the table…")
        let sheets = try Self.sheets(input)
        guard sheets.contains(where: { !$0.rows.isEmpty }) else {
            throw ToolSkip("“\(name)” has no cells with anything in them.")
        }
        job.progress(0.3)
        let result = try TablePDF.render(sheets, paper: paper, orientation: orientation, fontSize: CGFloat(o.fontSize), to: out)
        job.progress(0.95)
        var notes = ["\(DocumentSupport.plural(result.pages, "page")), \(result.landscape ? "landscape" : "portrait")."]
        if ext != "csv" && ext != "tsv" { notes.append("Values only: Excel's colours, fonts and charts aren't drawn. Choose the PDF preset with Numbers installed to keep them.") }
        if result.truncatedRows > 0 { notes.append("Left out \(TextStats.number(result.truncatedRows)) rows after the first \(TextStats.number(TablePDF.maxRows)).") }
        if !hasNumbers && engine == "auto" { notes.append("Numbers isn't installed, so FileCaddy laid out the table itself.") }
        return ToolProduct(file: out, notes: notes, detail: "FileCaddy table · Core Text")
    }

    /// The sheets of a CSV, TSV or Excel file, with empty rows and columns at the ends removed.
    static func sheets(_ url: URL) throws -> [XLSXWorkbook.Sheet] {
        let ext = url.pathExtension.lowercased()
        let data: Data
        do { data = try Data(contentsOf: url) } catch { throw ToolFailure.unreadable(url) }
        var sheets: [XLSXWorkbook.Sheet]
        if ext == "csv" || ext == "tsv" {
            guard let text = CSV.decode(data)?.text else {
                throw ToolFailure("“\(url.lastPathComponent)” isn't text.", suggestion: "Open it in a text editor to check it's a CSV file.")
            }
            let table = CSV.parse(text, delimiter: ext == "tsv" ? "\t" : nil)
            sheets = [XLSXWorkbook.Sheet(name: url.deletingPathExtension().lastPathComponent, rows: [table.header] + table.rows)]
        } else {
            do { sheets = try XLSXWorkbook.read(data) } catch let f as ToolFailure { throw f } catch {
                throw ToolFailure("Couldn't read “\(url.lastPathComponent)” as an Excel file.",
                                  suggestion: "It may be damaged or password-protected. Check it opens in Excel or Numbers.")
            }
        }
        return sheets.map { sheet in
            var rows = sheet.rows.map { row -> [String] in
                var r = row
                while let last = r.last, last.trimmingCharacters(in: .whitespaces).isEmpty { r.removeLast() }
                return r
            }
            while let last = rows.last, last.isEmpty { rows.removeLast() }
            return XLSXWorkbook.Sheet(name: sheet.name, rows: rows)
        }
    }
}

/// Draws spreadsheet rows as a ruled table on PDF pages with Core Text: column widths from the
/// text (`TablePages`), long text wrapped, numbers right-aligned, the first row as a bold header
/// repeated on every page, and the sheet name and page number in the footer.
enum TablePDF {
    static let maxRows = 20_000
    static let margin: CGFloat = 36
    static let padding: CGFloat = 4

    struct Result {
        var pages: Int
        var landscape: Bool
        var truncatedRows: Int
    }

    struct Laid {
        var name: String
        var header: [String]
        var rows: [[String]]
        var widths: [CGFloat]
        var headerHeight: CGFloat
        var heights: [CGFloat]
        var pages: [Range<Int>]
    }

    static func render(_ sheets: [XLSXWorkbook.Sheet], paper: CGSize, orientation: String, fontSize: CGFloat, to url: URL) throws -> Result {
        let font = CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
        let bold = CTFontCreateWithName("Helvetica-Bold" as CFString, fontSize, nil)
        let used = sheets.filter { !$0.rows.isEmpty }
        var truncated = 0
        let trimmed = used.map { sheet -> XLSXWorkbook.Sheet in
            if sheet.rows.count > maxRows { truncated += sheet.rows.count - maxRows }
            return XLSXWorkbook.Sheet(name: sheet.name, rows: Array(sheet.rows.prefix(maxRows)))
        }

        // Natural column widths decide the orientation for the whole document.
        let naturals = trimmed.map { naturalWidths($0.rows, font: font, bold: bold) }
        let portrait = CGSize(width: min(paper.width, paper.height), height: max(paper.width, paper.height))
        let landscape: Bool
        switch orientation {
        case "landscape": landscape = true
        case "portrait": landscape = false
        default: landscape = naturals.contains { TablePages.prefersLandscape(natural: $0.map { Double($0) }, portraitWidth: Double(portrait.width - 2 * margin)) }
        }
        let page = landscape ? CGSize(width: portrait.height, height: portrait.width) : portrait
        let available = page.width - 2 * margin
        let footer = fontSize * 2
        let titleHeight = trimmed.count > 1 ? fontSize * 2.2 : 0

        var laid: [Laid] = []
        for (sheet, natural) in zip(trimmed, naturals) {
            let widths = TablePages.columnWidths(natural: natural.map { Double($0) }, available: Double(available), minimum: Double(fontSize * 3))
                .map { CGFloat($0) }
            let columns = widths.count
            func padded(_ row: [String]) -> [String] { row + Array(repeating: "", count: max(0, columns - row.count)) }
            let header = padded(sheet.rows[0])
            let body = sheet.rows.dropFirst().map(padded)
            let headerHeight = rowHeight(header, widths: widths, font: bold)
            let heights = body.map { rowHeight($0, widths: widths, font: font) }
            let pages = TablePages.pages(rowHeights: heights.map { Double($0) }, headerHeight: Double(headerHeight),
                                         available: Double(page.height - 2 * margin - footer - titleHeight))
            laid.append(Laid(name: sheet.name, header: header, rows: Array(body), widths: widths, headerHeight: headerHeight,
                             heights: heights, pages: pages))
        }
        let total = laid.reduce(0) { $0 + $1.pages.count }

        var box = CGRect(origin: .zero, size: page)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else {
            throw ToolFailure("Couldn't create the PDF.", suggestion: "Check there's free space on the disk.")
        }
        var number = 0
        for sheet in laid {
            for range in sheet.pages {
                number += 1
                ctx.beginPDFPage(nil)
                var y = page.height - margin
                if titleHeight > 0 {
                    draw(sheet.name, in: CGRect(x: margin, y: y - titleHeight, width: available, height: titleHeight), font: bold, ctx: ctx)
                    y -= titleHeight
                }
                y = drawRow(sheet.header, widths: sheet.widths, height: sheet.headerHeight, top: y, font: bold, header: true, ctx: ctx)
                for i in range {
                    y = drawRow(sheet.rows[i], widths: sheet.widths, height: sheet.heights[i], top: y, font: font, header: false, ctx: ctx)
                }
                let label = (laid.count > 1 ? sheet.name + " · " : "") + "Page \(number) of \(total)"
                let small = CTFontCreateWithName("Helvetica" as CFString, max(6, fontSize - 1), nil)
                draw(label, in: CGRect(x: margin, y: margin - fontSize, width: available, height: fontSize * 1.6), font: small, ctx: ctx,
                     alignment: .center, gray: 0.45)
                ctx.endPDFPage()
            }
        }
        ctx.closePDF()
        guard let doc = PDFDocument(url: url), doc.pageCount == total else {
            throw ToolFailure("Couldn't make the PDF.", suggestion: "Try again; if it keeps failing, open the file in Numbers instead.")
        }
        return Result(pages: total, landscape: landscape, truncatedRows: truncated)
    }

    static func naturalWidths(_ rows: [[String]], font: CTFont, bold: CTFont) -> [CGFloat] {
        let columns = rows.map(\.count).max() ?? 0
        var widths = [CGFloat](repeating: 0, count: columns)
        for (r, row) in rows.prefix(2_000).enumerated() {
            for (c, cell) in row.enumerated() where !cell.isEmpty {
                // The longest line of the cell, up to a sensible width (longer text wraps).
                let longest = cell.components(separatedBy: .newlines).max { $0.count < $1.count } ?? cell
                let w = textWidth(String(longest.prefix(120)), font: r == 0 ? bold : font) + 2 * padding + 1
                widths[c] = max(widths[c], min(w, 260))
            }
        }
        return widths
    }

    static func attributed(_ text: String, font: CTFont, alignment: CTTextAlignment = .left, gray: CGFloat = 0) -> CFAttributedString {
        var align = alignment
        let style: CTParagraphStyle = withUnsafeBytes(of: &align) { raw in
            var setting = CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: raw.baseAddress!)
            return CTParagraphStyleCreate(&setting, 1)
        }
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: gray, alpha: 1),
            NSAttributedString.Key(kCTParagraphStyleAttributeName as String): style,
        ]
        return NSAttributedString(string: text, attributes: attrs) as CFAttributedString
    }

    static func textWidth(_ text: String, font: CTFont) -> CGFloat {
        let line = CTLineCreateWithAttributedString(attributed(text, font: font))
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    static func textHeight(_ text: String, width: CGFloat, font: CTFont) -> CGFloat {
        guard !text.isEmpty else { return CTFontGetAscent(font) + CTFontGetDescent(font) }
        let setter = CTFramesetterCreateWithAttributedString(attributed(text, font: font))
        let size = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(location: 0, length: 0), nil,
                                                                CGSize(width: max(4, width), height: .greatestFiniteMagnitude), nil)
        return ceil(size.height)
    }

    static func rowHeight(_ row: [String], widths: [CGFloat], font: CTFont) -> CGFloat {
        var h: CGFloat = 0
        for (c, w) in widths.enumerated() {
            let text = c < row.count ? row[c] : ""
            h = max(h, textHeight(text, width: w - 2 * padding, font: font))
        }
        return min(h, 400) + 2 * padding
    }

    static func isNumber(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "$€£¥%"))
        return !t.isEmpty && Double(t) != nil
    }

    /// Draws one row whose top is at `top`; returns the row's bottom.
    static func drawRow(_ row: [String], widths: [CGFloat], height: CGFloat, top: CGFloat, font: CTFont, header: Bool, ctx: CGContext) -> CGFloat {
        let bottom = top - height
        let width = widths.reduce(0, +)
        if header {
            ctx.setFillColor(CGColor(gray: 0.9, alpha: 1))
            ctx.fill(CGRect(x: margin, y: bottom, width: width, height: height))
        }
        var x = margin
        for (c, w) in widths.enumerated() {
            let text = c < row.count ? row[c] : ""
            if !text.isEmpty {
                let rect = CGRect(x: x + padding, y: bottom + padding, width: w - 2 * padding, height: height - 2 * padding)
                draw(text, in: rect, font: font, ctx: ctx, alignment: !header && isNumber(text) ? .right : .left)
            }
            x += w
        }
        ctx.setStrokeColor(CGColor(gray: 0.6, alpha: 1))
        ctx.setLineWidth(0.5)
        ctx.stroke(CGRect(x: margin, y: bottom, width: width, height: height))
        x = margin
        for w in widths.dropLast() {
            x += w
            ctx.move(to: CGPoint(x: x, y: bottom))
            ctx.addLine(to: CGPoint(x: x, y: top))
        }
        ctx.strokePath()
        return bottom
    }

    static func draw(_ text: String, in rect: CGRect, font: CTFont, ctx: CGContext, alignment: CTTextAlignment = .left, gray: CGFloat = 0) {
        let setter = CTFramesetterCreateWithAttributedString(attributed(text, font: font, alignment: alignment, gray: gray))
        let path = CGPath(rect: rect, transform: nil)
        let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), path, nil)
        ctx.saveGState()
        ctx.textMatrix = .identity
        CTFrameDraw(frame, ctx)
        ctx.restoreGState()
    }
}
