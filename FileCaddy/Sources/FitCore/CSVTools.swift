import Foundation

// Split CSV, Clean Up CSV and Open Large CSV: the parts that don't need Apple frameworks.

/// Finds CSV records in raw bytes without decoding the whole file: a record ends at a line
/// break outside quotes, and a quote only opens at the start of a field (as in `CSV.records`),
/// so a stray inch mark can't swallow the rest of the file. Blank lines are skipped.
public enum CSVScan {
    static let quote = UInt8(ascii: "\""), cr = UInt8(ascii: "\r"), lf = UInt8(ascii: "\n")

    /// The next record at or after `from`: its bytes (without the line ending) and where the one
    /// after it starts. Nil at the end.
    @inline(__always)
    public static func next(_ b: UnsafeRawBufferPointer, from: Int, delimiter: UInt8) -> (range: Range<Int>, next: Int)? {
        let n = b.count
        var i = from
        while i < n && (b[i] == lf || b[i] == cr) { i += 1 }
        guard i < n else { return nil }
        let start = i
        var inQuotes = false
        var fieldStart = true
        while i < n {
            let c = b[i]
            if inQuotes {
                if c == quote {
                    if i + 1 < n && b[i + 1] == quote {
                        i += 2
                        continue
                    }
                    inQuotes = false
                }
                i += 1
                continue
            }
            if c == lf || c == cr {
                var after = i + 1
                if c == cr && after < n && b[after] == lf { after += 1 }
                return (start..<i, after)
            }
            if c == quote && fieldStart {
                inQuotes = true
                fieldStart = false
            } else {
                fieldStart = c == delimiter
            }
            i += 1
        }
        return (start..<n, n)
    }

    /// The fields of one record, decoded as UTF-8 or Windows Latin 1.
    public static func fields(_ b: UnsafeRawBufferPointer, _ range: Range<Int>, delimiter: UInt8, latin1: Bool) -> [String] {
        var out: [String] = []
        var field: [UInt8] = []
        var inQuotes = false
        var quoted = false
        var i = range.lowerBound
        let end = range.upperBound
        func finish() {
            out.append(latin1 ? CSV.windowsLatin1(Data(field)) : String(decoding: field, as: UTF8.self))
            field.removeAll(keepingCapacity: true)
            quoted = false
        }
        while i < end {
            let c = b[i]
            if inQuotes {
                if c == quote {
                    if i + 1 < end && b[i + 1] == quote {
                        field.append(quote)
                        i += 2
                        continue
                    }
                    inQuotes = false
                } else {
                    field.append(c)
                }
            } else if c == quote && field.isEmpty && !quoted {
                inQuotes = true
                quoted = true
            } else if c == delimiter {
                finish()
            } else if c != cr {
                field.append(c)
            }
            i += 1
        }
        finish()
        return out
    }

    /// How a file's bytes are stored, for reading them as records.
    public struct Layout: Sendable, Equatable {
        /// Bytes to skip at the start (a UTF-8 byte order mark).
        public var start: Int
        public var latin1: Bool
        public var delimiter: UInt8
        /// "\r\n" when the first record ends with one, else "\n".
        public var lineEnding: String
    }

    /// Looks at the start of the file: byte order mark, UTF-8 or Windows Latin 1, the delimiter
    /// (detected unless given) and the line ending. Nil for UTF-16, which needs converting first.
    public static func layout(_ b: UnsafeRawBufferPointer, delimiter forced: Character? = nil, fallback: Character = ",") -> Layout? {
        if b.count >= 2 && ((b[0] == 0xFF && b[1] == 0xFE) || (b[0] == 0xFE && b[1] == 0xFF)) { return nil }
        let start = b.count >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF ? 3 : 0
        var sampleEnd = min(b.count, start + 256 * 1024)
        if sampleEnd < b.count {
            // Don't cut a character in half.
            while sampleEnd > start && b[sampleEnd - 1] & 0xC0 == 0x80 { sampleEnd -= 1 }
            if sampleEnd > start && b[sampleEnd - 1] >= 0xC0 { sampleEnd -= 1 }
        }
        let sample = Data(b[start..<sampleEnd])
        let utf8 = String(data: sample, encoding: .utf8)
        let text = utf8 ?? CSV.windowsLatin1(sample)
        let d = forced ?? CSV.detectDelimiter(text, fallback: fallback)
        let delimiter = d.asciiValue ?? UInt8(ascii: ",")
        var ending = "\n"
        if let first = next(b, from: start, delimiter: delimiter), first.range.upperBound < b.count, b[first.range.upperBound] == cr {
            ending = "\r\n"
        }
        return Layout(start: start, latin1: utf8 == nil, delimiter: delimiter, lineEnding: ending)
    }
}

// MARK: - Split CSV

public enum CSVSplit {
    public enum Mode: Sendable, Equatable {
        /// This many data rows per file.
        case rows(Int)
        /// This many files, as even as possible.
        case parts(Int)
        /// One file per value in a column (by header name or 1-based number).
        case column(String)
        /// Files up to this many bytes.
        case size(Int)
    }

    public struct Result: Sendable {
        public var files: [URL]
        public var dataRows: Int
        /// Rows that alone were bigger than the size limit, each in its own file.
        public var oversizeRows: Int
    }

    /// Splits the file at `input` into `directory`, named "<base>-1.<ext>", "<base>-2.<ext>" (or
    /// "<base>-<value>.<ext>" by column). The header row is repeated in every file when `header`
    /// is on. Records are copied byte for byte, so quoting and encoding stay as they were.
    public static func split(_ input: URL, into directory: URL, base: String, ext: String, mode: Mode, header: Bool,
                             delimiter: Character? = nil, progress: (Double) -> Void = { _ in },
                             cancelled: () -> Bool = { false }) throws -> Result {
        var data: Data
        do { data = try Data(contentsOf: input, options: .alwaysMapped) } catch { throw ToolFailure.unreadable(input) }
        if data.count >= 2 && ((data[data.startIndex] == 0xFF && data[data.startIndex + 1] == 0xFE) || (data[data.startIndex] == 0xFE && data[data.startIndex + 1] == 0xFF)) {
            guard let decoded = CSV.decode(data) else { throw ToolFailure("Couldn't read “\(input.lastPathComponent)” as text.", suggestion: "Save it as CSV (UTF-8) and try again.") }
            data = Data([0xEF, 0xBB, 0xBF]) + Data(decoded.text.utf8)
        }
        let fallback: Character = ext.lowercased() == "tsv" ? "\t" : ","
        return try data.withUnsafeBytes { (b: UnsafeRawBufferPointer) -> Result in
            guard let layout = CSVScan.layout(b, delimiter: delimiter, fallback: fallback) else {
                throw ToolFailure("Couldn't read “\(input.lastPathComponent)” as text.", suggestion: "Save it as CSV (UTF-8) and try again.")
            }
            let bom: [UInt8] = layout.start == 3 ? [0xEF, 0xBB, 0xBF] : []
            let ending = Array(layout.lineEnding.utf8)

            var cursor = layout.start
            var headerBytes: [UInt8] = []
            var headerFields: [String] = []
            if header, let first = CSVScan.next(b, from: cursor, delimiter: layout.delimiter) {
                headerBytes = Array(b[first.range]) + ending
                headerFields = CSVScan.fields(b, first.range, delimiter: layout.delimiter, latin1: layout.latin1)
                cursor = first.next
            }
            let dataStart = cursor
            var total = 0
            var scan = dataStart
            while let r = CSVScan.next(b, from: scan, delimiter: layout.delimiter) {
                total += 1
                scan = r.next
                if total % 100_000 == 0 && cancelled() { throw CancellationError() }
            }
            guard total > 0 else { throw ToolSkip("There are no rows to split.") }

            var column = -1
            if case .column(let wanted) = mode {
                column = try columnIndex(wanted, header: header ? headerFields : nil)
            }

            var writers: [String: PartWriter] = [:]
            var order: [String] = []
            var usedNames = Set<String>()
            func writer(for key: String, name: String) -> PartWriter {
                if let w = writers[key] { return w }
                var fileName = "\(name).\(ext)"
                var n = 2
                while usedNames.contains(fileName.lowercased()) {
                    fileName = "\(name) \(n).\(ext)"
                    n += 1
                }
                usedNames.insert(fileName.lowercased())
                let w = PartWriter(url: directory.appendingPathComponent(fileName), prefix: bom + headerBytes)
                writers[key] = w
                order.append(key)
                return w
            }

            var oversize = 0
            var row = 0
            var partIndex = 0
            var current: PartWriter?
            let estimatedParts: Int
            switch mode {
            case .rows(let n): estimatedParts = (total + max(1, n) - 1) / max(1, n)
            case .parts(let n): estimatedParts = min(max(1, n), total)
            default: estimatedParts = 0
            }
            let digits = max(1, String(max(estimatedParts, 1)).count)
            func numbered(_ k: Int) -> String {
                let s = String(k)
                return "\(base)-" + String(repeating: "0", count: max(0, digits - s.count)) + s
            }

            scan = dataStart
            while let r = CSVScan.next(b, from: scan, delimiter: layout.delimiter) {
                scan = r.next
                let record = UnsafeRawBufferPointer(rebasing: b[r.range])
                switch mode {
                case .rows(let n):
                    if row % max(1, n) == 0 {
                        try current?.close()
                        partIndex += 1
                        current = writer(for: String(partIndex), name: numbered(partIndex))
                    }
                    try current!.append(record, ending)
                case .parts:
                    // Row i goes to part i × parts ÷ total, so the parts differ by one row at most.
                    let target = row * estimatedParts / total + 1
                    if target != partIndex {
                        try current?.close()
                        partIndex = target
                        current = writer(for: String(partIndex), name: numbered(partIndex))
                    }
                    try current!.append(record, ending)
                case .size(let limit):
                    let needed = record.count + ending.count
                    if current == nil || (current!.rows > 0 && current!.bytes + needed > limit) {
                        try current?.close()
                        partIndex += 1
                        current = writer(for: String(partIndex), name: "\(base)-\(partIndex)")
                    }
                    if current!.bytes + needed > limit { oversize += 1 }
                    try current!.append(record, ending)
                case .column:
                    let fields = CSVScan.fields(b, r.range, delimiter: layout.delimiter, latin1: layout.latin1)
                    let value = column < fields.count ? fields[column].trimmingCharacters(in: .whitespaces) : ""
                    if writers[value] == nil && writers.count >= 1000 {
                        throw ToolFailure("This column has more than 1,000 different values, which would make over 1,000 files.",
                                          suggestion: "Pick a column with fewer different values, or split by number of rows.")
                    }
                    let label = value.isEmpty ? "(blank)" : String(OutputNaming.sanitize(value).prefix(80))
                    try writer(for: value, name: "\(base)-\(label)").append(record, ending)
                }
                row += 1
                if row % 20_000 == 0 {
                    progress(Double(row) / Double(total))
                    if cancelled() { throw CancellationError() }
                }
            }
            for key in order { try writers[key]?.close() }
            var files = order.compactMap { writers[$0]?.url }
            if case .size = mode {
                // Renumber with padding now the count is known.
                let width = String(files.count).count
                if width > 1 {
                    var renamed: [URL] = []
                    for (k, url) in files.enumerated() {
                        let s = String(k + 1)
                        let target = directory.appendingPathComponent("\(base)-" + String(repeating: "0", count: width - s.count) + s + ".\(ext)")
                        if target != url { try FileManager.default.moveItem(at: url, to: target) }
                        renamed.append(target)
                    }
                    files = renamed
                }
            }
            return Result(files: files, dataRows: total, oversizeRows: oversize)
        }
    }

    /// A header name (any case, spaces ignored at the ends) or a column number from 1.
    static func columnIndex(_ wanted: String, header: [String]?) throws -> Int {
        let w = wanted.trimmingCharacters(in: .whitespaces)
        if let header {
            if let i = header.firstIndex(where: { CSVMerge.key($0, loose: false).lowercased() == w.lowercased() }) { return i }
            if let i = header.firstIndex(where: { CSVMerge.key($0, loose: true) == CSVMerge.key(w, loose: true) && !w.isEmpty }) { return i }
        }
        if let n = Int(w), n >= 1 { return n - 1 }
        if w.isEmpty {
            throw ToolFailure("Choose the column to split by.", suggestion: "Type its name from the first row, or its number (1 is the first column).")
        }
        let shown = (header ?? []).prefix(6).joined(separator: ", ")
        throw ToolFailure("There's no column called “\(w)”.",
                          suggestion: shown.isEmpty ? "Type the column's number instead (1 is the first column)." : "The columns are: \(shown)\(header!.count > 6 ? "…" : "").")
    }
}

/// One output file of a split, buffered and appended to in chunks so many can be open at once.
final class PartWriter {
    let url: URL
    private var buffer: [UInt8]
    private var created = false
    private(set) var bytes: Int
    private(set) var rows = 0

    init(url: URL, prefix: [UInt8]) {
        self.url = url
        buffer = prefix
        bytes = prefix.count
    }

    func append(_ record: UnsafeRawBufferPointer, _ ending: [UInt8]) throws {
        buffer.append(contentsOf: record)
        buffer += ending
        bytes += record.count + ending.count
        rows += 1
        if buffer.count >= 512 * 1024 { try flush() }
    }

    func flush() throws {
        guard !buffer.isEmpty || !created else { return }
        do {
            if !created {
                try Data(buffer).write(to: url)
                created = true
            } else {
                let handle = try FileHandle(forWritingTo: url)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: Data(buffer))
            }
        } catch {
            throw ToolFailure("Couldn't write “\(url.lastPathComponent)”.", suggestion: "Check your disk has free space.")
        }
        buffer.removeAll(keepingCapacity: true)
    }

    func close() throws {
        try flush()
    }
}

// MARK: - Clean Up CSV

public enum CSVCleanup {
    public enum DateOrder: String, Sendable {
        case auto, dayFirst, monthFirst
    }

    public struct Options: Sendable {
        public var trimSpaces = true
        public var removeEmptyRows = true
        public var removeDuplicates = true
        public var removeEmptyColumns = false
        /// Repairs text like “CafÃ©” that was saved in the wrong encoding.
        public var fixMojibake = true
        /// Gives every row as many cells as the widest row.
        public var evenRows = true
        /// Dates written as 12/05/2024 become 2024-05-12.
        public var isoDates = false
        public var dateOrder: DateOrder = .auto
        public init() {}
    }

    public struct Report: Sendable, Equatable {
        public var trimmed = 0
        public var emptyRows = 0
        public var duplicates = 0
        public var emptyColumns = 0
        public var repairedText = 0
        public var evenedRows = 0
        public var dateColumns: [String] = []
        /// Columns of dates where day and month can't be told apart.
        public var unclearDateColumns: [String] = []
        public init() {}
    }

    /// Cleans `rows` (header first when `header` is on) in place.
    public static func clean(_ rows: inout [[String]], header: Bool, options: Options) -> Report {
        var report = Report()
        let first = header ? 1 : 0
        for r in rows.indices {
            for c in rows[r].indices {
                var v = rows[r][c]
                if options.fixMojibake, let fixed = repairMojibake(v) {
                    v = fixed
                    report.repairedText += 1
                }
                if options.trimSpaces {
                    let t = v.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
                    if t != v { report.trimmed += 1 }
                    v = t
                }
                rows[r][c] = v
            }
        }
        if options.removeEmptyRows {
            let before = rows.count
            rows = rows.enumerated().filter { i, row in i < first || !row.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty } }.map { $0.element }
            report.emptyRows = before - rows.count
        }
        if options.removeDuplicates {
            var seen = Set<[String]>()
            let before = rows.count
            rows = rows.enumerated().filter { i, row in
                if i < first { return true }
                var key = row
                while let last = key.last, last.isEmpty { key.removeLast() }
                return seen.insert(key).inserted
            }.map { $0.element }
            report.duplicates = before - rows.count
        }
        let width = rows.map(\.count).max() ?? 0
        if options.evenRows {
            for r in rows.indices where rows[r].count < width {
                rows[r] += [String](repeating: "", count: width - rows[r].count)
                report.evenedRows += 1
            }
            if header, !rows.isEmpty {
                for c in rows[0].indices where rows[0][c].isEmpty { rows[0][c] = "Column \(c + 1)" }
            }
        }
        if options.removeEmptyColumns && width > 0 {
            let keep = (0..<width).filter { c in
                rows.dropFirst(first).contains { c < $0.count && !$0[c].isEmpty }
            }
            report.emptyColumns = width - keep.count
            if report.emptyColumns > 0 && !keep.isEmpty {
                rows = rows.map { row in keep.map { $0 < row.count ? row[$0] : "" } }
            } else {
                report.emptyColumns = 0
            }
        }
        if options.isoDates {
            let columns = rows.map(\.count).max() ?? 0
            for c in 0..<columns {
                let name = header && c < (rows.first?.count ?? 0) ? rows[0][c] : "Column \(c + 1)"
                switch convertDates(&rows, column: c, from: first, order: options.dateOrder) {
                case .converted: report.dateColumns.append(name)
                case .unclear: report.unclearDateColumns.append(name)
                case .notDates: break
                }
            }
        }
        return report
    }

    /// The encoding a file was saved in, in words.
    public static func encodingName(_ data: Data) -> String {
        let b = [UInt8](data.prefix(3))
        if b.count >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF { return "UTF-8 with BOM" }
        if b.count >= 2 && ((b[0] == 0xFF && b[1] == 0xFE) || (b[0] == 0xFE && b[1] == 0xFF)) { return "UTF-16" }
        if String(data: data, encoding: .utf8) != nil { return "UTF-8" }
        return "Windows Latin 1"
    }

    // MARK: Mojibake

    private static let cp1252Bytes: [UInt32: UInt8] = {
        let high: [UInt32] = [
            0x20AC, 0x81, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x8D, 0x017D, 0x8F,
            0x90, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x9D, 0x017E, 0x0178,
        ]
        var map: [UInt32: UInt8] = [:]
        for (i, v) in high.enumerated() { map[v] = UInt8(0x80 + i) }
        for v in UInt32(0xA0)...UInt32(0xFF) { map[v] = UInt8(v) }
        return map
    }()

    /// “CafÃ©” (UTF-8 read as Windows Latin 1) back to “Café”. Nil when the text looks fine.
    public static func repairMojibake(_ s: String) -> String? {
        guard s.unicodeScalars.contains(where: { $0.value == 0xC3 || $0.value == 0xC2 || $0.value == 0xE2 || $0.value == 0xC5 }) else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(s.utf8.count)
        for u in s.unicodeScalars {
            if u.value < 0x80 {
                bytes.append(UInt8(u.value))
            } else if let b = cp1252Bytes[u.value] {
                bytes.append(b)
            } else {
                return nil
            }
        }
        guard let fixed = String(bytes: bytes, encoding: .utf8), fixed != s,
              fixed.unicodeScalars.count < s.unicodeScalars.count else { return nil }
        return fixed
    }

    // MARK: Dates

    enum DateOutcome { case converted, unclear, notDates }

    struct DateParts {
        var first: Int, second: Int, third: Int
        var yearFirst: Bool
        var yearDigits: Int
        var time: String
    }

    static func dateParts(_ s: String) -> DateParts? {
        let trimmed = s.trimmingCharacters(in: .whitespaces)
        var datePart = Substring(trimmed)
        var time = ""
        if let space = trimmed.firstIndex(where: { $0 == " " || $0 == "T" }) {
            datePart = trimmed[..<space]
            time = String(trimmed[trimmed.index(after: space)...]).trimmingCharacters(in: .whitespaces)
            guard isTime(time) else { return nil }
        }
        guard let sep = datePart.first(where: { $0 == "/" || $0 == "-" || $0 == "." }) else { return nil }
        let parts = datePart.split(separator: sep, omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.count <= 4 && $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let a = Int(parts[0]), let b = Int(parts[1]), let c = Int(parts[2]) else { return nil }
        if parts[0].count == 4 {
            return DateParts(first: a, second: b, third: c, yearFirst: true, yearDigits: 4, time: time)
        }
        guard parts[2].count == 4 || parts[2].count == 2, parts[0].count <= 2, parts[1].count <= 2 else { return nil }
        return DateParts(first: a, second: b, third: c, yearFirst: false, yearDigits: parts[2].count, time: time)
    }

    static func isTime(_ t: String) -> Bool {
        var s = t.uppercased()
        if s.hasSuffix("AM") || s.hasSuffix("PM") { s = String(s.dropLast(2)).trimmingCharacters(in: .whitespaces) }
        if s.hasSuffix("Z") { s.removeLast() }
        let parts = s.split(separator: ":")
        guard parts.count == 2 || parts.count == 3 else { return false }
        return parts.allSatisfy { p in !p.isEmpty && p.allSatisfy { $0.isNumber || $0 == "." } }
    }

    static func daysIn(month: Int, year: Int) -> Int {
        switch month {
        case 2: return (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }

    static func convertDates(_ rows: inout [[String]], column c: Int, from first: Int, order: DateOrder) -> DateOutcome {
        var parsed: [(row: Int, parts: DateParts)] = []
        for r in first..<rows.count where c < rows[r].count {
            let v = rows[r][c]
            if v.isEmpty { continue }
            guard let p = dateParts(v) else { return .notDates }
            parsed.append((r, p))
        }
        guard !parsed.isEmpty else { return .notDates }
        let ambiguous = parsed.filter { !$0.parts.yearFirst }
        var dayFirst: Bool?
        if !ambiguous.isEmpty {
            let firstOver12 = ambiguous.contains { $0.parts.first > 12 }
            let secondOver12 = ambiguous.contains { $0.parts.second > 12 }
            if firstOver12 && secondOver12 { return .notDates }
            if firstOver12 { dayFirst = true } else if secondOver12 { dayFirst = false } else {
                switch order {
                case .dayFirst: dayFirst = true
                case .monthFirst: dayFirst = false
                case .auto: return .unclear
                }
            }
        }
        var converted: [(Int, String)] = []
        for (r, p) in parsed {
            let year: Int, month: Int, day: Int
            if p.yearFirst {
                year = p.first
                month = p.second
                day = p.third
            } else {
                year = p.yearDigits == 2 ? (p.third < 70 ? 2000 + p.third : 1900 + p.third) : p.third
                if dayFirst == true {
                    day = p.first
                    month = p.second
                } else {
                    day = p.second
                    month = p.first
                }
            }
            guard (1...12).contains(month), day >= 1, day <= daysIn(month: month, year: year) else { return .notDates }
            var text = String(format: "%04d-%02d-%02d", year, month, day)
            if !p.time.isEmpty { text += " " + p.time }
            converted.append((r, text))
        }
        var changed = false
        for (r, text) in converted where rows[r][c] != text {
            rows[r][c] = text
            changed = true
        }
        return changed ? .converted : .notDates
    }
}
