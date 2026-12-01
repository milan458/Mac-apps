import Foundation
import FitCore

/// Merge CSV Files: combines CSV and TSV files into one, lining columns up by header name.
/// Every column from every file is kept (blank where a file lacks it), with one header row,
/// and optionally a column naming each row's source file. Parsing and matching live in
/// `CSV` / `CSVMerge` (FitCore): quoted fields, line breaks in quotes, byte order marks and
/// comma, semicolon or tab delimiters (detected per file).
public struct MergeCSVTool: FileTool {
    public struct Options: ToolOptions {
        /// "loose" (ignore case, spaces and punctuation) or "exact".
        public var matchHeaders: String = "loose"
        public var addSourceColumn: Bool = false
        public var sourceColumnName: String = "Source file"
        /// Delimiter of the input files: "auto", "comma", "semicolon" or "tab".
        public var delimiter: String = "auto"
        /// Delimiter of the merged file: "comma", "semicolon" or "tab" (saved as .tsv).
        public var outputDelimiter: String = "comma"
        public var outputName: String = "Merged"

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var source = Options(); source.addSourceColumn = true
            var tsv = Options(); tsv.outputDelimiter = "tab"
            var europe = Options(); europe.outputDelimiter = "semicolon"
            return [
                ToolPreset("Spreadsheet", detail: "One CSV, columns matched by name", Options()),
                ToolPreset("With file names", detail: "Adds a Source file column", source),
                ToolPreset("Semicolons", detail: "For Excel set to European number formats", europe),
                ToolPreset("Tab separated", detail: "A .tsv file", tsv),
            ]
        }
    }

    public static let extensions: Set<String> = ["csv", "tsv"]

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "merge-csv", name: "Merge CSV Files",
                       summary: "Combine CSV files into one, lining up columns by their headers.",
                       categories: [.files], accepts: [.other], mode: .combine,
                       keywords: ["csv", "tsv", "combine", "join", "append", "spreadsheet", "excel", "stack", "concatenate"],
                       pickerRank: 70)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        if let bad = job.inputs.first(where: { !Self.extensions.contains($0.pathExtension.lowercased()) }) {
            throw ToolFailure("Merge CSV Files only takes .csv and .tsv files, and “\(bad.lastPathComponent)” isn't one.",
                              suggestion: "Remove it, or save it from your spreadsheet app as CSV first.")
        }
        guard job.inputs.count >= 2 else {
            throw ToolSkip("Add at least two CSV files to merge.")
        }
        let forced: Character?
        switch o.delimiter.lowercased() {
        case "auto": forced = nil
        case "comma": forced = ","
        case "semicolon": forced = ";"
        case "tab": forced = "\t"
        default: throw ToolFailure("“\(o.delimiter)” isn't a delimiter.", suggestion: "Use auto, comma, semicolon or tab.")
        }
        let outDelimiter: Character
        switch o.outputDelimiter.lowercased() {
        case "comma": outDelimiter = ","
        case "semicolon": outDelimiter = ";"
        case "tab": outDelimiter = "\t"
        default: throw ToolFailure("“\(o.outputDelimiter)” isn't a delimiter.", suggestion: "Use comma, semicolon or tab.")
        }

        var sources: [CSVMerge.Source] = []
        var keepBOM = false
        var notes: [String] = []
        var empty: [String] = []
        for (i, url) in job.inputs.enumerated() {
            try Task.checkCancellation()
            let data: Data
            do { data = try Data(contentsOf: url) } catch { throw ToolFailure.unreadable(url) }
            guard let decoded = CSV.decode(data) else {
                throw ToolFailure("Couldn't read “\(url.lastPathComponent)” as text.", suggestion: "Save it as CSV (UTF-8) and try again.")
            }
            if i == 0 { keepBOM = decoded.hadBOM }
            let fallback: Character = url.pathExtension.lowercased() == "tsv" ? "\t" : ","
            let delimiter = forced ?? CSV.detectDelimiter(decoded.text, fallback: fallback)
            let table = CSV.parse(decoded.text, delimiter: delimiter)
            if table.header.isEmpty {
                empty.append(url.lastPathComponent)
                continue
            }
            sources.append(CSVMerge.Source(name: url.lastPathComponent, table: table))
            job.progress(0.7 * Double(i + 1) / Double(job.inputs.count))
        }
        guard sources.count >= 2 || (sources.count == 1 && o.addSourceColumn) else {
            throw ToolSkip(sources.isEmpty ? "All of these files are empty." : "Only one of these files has anything in it, so there's nothing to merge.")
        }

        let merged = CSVMerge.merge(sources, looseHeaders: o.matchHeaders.lowercased() != "exact",
                                    addSourceColumn: o.addSourceColumn, sourceColumnName: o.sourceColumnName)
        var text = CSV.format([merged.header] + merged.rows, delimiter: outDelimiter)
        if keepBOM { text = "\u{FEFF}" + text }
        let typed = o.outputName.trimmingCharacters(in: .whitespaces)
        var name = typed.isEmpty ? "Merged" : OutputNaming.sanitize(typed)
        let ext = outDelimiter == "\t" ? "tsv" : "csv"
        if name.lowercased().hasSuffix(".\(ext)") { name = String(name.dropLast(ext.count + 1)) }
        let out = job.output(named: "\(name).\(ext)")
        do { try Data(text.utf8).write(to: out) } catch {
            throw ToolFailure("Couldn't write the merged file.", suggestion: "Check your disk has free space.")
        }

        let columns = merged.header.count
        notes.append("Merged \(sources.count) files: \(merged.rows.count) row\(merged.rows.count == 1 ? "" : "s"), \(columns) column\(columns == 1 ? "" : "s").")
        if !merged.missing.isEmpty {
            let shown = merged.missing.prefix(4).map { "\($0.column) (missing in \($0.files))" }.joined(separator: ", ")
            notes.append("Left blank where a file lacks the column: \(shown)\(merged.missing.count > 4 ? " and \(merged.missing.count - 4) more" : "").")
        }
        for file in merged.unmatchedFiles {
            notes.append("“\(file)” shares no column names with the files before it; check it has a header row.")
        }
        if !empty.isEmpty { notes.append("Skipped empty: \(empty.joined(separator: ", ")).") }
        job.progress(1)
        return ToolProduct(file: out, notes: notes, detail: o.matchHeaders.lowercased() == "exact" ? "Columns matched by exact name" : "Columns matched by name")
    }
}
