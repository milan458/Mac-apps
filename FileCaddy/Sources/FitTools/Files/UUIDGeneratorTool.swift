import Foundation
import FitCore

/// UUID Generator: random (version 4) or time-ordered (version 7) UUIDs, as a text or CSV file,
/// in lower or upper case, with or without hyphens or braces. Like QR Code Maker it takes what's
/// typed in the app (the "Make UUIDs" button adds a small request file, so the UUIDs go to
/// Downloads), or a list: a .txt (one UUID for each line) or a .csv (a UUID column added in front).
public struct UUIDGeneratorTool: FileTool {
    public struct Options: ToolOptions {
        /// "v4" (random) or "v7" (time-ordered, sorts by when it was made).
        public var version: String = "v4"
        /// How many to make from the app's button. Lists get one for each line or row.
        public var count: Int = 10
        public var uppercase: Bool = false
        public var hyphens: Bool = true
        /// {…} around each, as Windows and the registry write GUIDs.
        public var braces: Bool = false
        /// "txt" (one per line) or "csv" (a spreadsheet with a UUID column).
        public var saveAs: String = "txt"

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var v7 = Options(); v7.version = "v7"
            var sheet = Options(); sheet.count = 100; sheet.saveAs = "csv"
            var guid = Options(); guid.uppercase = true; guid.braces = true
            var compact = Options(); compact.hyphens = false
            return [
                ToolPreset("Random UUIDs", detail: "Version 4, the usual kind", Options()),
                ToolPreset("Sortable for databases", detail: "Version 7, in time order", v7),
                ToolPreset("100 for a spreadsheet", detail: "A CSV with a UUID column", sheet),
                ToolPreset("Windows GUIDs", detail: "Upper case in braces", guid),
                ToolPreset("Compact", detail: "No hyphens", compact),
            ]
        }
    }

    static let listExtensions: Set<String> = ["txt", "text", "csv", "tsv"]

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "uuid-generator",
        name: "UUID Generator",
        summary: "Make random or time-ordered UUIDs (GUIDs) for code or a spreadsheet, as text or CSV.",
        categories: [.files],
        accepts: [.other],
        keywords: ["uuid", "guid", "uuid generator", "guid generator", "uuid v4", "uuid v7", "unique id", "random id",
                   "identifier", "generator", "make"],
        pickerRank: 85
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let ext = input.pathExtension.lowercased()
        guard let version = UUIDMaker.Version(rawValue: o.version.lowercased()) else {
            throw ToolFailure("“\(o.version)” isn't a UUID version this tool makes.", suggestion: "Use v4 (random) or v7 (time-ordered).")
        }
        let saveAs = o.saveAs.lowercased()
        guard ["txt", "csv"].contains(saveAs) else {
            throw ToolFailure("“\(o.saveAs)” isn't a format UUID Generator saves.", suggestion: "Use txt or csv.")
        }
        func styled(_ id: UUID) -> String { UUIDMaker.format(id, uppercase: o.uppercase, hyphens: o.hyphens, braces: o.braces) }
        let kind = version == .v4 ? "random (version 4)" : "time-ordered (version 7)"

        if ext == UUIDMaker.typedExtension {
            guard (1...UUIDMaker.maxCount).contains(o.count) else {
                throw ToolFailure("Choose between 1 and \(TextStats.number(UUIDMaker.maxCount)) UUIDs.")
            }
            let ids = UUIDMaker.make(o.count, version: version).map(styled)
            job.progress(0.8)
            let text: String
            if saveAs == "csv" {
                text = CSV.format([["UUID"]] + ids.map { [$0] })
            } else {
                text = ids.joined(separator: "\n") + "\n"
            }
            let name = o.count == 1 ? "UUID" : "\(o.count) UUIDs"
            let out = job.output(named: "\(name).\(saveAs)")
            try write(text, to: out)
            return ToolProduct(files: [ProducedFile(url: out)], notes: ["Made \(TextStats.number(ids.count)) \(kind) UUID\(ids.count == 1 ? "" : "s")."],
                               text: ids.count <= 1_000 ? ids.joined(separator: "\n") : nil,
                               detail: version == .v4 ? "UUID v4 · random" : "UUID v7 · time-ordered")
        }

        guard Self.listExtensions.contains(ext) else {
            throw ToolSkip("“\(input.lastPathComponent)” isn't a list. UUID Generator adds UUIDs to .txt and .csv lists, or use Make UUIDs.")
        }
        guard let data = try? Data(contentsOf: input) else { throw ToolFailure.unreadable(input) }
        guard let decoded = CSV.decode(data) else {
            throw ToolFailure("“\(input.lastPathComponent)” isn't text.", suggestion: "Save the list as plain text (UTF-8).")
        }
        var rows: [[String]]
        var header: [String]?
        if ext == "csv" || ext == "tsv" {
            let table = CSV.parse(decoded.text, delimiter: ext == "tsv" ? "\t" : nil)
            header = table.header
            rows = table.rows
        } else {
            rows = decoded.text.components(separatedBy: .newlines)
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                .map { [$0] }
        }
        guard !rows.isEmpty else { throw ToolSkip("“\(input.lastPathComponent)” has no lines to give UUIDs to.") }
        guard rows.count <= UUIDMaker.maxCount else {
            throw ToolFailure("That list has \(TextStats.number(rows.count)) rows; one run makes at most \(TextStats.number(UUIDMaker.maxCount)) UUIDs.",
                              suggestion: "Split the list with Split CSV first.")
        }
        let ids = UUIDMaker.make(rows.count, version: version).map(styled)
        job.progress(0.8)
        let text: String
        let outExt: String
        if saveAs == "csv" || header != nil {
            let head = ["UUID"] + (header ?? ["Line"])
            text = CSV.format([head] + zip(ids, rows).map { [$0] + $1 })
            outExt = "csv"
        } else {
            text = zip(ids, rows).map { "\($0)\t\($1.first ?? "")" }.joined(separator: "\n") + "\n"
            outExt = "txt"
        }
        let out = job.output(for: input, suffix: "-uuids", ext: outExt)
        try write(text, to: out)
        return ToolProduct(file: out, notes: ["Gave each of \(TextStats.number(ids.count)) rows a \(kind) UUID."],
                           detail: version == .v4 ? "UUID v4 · random" : "UUID v7 · time-ordered")
    }

    func write(_ text: String, to url: URL) throws {
        do { try Data(text.utf8).write(to: url) } catch {
            throw ToolFailure("Couldn't save “\(url.lastPathComponent)”.", suggestion: "Check there's free space on the disk.")
        }
    }
}
