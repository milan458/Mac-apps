import FitCore
import Foundation

/// Split CSV: cuts one big CSV or TSV into smaller files, by rows per file, number of files,
/// file size or the values in one column, with the header row repeated in each. The work is
/// `CSVSplit` (FitCore), which streams the file from disk and copies each record byte for byte,
/// so quoting and encoding are kept and multi-gigabyte files are fine.
public struct SplitCSVTool: FileTool {
    public struct Options: ToolOptions {
        /// "rows", "files", "size" or "column".
        public var splitBy: String = "rows"
        public var rowsPerFile: Int = 1000
        public var fileCount: Int = 2
        public var maxSizeMB: Int = 10
        /// The header name (or number from 1) of the column to split by.
        public var column: String = ""
        /// Repeat the first row at the top of every part.
        public var keepHeader: Bool = true

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var big = Options(); big.rowsPerFile = 10_000
            var halves = Options(); halves.splitBy = "files"; halves.fileCount = 2
            var mail = Options(); mail.splitBy = "size"; mail.maxSizeMB = 10
            var column = Options(); column.splitBy = "column"
            return [
                ToolPreset("1,000 rows each", detail: "Header row in every file", Options()),
                ToolPreset("10,000 rows each", detail: "Header row in every file", big),
                ToolPreset("Two halves", detail: "Two files of equal length", halves),
                ToolPreset("Under 10 MB each", detail: "Small enough to email or upload", mail),
                ToolPreset("By column", detail: "One file per value in a column", column),
            ]
        }
    }

    public static let extensions: Set<String> = ["csv", "tsv", "txt"]

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "split-csv", name: "Split CSV",
                       summary: "Cut a big CSV into smaller files by rows, size or the values in a column, keeping the header.",
                       categories: [.files], accepts: [.other],
                       keywords: ["csv", "tsv", "split", "chunk", "break up", "too big", "excel row limit", "upload limit", "rows",
                                  "divide", "spreadsheet"],
                       pickerRank: 70)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let ext = input.pathExtension.lowercased()
        guard Self.extensions.contains(ext) else {
            throw ToolFailure("Split CSV takes .csv and .tsv files, and “\(input.lastPathComponent)” isn't one.",
                              suggestion: "Save it from your spreadsheet app as CSV first, or use Convert Spreadsheets.")
        }
        let mode: CSVSplit.Mode
        let how: String
        switch o.splitBy.lowercased() {
        case "rows":
            guard o.rowsPerFile >= 1 else { throw ToolFailure("Rows per file must be at least 1.") }
            mode = .rows(o.rowsPerFile)
            how = "\(DataTools.count(o.rowsPerFile, "row")) per file"
        case "files":
            guard o.fileCount >= 2 else { throw ToolFailure("Split into at least 2 files.") }
            mode = .parts(o.fileCount)
            how = "\(o.fileCount) equal parts"
        case "size":
            guard o.maxSizeMB >= 1 else { throw ToolFailure("The size limit must be at least 1 MB.") }
            mode = .size(o.maxSizeMB * 1_000_000)
            how = "Up to \(o.maxSizeMB) MB per file"
        case "column":
            mode = .column(o.column)
            how = "One file per value"
        default:
            throw ToolFailure("“\(o.splitBy)” isn't a way to split.", suggestion: "Use rows, files, size or column.")
        }
        let base = OutputNaming.sanitize(input.deletingPathExtension().lastPathComponent)
        let outExt = ext == "txt" ? "csv" : ext
        let progress = job.progress
        let result = try CSVSplit.split(input, into: job.workDirectory, base: base, ext: outExt, mode: mode,
                                        header: o.keepHeader,
                                        delimiter: ext == "tsv" ? "\t" : nil,
                                        progress: { progress($0 * 0.95) },
                                        cancelled: { Task.isCancelled })
        try Task.checkCancellation()
        if result.files.count == 1 {
            throw ToolSkip(o.splitBy.lowercased() == "column"
                           ? "Every row has the same value in that column, so there's nothing to split."
                           : "The file already fits in one part (\(DataTools.count(result.dataRows, "row"))).")
        }
        var notes = ["\(DataTools.count(result.dataRows, "row")) into \(DataTools.count(result.files.count, "file"))."]
        if result.oversizeRows > 0 {
            notes.append(result.oversizeRows == 1
                         ? "One row is bigger than the limit by itself, so its file is over the limit."
                         : "\(result.oversizeRows.formatted()) rows are bigger than the limit by themselves, so their files are over the limit.")
        }
        job.progress(1)
        return ToolProduct(files: result.files.map { ProducedFile(url: $0) }, notes: notes, detail: how)
    }
}
