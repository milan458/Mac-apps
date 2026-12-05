import FitCore
import Foundation

/// Convert Spreadsheets: CSV, TSV, Excel (.xlsx) and JSON tables into each other. Excel files
/// are read and written by `XLSXWorkbook` (FitCore): our own ZIP and SpreadsheetML code, no
/// Excel or Numbers needed. CSV for Excel is saved as UTF-8 with a byte order mark, so accents
/// and symbols open correctly.
public struct ConvertSpreadsheetsTool: FileTool {
    public struct Options: ToolOptions {
        /// "xlsx", "csv", "tsv" or "json".
        public var format: String = "xlsx"
        /// From a workbook: "all" sheets (one file each for CSV) or the "first" only.
        public var sheets: String = "all"
        /// CSV and TSV: UTF-8 with a byte order mark, which Excel needs to show accents.
        public var excelFriendly: Bool = true
        /// CSV: "comma" or "semicolon".
        public var delimiter: String = "comma"
        /// Excel: values like 12.5 become numbers you can add up (not 007 or long IDs).
        public var numbersAsNumbers: Bool = true
        /// The first row is a header: bold and frozen in Excel, the keys of each object in JSON.
        public var headerRow: Bool = true

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var csv = Options(); csv.format = "csv"
            var plain = Options(); plain.format = "csv"; plain.excelFriendly = false
            var tsv = Options(); tsv.format = "tsv"
            var json = Options(); json.format = "json"
            return [
                ToolPreset("Excel workbook", detail: "An .xlsx file", Options()),
                ToolPreset("CSV for Excel", detail: "UTF-8 that Excel opens correctly", csv),
                ToolPreset("Plain CSV", detail: "UTF-8 without a byte order mark", plain),
                ToolPreset("Tab separated", detail: "A .tsv file", tsv),
                ToolPreset("JSON", detail: "A list of rows", json),
            ]
        }
    }

    public static let extensions: Set<String> = ["csv", "tsv", "txt", "xlsx", "json"]

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "convert-spreadsheets", name: "Convert Spreadsheets",
                       summary: "Turn CSV, TSV, Excel and JSON tables into each other, with text Excel opens correctly.",
                       categories: [.files], accepts: [.other],
                       keywords: ["csv", "xlsx", "excel", "tsv", "spreadsheet", "numbers", "json", "csv to excel", "excel to csv",
                                  "xlsx to csv", "utf-8", "encoding", "workbook"],
                       pickerRank: 72)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let ext = input.pathExtension.lowercased()
        guard Self.extensions.contains(ext) else {
            throw ToolFailure("Convert Spreadsheets takes .csv, .tsv, .xlsx and .json files, and “\(input.lastPathComponent)” isn't one.",
                              suggestion: "For an older .xls or a Numbers file, save it as .xlsx or CSV first.")
        }
        let target = o.format.lowercased()
        guard ["xlsx", "csv", "tsv", "json"].contains(target) else {
            throw ToolFailure("“\(o.format)” isn't a format this tool makes.", suggestion: "Use xlsx, csv, tsv or json.")
        }
        let sameKind = (ext == target) || (ext == "txt" && target == "csv")
        if sameKind && !(target == "csv" && o.delimiter.lowercased() == "semicolon") {
            throw ToolSkip("It's already \(target.uppercased()). Use Clean Up CSV to change its delimiter or encoding.")
        }
        let base = input.deletingPathExtension().lastPathComponent

        // Read.
        var sheets: [XLSXWorkbook.Sheet]
        switch ext {
        case "xlsx":
            sheets = try XLSXWorkbook.read(try DataTools.read(input))
        case "json":
            let node: DataNode
            do { node = try JSONText.parse(try DataTools.read(input)) } catch {
                throw DataTools.failure(error, file: input, format: "JSON")
            }
            sheets = [XLSXWorkbook.Sheet(name: base, rows: CSVData.rows(from: node).table)]
        default:
            let table = try DataTools.readTable(input, delimiter: ext == "tsv" ? "\t" : nil)
            sheets = [XLSXWorkbook.Sheet(name: base, rows: table.rows)]
        }
        job.progress(0.4)
        try Task.checkCancellation()
        let total = sheets.count
        if o.sheets.lowercased() == "first" { sheets = Array(sheets.prefix(1)) }
        sheets = sheets.filter { !$0.rows.isEmpty }
        guard !sheets.isEmpty else { throw ToolSkip("There are no rows in this file to convert.") }

        var notes: [String] = []
        var files: [ProducedFile] = []
        switch target {
        case "xlsx":
            var w = XLSXWorkbook.WriteOptions()
            w.numbersAsNumbers = o.numbersAsNumbers
            w.headerRow = o.headerRow
            let out = job.output(for: input, suffix: "", ext: "xlsx")
            try DataTools.write(try XLSXWorkbook.write(sheets, options: w), to: out)
            files.append(ProducedFile(url: out))
        case "csv", "tsv":
            let delimiter: Character = target == "tsv" ? "\t" : (o.delimiter.lowercased() == "semicolon" ? ";" : ",")
            for (i, sheet) in sheets.enumerated() {
                var text = CSV.format(sheet.rows, delimiter: delimiter)
                if o.excelFriendly { text = "\u{FEFF}" + text }
                let name = sheets.count == 1 ? base : "\(base) - \(OutputNaming.sanitize(sheet.name))"
                let out = job.output(named: "sheet-\(i + 1).\(target)")
                try DataTools.write(Data(text.utf8), to: out)
                files.append(ProducedFile(url: out, preferredName: "\(name).\(target)"))
            }
        default:
            let node: DataNode
            if sheets.count == 1 {
                node = CSVData.node(from: sheets[0].rows, header: o.headerRow, detectTypes: true)
            } else {
                node = .object(sheets.map { DataMember($0.name, CSVData.node(from: $0.rows, header: o.headerRow, detectTypes: true)) })
            }
            let out = job.output(for: input, suffix: "", ext: "json")
            try DataTools.write(Data(JSONText.format(node).utf8), to: out)
            files.append(ProducedFile(url: out))
        }

        let rows = sheets.reduce(0) { $0 + $1.rows.count }
        notes.append("\(DataTools.count(rows, "row")) from \(DataTools.count(sheets.count, "sheet")).")
        if total > sheets.count && o.sheets.lowercased() == "first" {
            notes.append("Only the first of \(total) sheets was converted.")
        } else if total > sheets.count {
            notes.append("Skipped \(DataTools.count(total - sheets.count, "empty sheet")).")
        }
        if ext == "xlsx" { notes.append("Formulas were saved as their last calculated values.") }
        job.progress(1)
        let detail: String
        switch target {
        case "xlsx": detail = "Excel workbook"
        case "json": detail = "JSON"
        default: detail = o.excelFriendly ? "UTF-8 for Excel" : "UTF-8"
        }
        return ToolProduct(files: files, notes: notes, detail: detail)
    }
}
