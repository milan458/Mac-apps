import Foundation

/// Reads and writes CSV and TSV the way spreadsheets do: quoted fields, doubled quotes, line
/// breaks inside quotes, CRLF or LF line ends, a byte order mark, and comma, semicolon or tab
/// delimiters (detected when not given). Plain Foundation, so it is tested on Linux too.
public enum CSV {
    public struct Table: Sendable, Equatable {
        public var header: [String]
        public var rows: [[String]]
        public var delimiter: Character

        public init(header: [String], rows: [[String]], delimiter: Character = ",") {
            self.header = header
            self.rows = rows
            self.delimiter = delimiter
        }
    }

    /// The delimiters detection chooses between.
    public static let delimiters: [Character] = [",", ";", "\t"]

    /// Text from a file's bytes: UTF-8 (byte order mark removed), UTF-16 with a byte order mark,
    /// else Windows Latin 1, which is what Excel on Windows writes. `hadBOM` lets a merge keep it.
    /// Nil only for UTF-16 that doesn't decode.
    public static func decode(_ data: Data) -> (text: String, hadBOM: Bool)? {
        let bytes = [UInt8](data.prefix(3))
        if bytes.count >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF {
            return String(data: data.dropFirst(3), encoding: .utf8).map { ($0, true) }
        }
        if bytes.count >= 2 && ((bytes[0] == 0xFF && bytes[1] == 0xFE) || (bytes[0] == 0xFE && bytes[1] == 0xFF)) {
            guard var text = String(data: data, encoding: .utf16) else { return nil }
            if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
            return (text, true)
        }
        if let text = String(data: data, encoding: .utf8) { return (text, false) }
        return (windowsLatin1(data), false)
    }

    /// Windows Latin 1 (CP1252) by hand, so it decodes the same on every platform: Latin 1, plus
    /// curly quotes, dashes, € and friends in 0x80…0x9F.
    static func windowsLatin1(_ data: Data) -> String {
        let high: [UInt32] = [
            0x20AC, 0x81, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x8D, 0x017D, 0x8F,
            0x90, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x9D, 0x017E, 0x0178,
        ]
        var out = ""
        out.unicodeScalars.reserveCapacity(data.count)
        for b in data {
            let value = (0x80...0x9F).contains(b) ? high[Int(b) - 0x80] : UInt32(b)
            if let scalar = Unicode.Scalar(value) { out.unicodeScalars.append(scalar) }
        }
        return out
    }

    /// Picks the delimiter that splits the first lines most consistently: the one that appears
    /// the same (non-zero) number of times on every sampled line, preferring more columns.
    /// Falls back to the one most common in the header line, then `fallback`.
    public static func detectDelimiter(_ text: String, fallback: Character = ",") -> Character {
        let lines = sampleLines(text, limit: 10)
        guard let first = lines.first else { return fallback }
        var best: (Character, Int)?
        for d in delimiters {
            let counts = lines.map { count(of: d, inLine: $0) }
            guard counts[0] > 0, counts.allSatisfy({ $0 == counts[0] }) else { continue }
            if best == nil || counts[0] > best!.1 { best = (d, counts[0]) }
        }
        if let best { return best.0 }
        let headerCounts = delimiters.map { ($0, count(of: $0, inLine: first)) }
        if let top = headerCounts.max(by: { $0.1 < $1.1 }), top.1 > 0 { return top.0 }
        return fallback
    }

    /// Parses text into a header row and data rows. Blank lines are skipped.
    public static func parse(_ text: String, delimiter: Character? = nil) -> Table {
        let delim = delimiter ?? detectDelimiter(text)
        let all = records(text, delimiter: delim)
        guard let header = all.first else { return Table(header: [], rows: [], delimiter: delim) }
        return Table(header: header, rows: Array(all.dropFirst()), delimiter: delim)
    }

    /// Every record (row) in the text, header included.
    public static func records(_ text: String, delimiter: Character) -> [[String]] {
        let bytes = Array(text.utf8)
        let delim = delimiter.asciiValue ?? UInt8(ascii: ",")
        let quote = UInt8(ascii: "\""), cr = UInt8(ascii: "\r"), lf = UInt8(ascii: "\n")
        var rows: [[String]] = []
        var row: [String] = []
        var field: [UInt8] = []
        var inQuotes = false
        var quotedField = false
        var i = 0
        let n = bytes.count

        func endField() {
            row.append(String(decoding: field, as: UTF8.self))
            field.removeAll(keepingCapacity: true)
            quotedField = false
        }
        func endRow() {
            endField()
            // A line with nothing on it is a blank line, not a row with one empty value.
            if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
            row.removeAll(keepingCapacity: true)
        }

        while i < n {
            let b = bytes[i]
            if inQuotes {
                if b == quote {
                    if i + 1 < n && bytes[i + 1] == quote {
                        field.append(quote)
                        i += 2
                        continue
                    }
                    inQuotes = false
                } else {
                    field.append(b)
                }
                i += 1
                continue
            }
            switch b {
            case quote where field.isEmpty && !quotedField:
                inQuotes = true
                quotedField = true
            case delim:
                endField()
            case cr:
                endRow()
                if i + 1 < n && bytes[i + 1] == lf { i += 1 }
            case lf:
                endRow()
            default:
                field.append(b)
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty || quotedField { endRow() }
        return rows
    }

    /// Writes rows as CSV text. Fields are quoted only when they need it (they contain the
    /// delimiter, a quote, a line break, or start or end with a space).
    public static func format(_ rows: [[String]], delimiter: Character = ",", lineEnding: String = "\r\n") -> String {
        var out = ""
        for row in rows {
            out += row.map { escape($0, delimiter: delimiter) }.joined(separator: String(delimiter))
            out += lineEnding
        }
        return out
    }

    public static func escape(_ field: String, delimiter: Character) -> String {
        // Bytes, not Characters: "\r\n" is one Character, which wouldn't match "\n" or "\r".
        let d = delimiter.asciiValue ?? UInt8(ascii: ",")
        let special: Set<UInt8> = [d, UInt8(ascii: "\""), UInt8(ascii: "\n"), UInt8(ascii: "\r")]
        let needsQuotes = field.utf8.contains(where: { special.contains($0) }) || field.hasPrefix(" ") || field.hasSuffix(" ")
        guard needsQuotes else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    // MARK: Helpers

    /// The first few logical lines (a quoted line break doesn't end a line).
    static func sampleLines(_ text: String, limit: Int) -> [String] {
        var lines: [String] = []
        var current = ""
        var inQuotes = false
        for ch in text {
            if ch == "\"" { inQuotes.toggle() }
            if !inQuotes && (ch == "\n" || ch == "\r\n" || ch == "\r") {
                if !current.isEmpty { lines.append(current) }
                current = ""
                if lines.count >= limit { break }
                continue
            }
            current.append(ch)
        }
        if !current.isEmpty && lines.count < limit { lines.append(current) }
        return lines
    }

    /// How often `d` appears outside quotes in one line.
    static func count(of d: Character, inLine line: String) -> Int {
        var inQuotes = false
        var n = 0
        for ch in line {
            if ch == "\"" { inQuotes.toggle() } else if ch == d && !inQuotes { n += 1 }
        }
        return n
    }
}

/// Merge CSV Files: stacks tables, lining columns up by header name. The result has every
/// column from every file (in the order first seen), one header row, and blanks where a file
/// lacks a column.
public enum CSVMerge {
    public struct Source: Sendable {
        public let name: String
        public let table: CSV.Table
        public init(name: String, table: CSV.Table) {
            self.name = name
            self.table = table
        }
    }

    public struct Result: Sendable, Equatable {
        public let header: [String]
        public let rows: [[String]]
        /// Columns some files lacked, with how many files lacked each.
        public let missing: [(column: String, files: Int)]
        /// Files whose header shares no column with the files before them (maybe no header row).
        public let unmatchedFiles: [String]

        public static func == (a: Result, b: Result) -> Bool {
            a.header == b.header && a.rows == b.rows && a.unmatchedFiles == b.unmatchedFiles
                && a.missing.map { $0.column } == b.missing.map { $0.column } && a.missing.map { $0.files } == b.missing.map { $0.files }
        }
    }

    /// The name used to match a header. Loose matching ignores case, spaces and punctuation, so
    /// "First Name", "first_name" and "FirstName" line up.
    public static func key(_ header: String, loose: Bool) -> String {
        var h = header.replacingOccurrences(of: "\u{FEFF}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard loose else { return h }
        h = h.lowercased()
        var squeezed = ""
        squeezed.unicodeScalars.append(contentsOf: h.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
        return squeezed.isEmpty ? h : squeezed
    }

    public static func merge(_ sources: [Source], looseHeaders: Bool = true,
                             addSourceColumn: Bool = false, sourceColumnName: String = "Source file") -> Result {
        var titles: [String] = []
        var index: [String: Int] = [:]
        var fileColumns: [[Int]] = []
        var unmatched: [String] = []

        for source in sources {
            let width = max(source.table.header.count, source.table.rows.map(\.count).max() ?? 0)
            var seen: [String: Int] = [:]
            var map: [Int] = []
            var overlaps = false
            for i in 0..<width {
                let raw = i < source.table.header.count ? source.table.header[i] : ""
                var title = raw.replacingOccurrences(of: "\u{FEFF}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
                if title.isEmpty { title = "Column \(i + 1)" }
                var k = key(title, loose: looseHeaders)
                let nth = (seen[k] ?? 0) + 1
                seen[k] = nth
                if nth > 1 {
                    k += "#\(nth)"
                    title += " \(nth)"
                }
                if let existing = index[k] {
                    map.append(existing)
                    overlaps = true
                } else {
                    index[k] = titles.count
                    map.append(titles.count)
                    titles.append(title)
                }
            }
            if !overlaps && !fileColumns.isEmpty && width > 0 { unmatched.append(source.name) }
            fileColumns.append(map)
        }

        var rows: [[String]] = []
        for (source, map) in zip(sources, fileColumns) {
            for record in source.table.rows {
                var out = [String](repeating: "", count: titles.count)
                for (i, value) in record.enumerated() where i < map.count { out[map[i]] = value }
                if addSourceColumn { out.insert(source.name, at: 0) }
                rows.append(out)
            }
        }

        var missing: [(column: String, files: Int)] = []
        for (col, title) in titles.enumerated() {
            let lacking = fileColumns.filter { !$0.contains(col) }.count
            if lacking > 0 { missing.append((column: title, files: lacking)) }
        }

        var header = titles
        if addSourceColumn {
            var name = sourceColumnName.trimmingCharacters(in: .whitespaces)
            if name.isEmpty { name = "Source file" }
            let taken = Set(titles.map { key($0, loose: true) })
            var unique = name
            var n = 2
            while taken.contains(key(unique, loose: true)) {
                unique = "\(name) \(n)"
                n += 1
            }
            header.insert(unique, at: 0)
        }
        return Result(header: header, rows: rows, missing: missing, unmatchedFiles: unmatched)
    }
}
