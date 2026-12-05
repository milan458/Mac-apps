import Foundation

/// A parsed data file (JSON, YAML, XML, property list or CSV) as an ordered tree, so converting
/// keeps keys in the order they were written and numbers exactly as written ("1.50" stays 1.50).
public enum DataNode: Equatable, Sendable {
    case null
    case bool(Bool)
    /// A number as JSON text, e.g. "-12", "3.25", "1e-7".
    case number(String)
    case string(String)
    case array([DataNode])
    case object([DataMember])

    /// The text a spreadsheet cell shows for a scalar ("" for null).
    public var cellText: String {
        switch self {
        case .null: return ""
        case .bool(let b): return b ? "true" : "false"
        case .number(let n): return n
        case .string(let s): return s
        case .array, .object: return JSONText.format(self, indent: nil)
        }
    }

    public var isScalar: Bool {
        switch self {
        case .array, .object: return false
        default: return true
        }
    }

    /// Makes a JSON number from other notations ("+5", ".5", "0x1F", "007"); nil for NaN or infinity.
    public static func jsonNumber(_ text: String) -> String? {
        var s = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "_", with: "")
        if s.hasPrefix("+") { s.removeFirst() }
        if JSONText.isNumber(s) { return s }
        let negative = s.hasPrefix("-")
        let body = negative ? String(s.dropFirst()) : s
        let lower = body.lowercased()
        if lower.hasPrefix("0x"), let v = Int(lower.dropFirst(2), radix: 16) { return (negative ? "-" : "") + String(v) }
        if lower.hasPrefix("0o"), let v = Int(lower.dropFirst(2), radix: 8) { return (negative ? "-" : "") + String(v) }
        if !body.isEmpty, body.allSatisfy({ $0.isASCII && $0.isNumber }) {
            if let v = Int(body) { return (negative ? "-" : "") + String(v) }
        }
        guard let d = Double(s), d.isFinite else { return nil }
        let out = "\(d)"
        return JSONText.isNumber(out) ? out : nil
    }
}

public struct DataMember: Equatable, Sendable {
    public var key: String
    public var value: DataNode
    public init(_ key: String, _ value: DataNode) {
        self.key = key
        self.value = value
    }
}

/// A problem in a data file, with where it is (line and column count from 1; 0 when unknown).
public struct DataFormatError: Error, Equatable, Sendable, CustomStringConvertible {
    public let message: String
    public let line: Int
    public let column: Int

    public init(_ message: String, line: Int = 0, column: Int = 0) {
        self.message = message
        self.line = line
        self.column = column
    }

    public var location: String {
        if line > 0 && column > 0 { return "Line \(line), column \(column)" }
        if line > 0 { return "Line \(line)" }
        return ""
    }

    public var description: String { location.isEmpty ? message : "\(location): \(message)" }
}

// MARK: - JSON

public enum JSONText {
    public struct Parsed: Sendable {
        public let node: DataNode
        /// Keys that appear more than once in the same object (each listed once).
        public let duplicateKeys: [String]
    }

    public static func parse(_ text: String) throws -> DataNode {
        try parseReport(Array(text.utf8)).node
    }

    /// Parses JSON from a file's bytes (UTF-8, with or without a byte order mark, or UTF-16).
    public static func parse(_ data: Data) throws -> DataNode {
        try parseReport(data).node
    }

    public static func parseReport(_ data: Data) throws -> Parsed {
        try parseReport(utf8Bytes(data))
    }

    public static func parseReport(_ bytes: [UInt8]) throws -> Parsed {
        var p = JSONParser(bytes)
        let node = try p.document()
        return Parsed(node: node, duplicateKeys: p.duplicates)
    }

    /// A file's bytes as UTF-8, without a byte order mark.
    static func utf8Bytes(_ data: Data) -> [UInt8] {
        let b = [UInt8](data.prefix(3))
        if b.count >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF { return [UInt8](data.dropFirst(3)) }
        if b.count >= 2 && ((b[0] == 0xFF && b[1] == 0xFE) || (b[0] == 0xFE && b[1] == 0xFF)),
           var text = String(data: data, encoding: .utf16) {
            if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
            return Array(text.utf8)
        }
        return [UInt8](data)
    }

    /// `indent` nil writes everything on one line with no spaces (minified).
    public static func format(_ node: DataNode, indent: String? = "  ", sortKeys: Bool = false) -> String {
        var out = ""
        write(node, into: &out, indent: indent, level: 0, sortKeys: sortKeys)
        if indent != nil { out += "\n" }
        return out
    }

    private static func write(_ node: DataNode, into out: inout String, indent: String?, level: Int, sortKeys: Bool) {
        switch node {
        case .null: out += "null"
        case .bool(let b): out += b ? "true" : "false"
        case .number(let n): out += n
        case .string(let s): out += quote(s)
        case .array(let items):
            if items.isEmpty { out += "[]"; return }
            out += "["
            for (k, item) in items.enumerated() {
                if k > 0 { out += "," }
                if let indent { out += "\n" + String(repeating: indent, count: level + 1) }
                write(item, into: &out, indent: indent, level: level + 1, sortKeys: sortKeys)
            }
            if let indent { out += "\n" + String(repeating: indent, count: level) }
            out += "]"
        case .object(let members):
            if members.isEmpty { out += "{}"; return }
            let list = sortKeys ? members.sorted { $0.key < $1.key } : members
            out += "{"
            for (k, m) in list.enumerated() {
                if k > 0 { out += "," }
                if let indent { out += "\n" + String(repeating: indent, count: level + 1) }
                out += quote(m.key)
                out += indent == nil ? ":" : ": "
                write(m.value, into: &out, indent: indent, level: level + 1, sortKeys: sortKeys)
            }
            if let indent { out += "\n" + String(repeating: indent, count: level) }
            out += "}"
        }
    }

    /// A JSON string literal (also a valid YAML double-quoted scalar).
    public static func quote(_ s: String) -> String {
        var out = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            default:
                if u.value < 0x20 || u.value == 0x7F {
                    out += String(format: "\\u%04x", u.value)
                } else {
                    out.unicodeScalars.append(u)
                }
            }
        }
        return out + "\""
    }

    /// Whether `s` is a number exactly as JSON writes them.
    public static func isNumber(_ s: String) -> Bool {
        let b = Array(s.utf8)
        var i = 0
        let n = b.count
        func digit(_ k: Int) -> Bool { k < n && b[k] >= 48 && b[k] <= 57 }
        if i < n && b[i] == UInt8(ascii: "-") { i += 1 }
        guard digit(i) else { return false }
        if b[i] == UInt8(ascii: "0") { i += 1 } else { while digit(i) { i += 1 } }
        if i < n && b[i] == UInt8(ascii: ".") {
            i += 1
            guard digit(i) else { return false }
            while digit(i) { i += 1 }
        }
        if i < n && (b[i] == UInt8(ascii: "e") || b[i] == UInt8(ascii: "E")) {
            i += 1
            if i < n && (b[i] == UInt8(ascii: "+") || b[i] == UInt8(ascii: "-")) { i += 1 }
            guard digit(i) else { return false }
            while digit(i) { i += 1 }
        }
        return i == n
    }
}

/// A strict JSON parser that keeps key order and says where a mistake is, in plain words.
struct JSONParser {
    private let b: [UInt8]
    private var i = 0
    private var depth = 0
    private(set) var duplicates: [String] = []

    init(_ bytes: [UInt8]) {
        b = bytes
    }

    private static let quote = UInt8(ascii: "\""), backslash = UInt8(ascii: "\\")

    mutating func document() throws -> DataNode {
        skipSpace()
        guard i < b.count else { throw DataFormatError("The file is empty, so there's no JSON to read.") }
        let value = try parseValue()
        skipSpace()
        if i < b.count {
            throw fail("There's more text after the end of the JSON. If each line is its own JSON record (JSON Lines), split it into separate files, or wrap the records in [ ] with commas between them.")
        }
        return value
    }

    // MARK: Errors

    private func position(_ at: Int) -> (line: Int, column: Int) {
        var line = 1, column = 1
        var k = 0
        let end = min(at, b.count)
        while k < end {
            let c = b[k]
            if c == 0x0A {
                line += 1
                column = 1
            } else if c & 0xC0 != 0x80 {
                column += 1
            }
            k += 1
        }
        return (line, column)
    }

    private func fail(_ message: String, at: Int? = nil) -> DataFormatError {
        let p = position(at ?? i)
        return DataFormatError(message, line: p.line, column: p.column)
    }

    private func shown(_ at: Int) -> String {
        guard at < b.count else { return "the end of the file" }
        var end = at + 1
        while end < b.count && b[end] & 0xC0 == 0x80 { end += 1 }
        return "“" + String(decoding: b[at..<end], as: UTF8.self) + "”"
    }

    // MARK: Values

    private mutating func skipSpace() {
        while i < b.count {
            let c = b[i]
            if c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 { i += 1 } else { break }
        }
    }

    private mutating func parseValue() throws -> DataNode {
        guard i < b.count else { throw fail("The JSON ends too early. Something is missing at the end, such as a closing } or ].") }
        let c = b[i]
        switch c {
        case UInt8(ascii: "{"): return try parseObject()
        case UInt8(ascii: "["): return try parseArray()
        case Self.quote: return .string(try parseString())
        case UInt8(ascii: "-"), UInt8(ascii: "0")...UInt8(ascii: "9"): return .number(try parseNumber())
        case UInt8(ascii: "t"), UInt8(ascii: "f"), UInt8(ascii: "n"), UInt8(ascii: "T"), UInt8(ascii: "F"), UInt8(ascii: "N"),
             UInt8(ascii: "u"), UInt8(ascii: "I"):
            return try parseWord()
        case UInt8(ascii: "'"):
            throw fail("Text must be in double quotes (\"like this\"), not single quotes.")
        case UInt8(ascii: "/"):
            throw fail("JSON can't contain comments. Remove the // or /* */ comment.")
        case UInt8(ascii: "+"), UInt8(ascii: "."):
            throw fail("Numbers in JSON can't start with \(shown(i)). Write them like 0.5 or 12.")
        case UInt8(ascii: "}"), UInt8(ascii: "]"):
            throw fail("Expected a value here but found \(shown(i)). Is there an extra comma just before it?")
        default:
            throw fail("Expected a value but found \(shown(i)). Text needs double quotes around it.")
        }
    }

    private mutating func parseWord() throws -> DataNode {
        let start = i
        while i < b.count, (b[i] >= 65 && b[i] <= 90) || (b[i] >= 97 && b[i] <= 122) { i += 1 }
        let word = String(decoding: b[start..<i], as: UTF8.self)
        switch word {
        case "true": return .bool(true)
        case "false": return .bool(false)
        case "null": return .null
        case "True", "TRUE", "False", "FALSE", "Null", "NULL", "None":
            throw fail("JSON writes true, false and null in lower case, so “\(word)” isn't allowed.", at: start)
        case "NaN", "Infinity", "undefined":
            throw fail("“\(word)” isn't allowed in JSON. Use null or a number instead.", at: start)
        default:
            throw fail("Expected a value but found “\(word)”. Text needs double quotes around it.", at: start)
        }
    }

    private mutating func enter() throws {
        depth += 1
        if depth > 512 { throw fail("The JSON is nested more than 512 levels deep, which FileCaddy doesn't read.") }
    }

    private mutating func parseObject() throws -> DataNode {
        try enter()
        defer { depth -= 1 }
        let open = i
        i += 1
        var members: [DataMember] = []
        var seen = Set<String>()
        skipSpace()
        if i < b.count && b[i] == UInt8(ascii: "}") {
            i += 1
            return .object([])
        }
        while true {
            skipSpace()
            guard i < b.count else { throw fail("This object is never closed: a } is missing for the { at \(where_(open)).") }
            if b[i] == UInt8(ascii: "}") {
                throw fail("Remove the comma before this }. JSON doesn't allow a comma after the last item.")
            }
            guard b[i] == Self.quote else {
                if b[i] == UInt8(ascii: "'") { throw fail("Keys must be in double quotes (\"name\"), not single quotes.") }
                throw fail("Expected a key in double quotes but found \(shown(i)).")
            }
            let key = try parseString()
            if !seen.insert(key).inserted, !duplicates.contains(key) { duplicates.append(key) }
            skipSpace()
            guard i < b.count, b[i] == UInt8(ascii: ":") else {
                throw fail("Expected a colon (:) after the key “\(key)” but found \(shown(i)).")
            }
            i += 1
            skipSpace()
            let value = try parseValue()
            members.append(DataMember(key, value))
            skipSpace()
            guard i < b.count else { throw fail("This object is never closed: a } is missing for the { at \(where_(open)).") }
            if b[i] == UInt8(ascii: ",") {
                i += 1
                continue
            }
            if b[i] == UInt8(ascii: "}") {
                i += 1
                return .object(members)
            }
            if b[i] == Self.quote {
                throw fail("A comma is missing before this key.")
            }
            throw fail("Expected a comma or } after the value of “\(key)” but found \(shown(i)).")
        }
    }

    private mutating func parseArray() throws -> DataNode {
        try enter()
        defer { depth -= 1 }
        let open = i
        i += 1
        var items: [DataNode] = []
        skipSpace()
        if i < b.count && b[i] == UInt8(ascii: "]") {
            i += 1
            return .array([])
        }
        while true {
            skipSpace()
            guard i < b.count else { throw fail("This list is never closed: a ] is missing for the [ at \(where_(open)).") }
            if b[i] == UInt8(ascii: "]") {
                throw fail("Remove the comma before this ]. JSON doesn't allow a comma after the last item.")
            }
            items.append(try parseValue())
            skipSpace()
            guard i < b.count else { throw fail("This list is never closed: a ] is missing for the [ at \(where_(open)).") }
            if b[i] == UInt8(ascii: ",") {
                i += 1
                continue
            }
            if b[i] == UInt8(ascii: "]") {
                i += 1
                return .array(items)
            }
            if b[i] == UInt8(ascii: "}") {
                throw fail("Found } where the list opened at \(where_(open)) needs a ].")
            }
            throw fail("A comma is missing between these items, or a ] to close the list.")
        }
    }

    private func where_(_ at: Int) -> String {
        let p = position(at)
        return "line \(p.line), column \(p.column)"
    }

    private mutating func parseString() throws -> String {
        let open = i
        i += 1
        var out: [UInt8] = []
        var runStart = i
        while true {
            guard i < b.count else {
                throw fail("This text never ends: the closing \" is missing.", at: open)
            }
            let c = b[i]
            if c == Self.quote {
                out += b[runStart..<i]
                i += 1
                return String(decoding: out, as: UTF8.self)
            }
            if c == Self.backslash {
                out += b[runStart..<i]
                i += 1
                guard i < b.count else { throw fail("This text never ends: the closing \" is missing.", at: open) }
                let e = b[i]
                switch e {
                case Self.quote: out.append(Self.quote)
                case Self.backslash: out.append(Self.backslash)
                case UInt8(ascii: "/"): out.append(UInt8(ascii: "/"))
                case UInt8(ascii: "b"): out.append(0x08)
                case UInt8(ascii: "f"): out.append(0x0C)
                case UInt8(ascii: "n"): out.append(0x0A)
                case UInt8(ascii: "r"): out.append(0x0D)
                case UInt8(ascii: "t"): out.append(0x09)
                case UInt8(ascii: "u"):
                    var value = try hex4(at: i + 1)
                    i += 4
                    if (0xD800...0xDBFF).contains(value), i + 6 < b.count, b[i + 1] == Self.backslash, b[i + 2] == UInt8(ascii: "u"),
                       let low = try? hex4(at: i + 3), (0xDC00...0xDFFF).contains(low) {
                        value = 0x10000 + ((value - 0xD800) << 10) + (low - 0xDC00)
                        i += 6
                    }
                    let scalar = Unicode.Scalar(value) ?? "\u{FFFD}"
                    out += Array(String(Character(scalar)).utf8)
                default:
                    throw fail("“\\\(String(decoding: [e], as: UTF8.self))” isn't a valid escape. A backslash in text must be written as \\\\.", at: i - 1)
                }
                i += 1
                runStart = i
                continue
            }
            if c < 0x20 {
                throw fail(c == 0x0A || c == 0x0D
                           ? "This text runs onto the next line. Close it with \" or write the line break as \\n."
                           : "Tabs and other control characters inside text must be escaped (a tab is \\t).")
            }
            i += 1
        }
    }

    private func hex4(at k: Int) throws -> UInt32 {
        guard k + 4 <= b.count else { throw fail("\\u must be followed by four hex digits.", at: k - 2) }
        var v: UInt32 = 0
        for j in k..<(k + 4) {
            let c = b[j]
            let d: UInt32
            switch c {
            case 48...57: d = UInt32(c - 48)
            case 65...70: d = UInt32(c - 55)
            case 97...102: d = UInt32(c - 87)
            default: throw fail("\\u must be followed by four hex digits.", at: k - 2)
            }
            v = v * 16 + d
        }
        return v
    }

    private mutating func parseNumber() throws -> String {
        let start = i
        func digit() -> Bool { i < b.count && b[i] >= 48 && b[i] <= 57 }
        if b[i] == UInt8(ascii: "-") { i += 1 }
        guard digit() else { throw fail("A number is expected after the minus sign.") }
        if b[i] == UInt8(ascii: "0") {
            i += 1
            if digit() { throw fail("Numbers in JSON can't start with 0 (like 007). Put them in quotes to keep the zeros.", at: start) }
        } else {
            while digit() { i += 1 }
        }
        if i < b.count && b[i] == UInt8(ascii: ".") {
            i += 1
            guard digit() else { throw fail("A digit is expected after the decimal point.") }
            while digit() { i += 1 }
        }
        if i < b.count && (b[i] == UInt8(ascii: "e") || b[i] == UInt8(ascii: "E")) {
            i += 1
            if i < b.count && (b[i] == UInt8(ascii: "+") || b[i] == UInt8(ascii: "-")) { i += 1 }
            guard digit() else { throw fail("A digit is expected in the exponent.") }
            while digit() { i += 1 }
        }
        return String(decoding: b[start..<i], as: UTF8.self)
    }
}
