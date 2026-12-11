import Foundation
import FitCore

/// Timestamp Converter: Unix timestamps (seconds, milliseconds, micro- and nanoseconds) to dates
/// and dates back to timestamps, in any time zone (`Timestamps` in FitCore). Text in (typed in the
/// app, or a .txt with one per line) gives a report of every format; a CSV gets a converted copy of
/// its timestamp column added next to it.
public struct TimestampConverterTool: FileTool {
    public struct Options: ToolOptions {
        /// How numbers are read: "auto" guesses from the number of digits.
        public var unit: TimestampUnit = .auto
        /// Empty for this Mac's time zone; "UTC", a name like "Europe/London", or an offset like "+05:30".
        public var timeZone: String = ""
        /// CSV: the column to convert, by name or number; empty finds the first column of timestamps.
        public var column: String = ""
        /// CSV: what the added column holds; "auto" turns numbers into dates and dates into numbers.
        public var convertTo: TimestampFormat = .auto

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var utc = Options(); utc.timeZone = "UTC"
            var dates = Options(); dates.convertTo = .iso
            var unix = Options(); unix.convertTo = .unixSeconds
            var readable = Options(); readable.convertTo = .readable
            return [
                ToolPreset("Every format", detail: "Each timestamp as Unix time, ISO 8601, RFC 2822 and in words", Options()),
                ToolPreset("UTC", detail: "Dates in UTC instead of this Mac's time zone", utc),
                ToolPreset("CSV: add ISO dates", detail: "A column of ISO 8601 dates next to the timestamps", dates),
                ToolPreset("CSV: add Unix seconds", detail: "A column of Unix time next to the dates", unix),
                ToolPreset("CSV: add readable dates", detail: "“Friday 4 December 2026, 14:30:00”", readable),
            ]
        }
    }

    /// Timestamps typed in the app are saved as small files with this extension.
    public static let typedExtension = "timestamps"
    static let textExtensions: Set<String> = ["txt", "text", "log", typedExtension]
    static let tableExtensions: Set<String> = ["csv", "tsv"]

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "timestamp-converter",
        name: "Timestamp Converter",
        summary: "Turn Unix timestamps into dates and dates into timestamps, in any time zone, or add a date column to a CSV.",
        categories: [.files],
        accepts: [.other],
        keywords: ["unix timestamp", "epoch", "timestamp", "unix time", "date", "time zone", "utc", "iso 8601", "rfc 2822",
                   "milliseconds", "epoch converter", "timestamp to date", "date to timestamp", "convert"],
        pickerRank: 85
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let name = input.lastPathComponent
        let ext = input.pathExtension.lowercased()
        guard Self.textExtensions.contains(ext) || Self.tableExtensions.contains(ext) else {
            throw ToolSkip("“\(name)” isn't text or a CSV. Timestamp Converter reads .txt files (one per line) and .csv files.")
        }
        guard let zone = Timestamps.timeZone(named: o.timeZone) else {
            throw ToolFailure("“\(o.timeZone)” isn't a time zone.",
                              suggestion: "Leave it empty for this Mac's time zone, or use UTC, a name like Europe/London, or an offset like +05:30.")
        }
        let data: Data
        do { data = try Data(contentsOf: input) } catch { throw ToolFailure.unreadable(input) }
        guard let decoded = CSV.decode(data) else {
            throw ToolFailure("“\(name)” isn't text.", suggestion: "Save it as plain text (UTF-8).")
        }
        let zoneName = o.timeZone.trimmingCharacters(in: .whitespaces).isEmpty ? "this Mac's time zone (\(zone.identifier))" : zone.identifier

        if Self.tableExtensions.contains(ext) {
            let table = CSV.parse(decoded.text, delimiter: ext == "tsv" ? "\t" : nil)
            guard !table.rows.isEmpty else { throw ToolSkip("“\(name)” has no rows under its header.") }
            let column = try Timestamps.column(in: table, spec: o.column, unit: o.unit, timeZone: zone)
            let result = Timestamps.convert(table, column: column, to: o.convertTo, unit: o.unit, timeZone: zone)
            guard result.converted > 0 else {
                throw ToolFailure("Nothing in column \(column + 1) of “\(name)” reads as a timestamp or a date.",
                                  suggestion: "Choose the column in Column, or the unit in Numbers are.")
            }
            job.progress(0.8)
            let out = job.output(for: input, suffix: "-converted", ext: ext)
            var text = CSV.format([result.table.header] + result.table.rows, delimiter: result.table.delimiter)
            if decoded.hadBOM { text = "\u{FEFF}" + text }
            do { try Data(text.utf8).write(to: out) } catch {
                throw ToolFailure("Couldn't write the converted CSV.", suggestion: "Check your disk has free space.")
            }
            var notes = ["Added “\(result.header)” after column \(column + 1): \(result.converted) value\(result.converted == 1 ? "" : "s") converted, in \(zoneName)."]
            if result.unreadable > 0 {
                notes.append("\(result.unreadable) cell\(result.unreadable == 1 ? "" : "s") didn't read as a time and \(result.unreadable == 1 ? "was" : "were") left empty.")
            }
            let sample = result.table.rows.prefix(5).compactMap { row -> String? in
                guard column + 1 < row.count, !row[column + 1].isEmpty else { return nil }
                return "\(row[column]) → \(row[column + 1])"
            }
            return ToolProduct(files: [ProducedFile(url: out)], notes: notes, text: sample.joined(separator: "\n"),
                               detail: "\(table.rows.count) rows · \(zone.identifier)")
        }

        let lines = decoded.text.components(separatedBy: .newlines)
        let report = Timestamps.report(lines, unit: o.unit, timeZone: zone)
        guard report.converted > 0 else {
            if report.unreadable.isEmpty { throw ToolSkip("“\(name)” is empty.") }
            throw ToolFailure("“\(report.unreadable[0])” isn't a timestamp or a date FileCaddy can read.",
                              suggestion: "Try 1767225600 (seconds), 1767225600000 (milliseconds) or 2026-12-04T14:30:00Z.")
        }
        let base = input.deletingPathExtension().lastPathComponent
        let out = job.scratchFile(ext: "txt")
        do { try Data((report.text + "\n").utf8).write(to: out) } catch {
            throw ToolFailure("Couldn't write the report.", suggestion: "Check your disk has free space.")
        }
        var notes = ["Converted \(report.converted) value\(report.converted == 1 ? "" : "s"), shown in \(zoneName)."]
        if !report.unreadable.isEmpty {
            notes.append("\(report.unreadable.count) line\(report.unreadable.count == 1 ? "" : "s") didn't read as a time: \(report.unreadable.prefix(3).joined(separator: ", ")).")
        }
        return ToolProduct(files: [ProducedFile(url: out, preferredName: "\(base) converted.txt")], notes: notes, text: report.text,
                           detail: zone.identifier)
    }
}
