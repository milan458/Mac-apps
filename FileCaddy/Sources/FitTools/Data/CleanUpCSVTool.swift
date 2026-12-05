import FitCore
import Foundation

/// Clean Up CSV: tidies a CSV or TSV and saves it as plain UTF-8. It trims stray spaces, drops
/// empty and repeated rows, repairs text garbled by the wrong encoding (“CafÃ©” → “Café”), pads
/// short rows, and can switch the delimiter, line endings and date style. Reading copes with
/// UTF-8, UTF-16 and Windows Latin 1 (`CSV.decode`); the clean-up rules are `CSVCleanup` (FitCore).
public struct CleanUpCSVTool: FileTool {
    public struct Options: ToolOptions {
        public var trimSpaces: Bool = true
        public var removeEmptyRows: Bool = true
        public var removeDuplicates: Bool = true
        public var removeEmptyColumns: Bool = false
        /// Repair “CafÃ©”-style text from a file opened in the wrong encoding.
        public var fixEncoding: Bool = true
        /// The first row is a header, so it's never removed as a duplicate.
        public var headerRow: Bool = true
        /// "keep" or "iso" (2024-03-31).
        public var dates: String = "keep"
        /// How to read dates like 03/04/2024: "auto", "dayFirst" or "monthFirst".
        public var dateOrder: String = "auto"
        /// "keep", "comma", "semicolon" or "tab".
        public var delimiter: String = "keep"
        /// "crlf" (Windows and Excel) or "lf" (Mac and Linux).
        public var lineEndings: String = "crlf"
        /// "utf8" or "utf8bom" (with a byte order mark, so Excel reads accents correctly).
        public var encoding: String = "utf8bom"

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var light = Options(); light.removeDuplicates = false; light.removeEmptyRows = false
            var dates = Options(); dates.dates = "iso"
            var unix = Options(); unix.lineEndings = "lf"; unix.encoding = "utf8"; unix.delimiter = "comma"
            return [
                ToolPreset("Tidy", detail: "Spaces, empty and repeated rows, garbled text", Options()),
                ToolPreset("Fix text only", detail: "Encoding and spaces, every row kept", light),
                ToolPreset("Tidy and fix dates", detail: "Dates as 2024-03-31", dates),
                ToolPreset("For code", detail: "Commas, UTF-8, LF line endings", unix),
            ]
        }
    }

    public static let extensions: Set<String> = ["csv", "tsv", "txt"]

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "clean-up-csv", name: "Clean Up CSV",
                       summary: "Trim spaces, remove empty and repeated rows, and fix garbled text, delimiters and line endings.",
                       categories: [.files], accepts: [.other],
                       keywords: ["csv", "tsv", "clean", "tidy", "duplicates", "dedupe", "blank rows", "whitespace", "encoding",
                                  "utf-8", "mojibake", "garbled", "line endings", "delimiter", "semicolon", "dates", "excel"],
                       pickerRank: 70)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let ext = input.pathExtension.lowercased()
        guard Self.extensions.contains(ext) else {
            throw ToolFailure("Clean Up CSV takes .csv and .tsv files, and “\(input.lastPathComponent)” isn't one.",
                              suggestion: "For an Excel file, use Convert Spreadsheets to make a CSV first.")
        }
        var cleanup = CSVCleanup.Options()
        cleanup.trimSpaces = o.trimSpaces
        cleanup.removeEmptyRows = o.removeEmptyRows
        cleanup.removeDuplicates = o.removeDuplicates
        cleanup.removeEmptyColumns = o.removeEmptyColumns
        cleanup.fixMojibake = o.fixEncoding
        switch o.dates.lowercased() {
        case "keep": cleanup.isoDates = false
        case "iso": cleanup.isoDates = true
        default: throw ToolFailure("“\(o.dates)” isn't a date setting.", suggestion: "Use keep or iso.")
        }
        guard let order = CSVCleanup.DateOrder(rawValue: o.dateOrder) else {
            throw ToolFailure("“\(o.dateOrder)” isn't a date order.", suggestion: "Use auto, dayFirst or monthFirst.")
        }
        cleanup.dateOrder = order
        let lineEnding: String
        switch o.lineEndings.lowercased() {
        case "crlf": lineEnding = "\r\n"
        case "lf": lineEnding = "\n"
        default: throw ToolFailure("“\(o.lineEndings)” isn't a line ending.", suggestion: "Use crlf or lf.")
        }
        let bom: Bool
        switch o.encoding.lowercased() {
        case "utf8": bom = false
        case "utf8bom": bom = true
        default: throw ToolFailure("“\(o.encoding)” isn't an encoding this tool saves.", suggestion: "Use utf8 or utf8bom.")
        }

        let original = try DataTools.read(input)
        let table = try DataTools.readTable(input, delimiter: ext == "tsv" ? "\t" : nil)
        let delimiter: Character
        if o.delimiter.lowercased() == "keep" {
            delimiter = table.delimiter
        } else if let d = try DataTools.delimiter(o.delimiter, allowAuto: false) {
            delimiter = d
        } else {
            delimiter = table.delimiter
        }
        job.progress(0.3)
        try Task.checkCancellation()
        var rows = table.rows
        guard !rows.isEmpty else { throw ToolSkip("This file is empty.") }
        let report = CSVCleanup.clean(&rows, header: o.headerRow, options: cleanup)
        job.progress(0.8)

        var text = CSV.format(rows, delimiter: delimiter, lineEnding: lineEnding)
        if bom { text = "\u{FEFF}" + text }
        let data = Data(text.utf8)
        if data == original {
            throw ToolSkip("This file is already clean.")
        }
        let outExt = delimiter == "\t" ? "tsv" : "csv"
        let out = job.output(for: input, suffix: "-clean", ext: outExt)
        try DataTools.write(data, to: out)

        var notes: [String] = []
        if report.repairedText > 0 { notes.append("Repaired garbled text in \(DataTools.count(report.repairedText, "cell")).") }
        if report.trimmed > 0 { notes.append("Trimmed spaces in \(DataTools.count(report.trimmed, "cell")).") }
        if report.emptyRows > 0 { notes.append("Removed \(DataTools.count(report.emptyRows, "empty row")).") }
        if report.duplicates > 0 { notes.append("Removed \(DataTools.count(report.duplicates, "repeated row")).") }
        if report.emptyColumns > 0 { notes.append("Removed \(DataTools.count(report.emptyColumns, "empty column")).") }
        if report.evenedRows > 0 { notes.append("Padded \(DataTools.count(report.evenedRows, "short row")) to the full width.") }
        if !report.dateColumns.isEmpty {
            notes.append("Dates written as year-month-day in: \(report.dateColumns.prefix(5).joined(separator: ", ")).")
        }
        if !report.unclearDateColumns.isEmpty {
            notes.append("Left alone because day and month could be either way round: \(report.unclearDateColumns.prefix(5).joined(separator: ", ")). Choose the date order to convert them.")
        }
        let was = CSVCleanup.encodingName(original)
        let now = bom ? "UTF-8 with BOM" : "UTF-8"
        if was != now { notes.append("Saved as \(now) (was \(was)).") }
        if notes.isEmpty { notes.append("Saved with tidy quoting and line endings.") }
        job.progress(1)
        return ToolProduct(file: out, notes: notes, detail: "\(DataTools.count(rows.count, "row")) · \(now)")
    }
}
