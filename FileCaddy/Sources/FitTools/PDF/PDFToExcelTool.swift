import Foundation
import FitCore
import PDFKit

/// PDF to Excel: finds the tables in a PDF and saves them as a spreadsheet (or CSV). Words and
/// their positions come from PDFKit (per-character bounds); scanned pages are read with Vision
/// text recognition, word by word. `TableExtraction` in FitCore groups the words into rows and
/// columns, using the table's drawn lines when it has them. Written with `XLSXWorkbook`.
public struct PDFToExcelTool: FileTool {
    public struct Options: ToolOptions {
        /// "xlsx" or "csv".
        public var format: String = "xlsx"
        /// "tables": a sheet per table. "combined": every table in one sheet, a repeated header
        /// row left out (statements that continue over pages). "pages": a sheet per page with all
        /// its text laid out in columns.
        public var layout: String = "tables"
        public var pages: String = "all"
        /// Read scanned pages (pictures of text) with text recognition.
        public var readScans: Bool = true
        /// "1,234.50" and "(12.00)" become numbers a spreadsheet can add up.
        public var cleanNumbers: Bool = true
        public var password: String = ""

        public init() {}

        public static var presets: [ToolPreset<PDFToExcelTool.Options>] {
            var statement = Options(); statement.layout = "combined"
            var pages = Options(); pages.layout = "pages"
            var csv = Options(); csv.format = "csv"; csv.layout = "combined"
            return [
                ToolPreset("Excel, a sheet per table", Options()),
                ToolPreset("Bank statement", detail: "All pages in one sheet", statement),
                ToolPreset("Whole pages", detail: "Every line, in columns", pages),
                ToolPreset("CSV", detail: "One CSV for any app", csv),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "pdf-to-excel",
        name: "PDF to Excel",
        summary: "Get the tables out of a PDF into an Excel spreadsheet or CSV, scanned pages too.",
        categories: [.pdf],
        accepts: [.pdf],
        keywords: ["pdf to excel", "pdf to xlsx", "pdf to csv", "pdf table", "extract table", "bank statement", "spreadsheet",
                   "excel", "xlsx", "csv", "numbers", "invoice"],
        pickerRank: 35,
        maxParallel: 2
    )

    public init() {}

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let format = o.format.lowercased()
        guard ["xlsx", "csv"].contains(format) else {
            throw ToolFailure("“\(o.format)” isn't a format PDF to Excel saves.", suggestion: "Use xlsx or csv.")
        }
        let layout = o.layout.lowercased()
        guard ["tables", "combined", "pages"].contains(layout) else {
            throw ToolFailure("“\(o.layout)” isn't a layout.", suggestion: "Use tables, combined or pages.")
        }
        let doc = try PDFSupport.open(job.input, password: o.password.isEmpty ? nil : o.password)
        let targets = Array(Set(try PageSelection.pages(o.pages, pageCount: doc.pageCount))).sorted()

        // macOS 26 seam: Vision's document recognition (RecognizeDocumentsRequest) reads tables with
        // their cells and spans directly. The SDK FileCaddy builds with (Xcode 16, macOS 15) doesn't
        // have it yet; when it does, try it first here behind `if #available(macOS 26, *)` and keep
        // the word clustering below as the fallback for macOS 14 and 15.

        var tables: [TableExtraction.Table] = []
        var pageSheets: [XLSXWorkbook.Sheet] = []
        var scanned = 0, empty = 0
        for (i, number) in targets.enumerated() {
            try Task.checkCancellation()
            guard let page = doc.page(at: number - 1) else { continue }
            var words = PDFTextReader.words(on: page)
            var rulings: [PDFRuling] = []
            if words.count < 3 {
                if o.readScans {
                    job.status("Reading scanned page \(number)…")
                    words = try PDFTextReader.ocrWords(on: page)
                    if !words.isEmpty { scanned += 1 }
                }
            } else {
                rulings = PDFTextReader.rulings(on: page)
            }
            if words.isEmpty { empty += 1 }
            if layout == "pages" {
                let rows = TableExtraction.pageGrid(words, rulings: rulings)
                if !rows.isEmpty { pageSheets.append(XLSXWorkbook.Sheet(name: "Page \(number)", rows: clean(rows, o))) }
            } else {
                tables += TableExtraction.tables(words, rulings: rulings, page: number)
                // Pages are kept for the fallback below (no table found anywhere).
                let rows = TableExtraction.pageGrid(words, rulings: rulings)
                if !rows.isEmpty { pageSheets.append(XLSXWorkbook.Sheet(name: "Page \(number)", rows: clean(rows, o))) }
            }
            job.progress(Double(i + 1) / Double(targets.count) * 0.9)
        }

        guard empty < targets.count else {
            if o.readScans {
                throw ToolFailure("No text was found on \(targets.count == 1 ? "this page" : "these pages").",
                                  suggestion: "If it's a photo of a document, check it's sharp and the right way up.")
            }
            throw ToolFailure("This PDF has no text, only pictures of pages.", suggestion: "Turn on “Read scanned pages”, or run Make PDF Searchable first.")
        }

        var notes: [String] = []
        let sheets: [XLSXWorkbook.Sheet]
        var headerRow = true
        if layout == "pages" || tables.isEmpty {
            if layout != "pages" { notes.append("No tables were found, so each page's text is laid out in columns instead.") }
            sheets = pageSheets
            headerRow = false
        } else if layout == "combined" {
            sheets = [XLSXWorkbook.Sheet(name: "Tables", rows: clean(TableExtraction.combine(tables), o))]
            notes.append("\(DocumentSupport.plural(tables.count, "table")) from \(DocumentSupport.plural(Set(tables.map(\.page)).count, "page")), in one sheet.")
        } else {
            var perPage: [Int: Int] = [:]
            sheets = tables.map { t in
                perPage[t.page, default: 0] += 1
                let name = perPage[t.page]! == 1 ? "Page \(t.page)" : "Page \(t.page) (\(perPage[t.page]!))"
                return XLSXWorkbook.Sheet(name: name, rows: clean(t.rows, o))
            }
            notes.append("Found \(DocumentSupport.plural(tables.count, "table")) on \(DocumentSupport.plural(Set(tables.map(\.page)).count, "page")).")
        }
        guard !sheets.isEmpty else { throw ToolFailure("No text was found to put in a spreadsheet.") }
        if scanned > 0 {
            notes.append("Read \(DocumentSupport.plural(scanned, "scanned page")) with text recognition: check the numbers against the PDF.")
        }

        let out = job.output(for: job.input, suffix: "", ext: format)
        if format == "xlsx" {
            var options = XLSXWorkbook.WriteOptions()
            options.headerRow = headerRow
            let data = try XLSXWorkbook.write(sheets, options: options)
            do { try data.write(to: out) } catch { throw ToolFailure("Couldn't save the spreadsheet.", suggestion: "Check your disk has free space.") }
        } else {
            var rows: [[String]] = []
            for (k, sheet) in sheets.enumerated() {
                if k > 0 { rows.append([]) }
                rows += sheet.rows
            }
            // A byte-order mark so Excel opens accented letters correctly.
            let text = "\u{FEFF}" + CSV.format(rows)
            do { try Data(text.utf8).write(to: out) } catch { throw ToolFailure("Couldn't save the CSV file.", suggestion: "Check your disk has free space.") }
        }
        job.progress(1)
        let rowCount = sheets.reduce(0) { $0 + $1.rows.count }
        let detail = format == "xlsx" ? "\(DocumentSupport.plural(sheets.count, "sheet")) · \(DocumentSupport.plural(rowCount, "row"))"
            : "CSV · \(DocumentSupport.plural(rowCount, "row"))"
        return ToolProduct(file: out, notes: notes, detail: detail)
    }

    private func clean(_ rows: [[String]], _ o: Options) -> [[String]] {
        guard o.cleanNumbers else { return rows }
        return rows.map { $0.map(TableExtraction.cleanNumber) }
    }
}
