import Foundation
import FitCore
import SQLite3

/// Open SQLite Database: looks inside a .db / .sqlite file and exports its tables to Excel, CSV
/// or JSON, with a report of its tables, columns, keys and indexes. Uses the SQLite library that
/// is part of macOS, opened read-only (the file is never changed, not even its journal).
public struct OpenSQLiteTool: FileTool {
    public struct Options: ToolOptions {
        /// "xlsx", "csv", "json" or "schema" (the report only).
        public var format: String = "xlsx"
        /// Table names separated by commas; empty exports every table.
        public var tables: String = ""
        public var includeViews: Bool = false
        /// Also save the report of tables and columns as a text file.
        public var schemaReport: Bool = true

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var csv = Options(); csv.format = "csv"
            var json = Options(); json.format = "json"
            var schema = Options(); schema.format = "schema"
            return [
                ToolPreset("Excel workbook", detail: "One sheet per table", Options()),
                ToolPreset("CSV files", detail: "One file per table, in a folder", csv),
                ToolPreset("JSON", detail: "Every table in one file", json),
                ToolPreset("Tables and columns only", detail: "Just the report", schema),
            ]
        }
    }

    public static let extensions: Set<String> = ["sqlite", "sqlite3", "db", "db3", "s3db", "sl3", "sqlitedb", "gpkg", "mbtiles"]

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "open-sqlite", name: "Open SQLite Database",
                       summary: "Look inside a SQLite database (.db, .sqlite) and export its tables to Excel, CSV or JSON.",
                       categories: [.files], accepts: [.other],
                       keywords: ["sqlite viewer", "sqlite", "db", "database", "sqlite3", "export", "tables", "sqlite to csv",
                                  "sqlite to excel", "schema"],
                       pickerRank: 60, maxParallel: 2)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let format = o.format.lowercased()
        guard ["xlsx", "csv", "json", "schema"].contains(format) else {
            throw ToolFailure("“\(o.format)” isn't a format Open SQLite Database can save.", suggestion: "Use xlsx, csv, json or schema.")
        }
        let head: Data
        do {
            let handle = try FileHandle(forReadingFrom: input)
            defer { try? handle.close() }
            head = handle.readData(ofLength: 16)
        } catch {
            throw ToolFailure.unreadable(input)
        }
        guard DatabaseReport.isSQLite(head) else {
            throw ToolFailure("“\(input.lastPathComponent)” isn't a SQLite database.",
                              suggestion: "Open SQLite Database reads SQLite 3 files (.db, .sqlite). Encrypted databases can't be opened.")
        }

        let db = try SQLiteFile(input, scratch: job.workDirectory)
        defer { db.close() }
        job.progress(0.05)

        // What's in it.
        var all = try db.objects()
        if !o.includeViews { all = all.filter { !$0.isView } }
        let chosen = DatabaseReport.chosenTables(o.tables)
        if !chosen.isEmpty {
            let missing = chosen.filter { name in !all.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame } }
            if !missing.isEmpty {
                throw ToolFailure("This database has no table called “\(missing[0])”.",
                                  suggestion: "Its tables are: \(all.map(\.name).joined(separator: ", ")).")
            }
            all = all.filter { t in chosen.contains { $0.caseInsensitiveCompare(t.name) == .orderedSame } }
        }
        guard !all.isEmpty else { throw ToolSkip("“\(input.lastPathComponent)” has no tables.") }

        var tables: [DatabaseReport.Table] = []
        for (name, isView) in all.map({ ($0.name, $0.isView) }) {
            tables.append(db.describe(name, isView: isView))
        }
        let report = DatabaseReport.text(fileName: input.lastPathComponent, tables: tables)
        let base = input.deletingPathExtension().lastPathComponent
        var files: [ProducedFile] = []
        var notes: [String] = []
        job.progress(0.15)

        func writeReport(to url: URL) throws {
            do { try Data(report.utf8).write(to: url) } catch {
                throw ToolFailure("Couldn't save the report.", suggestion: "Check your disk has free space.")
            }
        }

        let step = 0.8 / Double(tables.count)
        var blobColumns = 0
        var skipped: [String] = []
        switch format {
        case "schema":
            let out = job.output(named: "schema.txt")
            try writeReport(to: out)
            files.append(ProducedFile(url: out, preferredName: "\(base) tables.txt"))
        case "csv":
            let folder = job.workDirectory.appendingPathComponent("tables", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let names = MailFiles.uniqueNames(tables.map { DatabaseReport.fileName(forTable: $0.name) + ".csv" })
            for (i, t) in tables.enumerated() {
                try Task.checkCancellation()
                do {
                    blobColumns += try db.exportCSV(t.name, to: folder.appendingPathComponent(names[i]))
                } catch let f as ToolFailure {
                    skipped.append("\(t.name) (\(f.message))")
                }
                job.progress(0.15 + step * Double(i + 1))
            }
            if o.schemaReport { try writeReport(to: folder.appendingPathComponent("tables and columns.txt")) }
            files.append(ProducedFile(url: folder, preferredName: "\(base) tables"))
        case "json":
            var members: [DataMember] = []
            for (i, t) in tables.enumerated() {
                try Task.checkCancellation()
                do {
                    members.append(DataMember(t.name, try db.jsonRows(t.name)))
                } catch let f as ToolFailure {
                    skipped.append("\(t.name) (\(f.message))")
                }
                job.progress(0.15 + step * Double(i + 1))
            }
            let out = job.output(named: "tables.json")
            try DataTools.write(Data(JSONText.format(.object(members)).utf8), to: out)
            files.append(ProducedFile(url: out, preferredName: "\(base).json"))
        default:
            var sheets: [XLSXWorkbook.Sheet] = []
            for (i, t) in tables.enumerated() {
                try Task.checkCancellation()
                do {
                    let rows = try db.rows(t.name)
                    blobColumns += rows.blobs
                    sheets.append(XLSXWorkbook.Sheet(name: t.name, rows: rows.rows))
                } catch let f as ToolFailure {
                    skipped.append("\(t.name) (\(f.message))")
                }
                job.progress(0.15 + step * Double(i + 1))
            }
            guard !sheets.isEmpty else { break }
            let out = job.output(named: "tables.xlsx")
            try DataTools.write(try XLSXWorkbook.write(sheets), to: out)
            files.append(ProducedFile(url: out, preferredName: "\(base).xlsx"))
        }
        if format != "csv" && format != "schema" && o.schemaReport {
            let out = job.output(named: "schema.txt")
            try writeReport(to: out)
            files.append(ProducedFile(url: out, preferredName: "\(base) tables.txt"))
        }
        guard !files.isEmpty, skipped.count < tables.count || format == "schema" else {
            throw ToolFailure("Couldn't read any of the tables in “\(input.lastPathComponent)”.",
                              suggestion: skipped.first.map { "The first one said: \($0)." } ?? "The database may be damaged.")
        }

        let rows = tables.compactMap(\.rows).reduce(0, +)
        if format == "schema" {
            notes.append("\(DataTools.count(tables.count, "table")) listed with their columns.")
        } else {
            notes.append("Exported \(DataTools.count(tables.count - skipped.count, "table")) (\(DataTools.count(rows, "row"))).")
        }
        if !skipped.isEmpty { notes.append("Couldn't read: \(skipped.joined(separator: "; ")).") }
        if blobColumns > 0 { notes.append("Binary values (pictures, files) are written as hex, like X'89504E47'; very large ones are only described.") }
        if db.usedCopy { notes.append("The database had unsaved changes in a -wal file; they were read from a copy, and the original wasn't touched.") }
        return ToolProduct(files: files, notes: notes, text: report, detail: "SQLite \(String(cString: sqlite3_libversion())) · read-only")
    }
}

/// A database opened read-only with libsqlite3.
final class SQLiteFile {
    private var handle: OpaquePointer?
    let name: String
    private(set) var usedCopy = false

    init(_ url: URL, scratch: URL) throws {
        name = url.lastPathComponent
        let fm = FileManager.default
        let wal = URL(fileURLWithPath: url.path + "-wal")
        var db: OpaquePointer?
        let result: Int32
        if fm.fileExists(atPath: wal.path), (try? wal.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) ?? 0 > 0 {
            // Changes not yet written into the main file: read them from a private copy, so the
            // original and its -wal file stay exactly as they are.
            let folder = scratch.appendingPathComponent("db-copy", isDirectory: true)
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let copy = folder.appendingPathComponent("database.db")
            do {
                try fm.copyItem(at: url, to: copy)
                try fm.copyItem(at: wal, to: URL(fileURLWithPath: copy.path + "-wal"))
            } catch {
                throw ToolFailure("Couldn't make a working copy of “\(url.lastPathComponent)”.", suggestion: "Check your disk has free space.")
            }
            usedCopy = true
            result = sqlite3_open_v2(copy.path, &db, SQLITE_OPEN_READWRITE, nil)
        } else {
            let uri = url.absoluteString + "?mode=ro&immutable=1"
            result = sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil)
        }
        guard result == SQLITE_OK, let db else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "error \(result)"
            if let db { sqlite3_close_v2(db) }
            throw ToolFailure("Couldn't open “\(url.lastPathComponent)”: \(message).", suggestion: "The database may be damaged or locked by another app.")
        }
        handle = db
        // A damaged file fails here rather than half-way through an export.
        do {
            _ = try query("SELECT count(*) FROM sqlite_master") { _ in }
        } catch {
            close()
            throw ToolFailure("“\(url.lastPathComponent)” is damaged or encrypted, so its tables can't be read.",
                              suggestion: "Open it in the app that made it and export from there.")
        }
    }

    func close() {
        if let h = handle { sqlite3_close_v2(h) }
        handle = nil
    }

    deinit { close() }

    struct Statement {
        let pointer: OpaquePointer
        var columnCount: Int { Int(sqlite3_column_count(pointer)) }

        func name(_ i: Int) -> String { sqlite3_column_name(pointer, Int32(i)).map { String(cString: $0) } ?? "column \(i + 1)" }
        func type(_ i: Int) -> Int32 { sqlite3_column_type(pointer, Int32(i)) }
        func int(_ i: Int) -> Int64 { sqlite3_column_int64(pointer, Int32(i)) }
        func double(_ i: Int) -> Double { sqlite3_column_double(pointer, Int32(i)) }

        func text(_ i: Int) -> String {
            guard let p = sqlite3_column_text(pointer, Int32(i)) else { return "" }
            let n = Int(sqlite3_column_bytes(pointer, Int32(i)))
            return String(decoding: UnsafeBufferPointer(start: p, count: n), as: UTF8.self)
        }

        func blob(_ i: Int) -> [UInt8] {
            let n = Int(sqlite3_column_bytes(pointer, Int32(i)))
            guard n > 0, let p = sqlite3_column_blob(pointer, Int32(i)) else { return [] }
            return Array(UnsafeRawBufferPointer(start: p, count: n))
        }

        /// The value as text for CSV and Excel; binary as hex.
        func display(_ i: Int) -> (text: String, isBlob: Bool) {
            switch type(i) {
            case SQLITE_NULL: return ("", false)
            case SQLITE_INTEGER: return (String(int(i)), false)
            case SQLITE_FLOAT:
                let d = double(i)
                return (d.isFinite && d == d.rounded() && abs(d) < 1e15 ? String(Int64(d)) + ".0" : String(d), false)
            case SQLITE_BLOB: return (DatabaseReport.blobText(blob(i)), true)
            default: return (text(i), false)
            }
        }

        func json(_ i: Int) -> DataNode {
            switch type(i) {
            case SQLITE_NULL: return .null
            case SQLITE_INTEGER: return .number(String(int(i)))
            case SQLITE_FLOAT:
                let d = double(i)
                return d.isFinite ? .number(String(d)) : .string(String(d))
            case SQLITE_BLOB: return .string(Data(blob(i)).base64EncodedString())
            default: return .string(text(i))
            }
        }
    }

    /// Runs a query, calling `row` for each result row. Returns the column names.
    @discardableResult
    func query(_ sql: String, row: (Statement) throws -> Void) throws -> [String] {
        guard let db = handle else { throw ToolFailure("The database is closed.") }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw ToolFailure(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        let statement = Statement(pointer: stmt)
        let names = (0..<statement.columnCount).map(statement.name)
        var count = 0
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw ToolFailure(String(cString: sqlite3_errmsg(db))) }
            try row(statement)
            count += 1
            if count % 2000 == 0 { try Task.checkCancellation() }
        }
        return names
    }

    /// Tables and views, by name.
    func objects() throws -> [(name: String, isView: Bool)] {
        var out: [(String, Bool)] = []
        try query("SELECT name, type FROM sqlite_master WHERE type IN ('table', 'view') AND name NOT LIKE 'sqlite_%' ORDER BY name COLLATE NOCASE") { s in
            out.append((s.text(0), s.text(1) == "view"))
        }
        return out.map { (name: $0.0, isView: $0.1) }
    }

    func describe(_ table: String, isView: Bool) -> DatabaseReport.Table {
        let q = DatabaseReport.quoted(table)
        var columns: [DatabaseReport.Column] = []
        _ = try? query("PRAGMA table_info(\(q))") { s in
            columns.append(DatabaseReport.Column(name: s.text(1), type: s.text(2), notNull: s.int(3) != 0, primaryKey: s.int(5) != 0,
                                                 defaultValue: s.type(4) == SQLITE_NULL ? nil : s.text(4)))
        }
        var keys: [DatabaseReport.ForeignKey] = []
        var indexes: [String] = []
        var rows: Int?
        if !isView {
            _ = try? query("PRAGMA foreign_key_list(\(q))") { s in
                keys.append(DatabaseReport.ForeignKey(from: s.text(3), table: s.text(2), to: s.text(4)))
            }
            _ = try? query("PRAGMA index_list(\(q))") { s in
                let name = s.text(1)
                if !name.hasPrefix("sqlite_autoindex") { indexes.append(name) }
            }
            _ = try? query("SELECT count(*) FROM \(q)") { s in rows = Int(s.int(0)) }
        }
        return DatabaseReport.Table(name: table, isView: isView, columns: columns, rows: rows, foreignKeys: keys, indexes: indexes)
    }

    /// A table as rows of text, header first. `blobs` counts binary values.
    func rows(_ table: String) throws -> (rows: [[String]], blobs: Int) {
        var rows: [[String]] = []
        var blobs = 0
        let names = try query("SELECT * FROM \(DatabaseReport.quoted(table))") { s in
            var row: [String] = []
            row.reserveCapacity(s.columnCount)
            for i in 0..<s.columnCount {
                let v = s.display(i)
                if v.isBlob { blobs += 1 }
                row.append(v.text)
            }
            rows.append(row)
        }
        return ([names] + rows, blobs)
    }

    /// A table as a list of objects (column → value).
    func jsonRows(_ table: String) throws -> DataNode {
        var items: [DataNode] = []
        var names: [String] = []
        try query("SELECT * FROM \(DatabaseReport.quoted(table))") { s in
            if names.isEmpty { names = (0..<s.columnCount).map(s.name) }
            items.append(.object((0..<s.columnCount).map { DataMember(names[$0], s.json($0)) }))
        }
        return .array(items)
    }

    /// Writes a table as CSV (UTF-8 with a byte order mark, so Excel shows accents), row by row.
    /// Returns how many binary values were written as hex.
    func exportCSV(_ table: String, to url: URL) throws -> Int {
        guard FileManager.default.createFile(atPath: url.path, contents: Data([0xEF, 0xBB, 0xBF])),
              let out = try? FileHandle(forWritingTo: url) else {
            throw ToolFailure("Couldn't write “\(url.lastPathComponent)”.", suggestion: "Check your disk has free space.")
        }
        defer { try? out.close() }
        _ = out.seekToEndOfFile()
        var buffer = ""
        var blobs = 0
        var wroteHeader = false
        func flush() {
            out.write(Data(buffer.utf8))
            buffer = ""
        }
        let names = try query("SELECT * FROM \(DatabaseReport.quoted(table))") { s in
            if !wroteHeader {
                buffer += CSV.format([(0..<s.columnCount).map(s.name)])
                wroteHeader = true
            }
            var row: [String] = []
            for i in 0..<s.columnCount {
                let v = s.display(i)
                if v.isBlob { blobs += 1 }
                row.append(v.text)
            }
            buffer += CSV.format([row])
            if buffer.utf8.count > 1_000_000 { flush() }
        }
        if !wroteHeader { buffer += CSV.format([names]) }
        flush()
        return blobs
    }
}
