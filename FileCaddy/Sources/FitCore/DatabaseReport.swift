import Foundation

/// Open SQLite Database: recognising a SQLite file, and the plain-text schema report (tables,
/// columns, keys, indexes and row counts). Reading the database is libsqlite3's job (FitTools).
public enum DatabaseReport {
    /// Every SQLite 3 database starts with these 16 bytes.
    public static let header: [UInt8] = Array("SQLite format 3\0".utf8)

    public static func isSQLite(_ prefix: Data) -> Bool {
        prefix.count >= 16 && Array(prefix.prefix(16)) == header
    }

    public struct Column: Sendable, Equatable {
        public var name: String
        public var type: String
        public var notNull: Bool
        public var primaryKey: Bool
        public var defaultValue: String?

        public init(name: String, type: String, notNull: Bool = false, primaryKey: Bool = false, defaultValue: String? = nil) {
            self.name = name
            self.type = type
            self.notNull = notNull
            self.primaryKey = primaryKey
            self.defaultValue = defaultValue
        }
    }

    public struct ForeignKey: Sendable, Equatable {
        public var from: String
        public var table: String
        public var to: String

        public init(from: String, table: String, to: String) {
            self.from = from
            self.table = table
            self.to = to
        }
    }

    public struct Table: Sendable, Equatable {
        public var name: String
        public var isView: Bool
        public var columns: [Column]
        public var rows: Int?
        public var foreignKeys: [ForeignKey]
        public var indexes: [String]

        public init(name: String, isView: Bool = false, columns: [Column], rows: Int?, foreignKeys: [ForeignKey] = [], indexes: [String] = []) {
            self.name = name
            self.isView = isView
            self.columns = columns
            self.rows = rows
            self.foreignKeys = foreignKeys
            self.indexes = indexes
        }
    }

    /// The report as plain text.
    public static func text(fileName: String, tables: [Table]) -> String {
        var lines: [String] = []
        let real = tables.filter { !$0.isView }
        let views = tables.filter(\.isView)
        var summary = "\(fileName): \(count(real.count, "table"))"
        if !views.isEmpty { summary += ", \(count(views.count, "view"))" }
        lines.append(summary)
        lines.append(String(repeating: "=", count: min(72, summary.count)))
        for t in tables {
            lines.append("")
            var title = t.isView ? "View \(t.name)" : "Table \(t.name)"
            if let rows = t.rows { title += " (\(count(rows, "row")))" }
            lines.append(title)
            let width = min(30, t.columns.map(\.name.count).max() ?? 0)
            for c in t.columns {
                var parts: [String] = []
                if !c.type.isEmpty { parts.append(c.type.uppercased()) }
                if c.primaryKey { parts.append("primary key") }
                if c.notNull && !c.primaryKey { parts.append("not null") }
                if let d = c.defaultValue { parts.append("default \(d)") }
                let pad = String(repeating: " ", count: max(1, width - c.name.count + 2))
                lines.append("  \(c.name)\(pad)\(parts.joined(separator: ", "))")
            }
            for fk in t.foreignKeys {
                lines.append("  → \(fk.from) refers to \(fk.table).\(fk.to)")
            }
            if !t.indexes.isEmpty {
                lines.append("  Indexes: \(t.indexes.joined(separator: ", "))")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func count(_ n: Int, _ word: String) -> String {
        var digits = String(n)
        var grouped = ""
        while digits.count > 3 {
            grouped = "," + digits.suffix(3) + grouped
            digits = String(digits.dropLast(3))
        }
        return "\(digits + grouped) \(word)\(n == 1 ? "" : "s")"
    }

    /// A value as CSV and Excel show it: binary data as hex (X'…'), or a note when it's large.
    public static func blobText(_ bytes: [UInt8], limit: Int = 16_384) -> String {
        guard bytes.count <= limit else { return "[binary data, \(ByteSize.format(Int64(bytes.count)))]" }
        let digits = Array("0123456789ABCDEF")
        var s = "X'"
        s.reserveCapacity(bytes.count * 2 + 3)
        for b in bytes {
            s.append(digits[Int(b >> 4)])
            s.append(digits[Int(b & 0xF)])
        }
        return s + "'"
    }

    /// A table name as a file name ("Orders/2024" → "Orders-2024").
    public static func fileName(forTable name: String) -> String {
        OutputNaming.sanitize(name.replacingOccurrences(of: "\\", with: "-"))
    }

    /// "orders, customers" → ["orders", "customers"]; empty means every table.
    public static func chosenTables(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// A name quoted for SQL ("my ""table""").
    public static func quoted(_ identifier: String) -> String {
        "\"" + identifier.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
