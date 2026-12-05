import Foundation

/// The everyday part of YAML, read and written without a library: block mappings and lists,
/// one-line [flow] and {flow} collections, plain, 'single' and "double" quoted scalars, | and >
/// block text, comments and a leading ---. Anchors, aliases, tags and complex keys are refused
/// with a clear message rather than guessed at. Only the first document in a file is read.
public enum YAMLText {
    // MARK: Writing

    public static func format(_ node: DataNode) -> String {
        var out = ""
        switch node {
        case .array(let items) where !items.isEmpty: writeSequence(items, indent: 0, into: &out)
        case .object(let members) where !members.isEmpty: writeMapping(members, indent: 0, into: &out)
        default:
            if case .string(let s) = node, s.contains("\n") {
                out = "|" + blockText(s, indent: 2)
            } else {
                out = scalar(node) + "\n"
            }
        }
        return out
    }

    private static func writeMapping(_ members: [DataMember], indent: Int, into out: inout String) {
        let pad = String(repeating: " ", count: indent)
        for m in members {
            out += pad + key(m.key) + ":"
            writeValue(m.value, indent: indent, into: &out)
        }
    }

    /// Writes what follows "key:" or "- " (a space and a scalar, or a new line and a nested block).
    private static func writeValue(_ value: DataNode, indent: Int, into out: inout String) {
        switch value {
        case .object(let members) where !members.isEmpty:
            out += "\n"
            writeMapping(members, indent: indent + 2, into: &out)
        case .array(let items) where !items.isEmpty:
            out += "\n"
            writeSequence(items, indent: indent + 2, into: &out)
        case .string(let s) where usesBlock(s):
            out += " |" + blockText(s, indent: indent + 2)
        default:
            out += " " + scalar(value) + "\n"
        }
    }

    private static func writeSequence(_ items: [DataNode], indent: Int, into out: inout String) {
        let pad = String(repeating: " ", count: indent)
        for item in items {
            out += pad + "-"
            switch item {
            case .object(let members) where !members.isEmpty:
                out += " " + key(members[0].key) + ":"
                writeValue(members[0].value, indent: indent + 2, into: &out)
                writeMapping(Array(members.dropFirst()), indent: indent + 2, into: &out)
            case .array(let inner) where !inner.isEmpty:
                out += "\n"
                writeSequence(inner, indent: indent + 2, into: &out)
            case .string(let s) where usesBlock(s):
                out += " |" + blockText(s, indent: indent + 2)
            default:
                out += " " + scalar(item) + "\n"
            }
        }
    }

    private static func usesBlock(_ s: String) -> Bool {
        guard s.contains("\n"), let first = s.first, first != " ", first != "\t", first != "\n" else { return false }
        return !s.unicodeScalars.contains { ($0.value < 0x20 && $0 != "\n" && $0 != "\t") || $0.value == 0x7F }
    }

    /// The chomping indicator and indented lines of a | block, starting with a line break.
    private static func blockText(_ s: String, indent: Int) -> String {
        var body = s
        var trailing = 0
        while body.hasSuffix("\n") {
            body.removeLast()
            trailing += 1
        }
        let chomp = trailing == 0 ? "-" : trailing == 1 ? "" : "+"
        let pad = String(repeating: " ", count: indent)
        var out = chomp + "\n"
        for line in body.split(separator: "\n", omittingEmptySubsequences: false) {
            out += line.isEmpty ? "\n" : pad + line + "\n"
        }
        if trailing > 1 { out += String(repeating: "\n", count: trailing - 1) }
        return out
    }

    static func scalar(_ node: DataNode) -> String {
        switch node {
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .number(let n): return n
        case .string(let s): return plainIsSafe(s) ? s : JSONText.quote(s)
        case .array: return "[]"
        case .object: return "{}"
        }
    }

    static func key(_ s: String) -> String {
        plainIsSafe(s) ? s : JSONText.quote(s)
    }

    /// Whether a string can be written without quotes and still read back as the same string.
    static func plainIsSafe(_ s: String) -> Bool {
        guard let first = s.first, let last = s.last else { return false }
        if first.isWhitespace || last.isWhitespace { return false }
        if "-?:,[]{}#&*!|>'\"%@`".contains(first) { return false }
        if last == ":" { return false }
        if s.contains(": ") || s.contains(" #") || s.contains("\t") { return false }
        if s.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F || $0.value == 0xFEFF }) { return false }
        if resolvePlain(s) != .string(s) { return false }
        let lower = s.lowercased()
        if ["yes", "no", "on", "off", "y", "n"].contains(lower) { return false } // older YAML reads these as booleans
        if Double(s) != nil { return false }
        // Older YAML reads 2024-05-12 as a date rather than text.
        if s.count >= 10, s.prefix(4).allSatisfy({ $0.isASCII && $0.isNumber }), s.dropFirst(4).first == "-" { return false }
        return true
    }

    // MARK: Reading

    public static func parse(_ data: Data) throws -> DataNode {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else {
            throw DataFormatError("This YAML file isn't UTF-8 text.", line: 0)
        }
        return try parse(text)
    }

    public static func parse(_ text: String) throws -> DataNode {
        var reader = YAMLReader(text)
        return try reader.document()
    }

    /// The type a plain (unquoted) scalar has in YAML 1.2: null, true/false, a number, else text.
    static func resolvePlain(_ s: String) -> DataNode {
        switch s {
        case "", "~", "null", "Null", "NULL": return .null
        case "true", "True", "TRUE": return .bool(true)
        case "false", "False", "FALSE": return .bool(false)
        default: break
        }
        guard let first = s.unicodeScalars.first, "0123456789+-.".unicodeScalars.contains(first) else { return .string(s) }
        if isYAMLNumber(s), let n = DataNode.jsonNumber(s) { return .number(n) }
        return .string(s)
    }

    /// Integers (decimal, 0x hex, 0o octal) and decimals with an optional exponent.
    static func isYAMLNumber(_ s: String) -> Bool {
        var body = Substring(s)
        if body.hasPrefix("+") || body.hasPrefix("-") { body = body.dropFirst() }
        if body.isEmpty { return false }
        let lower = body.lowercased()
        if lower.hasPrefix("0x") { return lower.count > 2 && lower.dropFirst(2).allSatisfy { $0.isHexDigit } }
        if lower.hasPrefix("0o") { return lower.count > 2 && lower.dropFirst(2).allSatisfy { "01234567".contains($0) } }
        var sawDigit = false, sawDot = false, sawExp = false
        var previous: Character = " "
        for ch in lower {
            if ch.isASCII && ch.isNumber {
                sawDigit = true
            } else if ch == "." && !sawDot && !sawExp {
                sawDot = true
            } else if ch == "e" && sawDigit && !sawExp {
                sawExp = true
                sawDigit = false
            } else if (ch == "+" || ch == "-") && previous == "e" {
            } else {
                return false
            }
            previous = ch
        }
        return sawDigit
    }
}

// MARK: - Reader

private struct YAMLLine {
    let number: Int
    var indent: Int
    var text: String
    let raw: Int
}

private struct YAMLReader {
    private var raw: [String] = []
    private var lines: [YAMLLine] = []
    private var pos = 0

    init(_ text: String) {
        let normalised = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        raw = normalised.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if let first = raw.first, first.hasPrefix("\u{FEFF}") { raw[0] = String(first.dropFirst()) }
        var started = false
        for (index, line) in raw.enumerated() {
            let indent = line.prefix(while: { $0 == " " }).count
            var body = String(line.dropFirst(indent))
            body = Self.stripComment(body)
            while let last = body.last, last == " " || last == "\t" { body.removeLast() }
            while let first = body.first, first == "\t" { body.removeFirst() }
            if body.isEmpty { continue }
            if indent == 0 && (body == "---" || body.hasPrefix("--- ")) {
                if started { break }
                started = true
                let rest = body.dropFirst(3).trimmingCharacters(in: .whitespaces)
                if !rest.isEmpty { lines.append(YAMLLine(number: index + 1, indent: 0, text: rest, raw: index)) }
                continue
            }
            if indent == 0 && body == "..." { break }
            if indent == 0 && body.hasPrefix("%") && !started { continue }
            started = true
            lines.append(YAMLLine(number: index + 1, indent: indent, text: body, raw: index))
        }
    }

    /// Removes a # comment: one at the start, or after a space, outside quotes.
    static func stripComment(_ s: String) -> String {
        var inSingle = false, inDouble = false
        var previous: Character = " "
        var lastSignificant: Character = " "
        var index = s.startIndex
        while index < s.endIndex {
            let ch = s[index]
            if inDouble {
                if ch == "\\" {
                    index = s.index(after: index)
                    if index < s.endIndex { previous = s[index]; index = s.index(after: index) }
                    continue
                }
                if ch == "\"" { inDouble = false }
            } else if inSingle {
                if ch == "'" { inSingle = false }
            } else {
                if ch == "#" && (previous == " " || previous == "\t" || index == s.startIndex) {
                    return String(s[..<index])
                }
                let opensQuote = index == s.startIndex || ":-[{,".contains(lastSignificant)
                if ch == "\"" && opensQuote { inDouble = true }
                if ch == "'" && opensQuote { inSingle = true }
                if ch != " " && ch != "\t" { lastSignificant = ch }
            }
            previous = ch
            index = s.index(after: index)
        }
        return s
    }

    // MARK: Errors

    private func fail(_ message: String, _ line: YAMLLine? = nil) -> DataFormatError {
        var l = line
        if l == nil {
            if pos < lines.count { l = lines[pos] } else { l = lines.last }
        }
        return DataFormatError(message, line: l?.number ?? 0, column: l.map { $0.indent + 1 } ?? 0)
    }

    // MARK: Structure

    mutating func document() throws -> DataNode {
        guard !lines.isEmpty else { return .null }
        let node = try block(minIndent: 0)
        if pos < lines.count {
            throw fail("This line is indented differently from the lines before it. YAML uses the same number of spaces for items at the same level.")
        }
        return node
    }

    private static func isItem(_ text: String) -> Bool {
        text == "-" || text.hasPrefix("- ") || text.hasPrefix("-\t")
    }

    private mutating func block(minIndent: Int) throws -> DataNode {
        guard pos < lines.count, lines[pos].indent >= minIndent else { return .null }
        let line = lines[pos]
        if Self.isItem(line.text) { return try sequence(indent: line.indent) }
        if try splitKey(line.text, line) != nil { return try mapping(indent: line.indent) }
        pos += 1
        return try inlineValue(line.text, line, parentIndent: line.indent - 1)
    }

    private mutating func sequence(indent: Int) throws -> DataNode {
        var items: [DataNode] = []
        while pos < lines.count, lines[pos].indent == indent, Self.isItem(lines[pos].text) {
            let line = lines[pos]
            let afterDash = line.text.dropFirst()
            let rest = afterDash.drop(while: { $0 == " " || $0 == "\t" })
            if rest.isEmpty {
                pos += 1
                if pos < lines.count, lines[pos].indent > indent {
                    items.append(try block(minIndent: indent + 1))
                } else {
                    items.append(.null)
                }
            } else {
                // "- key: value" or "- - x": the rest is a block that starts further right.
                let offset = line.text.count - rest.count
                lines[pos] = YAMLLine(number: line.number, indent: indent + offset, text: String(rest), raw: line.raw)
                items.append(try block(minIndent: indent + offset))
            }
        }
        return .array(items)
    }

    private mutating func mapping(indent: Int) throws -> DataNode {
        var members: [DataMember] = []
        while pos < lines.count, lines[pos].indent == indent {
            let line = lines[pos]
            if Self.isItem(line.text) {
                throw fail("A list item (“- ”) can't sit at the same level as keys. Indent it under its key.", line)
            }
            guard let (key, rest) = try splitKey(line.text, line) else {
                throw fail("Expected “key: value” here.", line)
            }
            pos += 1
            let value: DataNode
            if rest.isEmpty {
                if pos < lines.count, lines[pos].indent > indent {
                    value = try block(minIndent: indent + 1)
                } else if pos < lines.count, lines[pos].indent == indent, Self.isItem(lines[pos].text) {
                    value = try sequence(indent: indent)
                } else {
                    value = .null
                }
            } else {
                value = try inlineValue(rest, line, parentIndent: indent)
            }
            members.append(DataMember(key, value))
        }
        if pos < lines.count, lines[pos].indent > indent {
            throw fail("This line is indented more than the key above it, but that key already has a value.")
        }
        return .object(members)
    }

    /// Splits "key: value" into its key and the rest. Nil when the line isn't a key.
    private func splitKey(_ text: String, _ line: YAMLLine) throws -> (String, String)? {
        guard let first = text.first else { return nil }
        if text.hasPrefix("? ") || text == "?" {
            throw fail("Complex keys (“? ”) aren't supported. Use plain keys.", line)
        }
        if first == "[" || first == "{" { return nil }
        if first == "\"" || first == "'" {
            var scanner = FlowScanner(Array(text))
            guard let key = try? scanner.quoted() else { return nil }
            scanner.skipSpaces()
            guard scanner.peek() == ":" else { return nil }
            scanner.advance()
            guard scanner.atEnd || scanner.peek() == " " || scanner.peek() == "\t" else { return nil }
            return (key, scanner.rest().trimmingCharacters(in: .whitespaces))
        }
        var index = text.startIndex
        while index < text.endIndex {
            if text[index] == ":" {
                let next = text.index(after: index)
                if next == text.endIndex || text[next] == " " || text[next] == "\t" {
                    let key = text[..<index].trimmingCharacters(in: .whitespaces)
                    if key.hasPrefix("&") || key.hasPrefix("*") || key.hasPrefix("!") {
                        throw fail("Anchors, aliases and tags (&, *, !) aren't supported. Write the value out in full.", line)
                    }
                    return (key, String(text[next...]).trimmingCharacters(in: .whitespaces))
                }
            }
            index = text.index(after: index)
        }
        return nil
    }

    // MARK: Values

    private mutating func inlineValue(_ text: String, _ line: YAMLLine, parentIndent: Int) throws -> DataNode {
        guard let first = text.first else { return .null }
        switch first {
        case "|", ">":
            return .string(try blockScalar(header: text, line: line, parentIndent: parentIndent))
        case "&", "*", "!":
            throw fail("Anchors, aliases and tags (&, *, !) aren't supported. Write the value out in full.", line)
        case "[", "{":
            var joined = text
            while !Self.balanced(joined), pos < lines.count, lines[pos].indent > parentIndent {
                joined += " " + lines[pos].text
                pos += 1
            }
            var scanner = FlowScanner(Array(joined))
            do {
                let node = try scanner.value()
                scanner.skipSpaces()
                guard scanner.atEnd else { throw DataFormatError("There's extra text after the closing bracket.") }
                return node
            } catch let e as DataFormatError {
                throw fail(e.message, line)
            }
        case "\"", "'":
            var scanner = FlowScanner(Array(text))
            do {
                let s = try scanner.quoted()
                scanner.skipSpaces()
                guard scanner.atEnd else { throw DataFormatError("There's extra text after the closing quote.") }
                return .string(s)
            } catch let e as DataFormatError {
                throw fail(e.message, line)
            }
        default:
            // A plain scalar can carry on over more-indented lines, joined with spaces.
            var value = text
            while pos < lines.count, lines[pos].indent > parentIndent, !Self.isItem(lines[pos].text) {
                if try splitKey(lines[pos].text, lines[pos]) != nil {
                    throw fail("This key is indented under a line that already has a value. Check the spaces at the start of the line.", lines[pos])
                }
                value += " " + lines[pos].text
                pos += 1
            }
            return YAMLText.resolvePlain(value)
        }
    }

    static func balanced(_ s: String) -> Bool {
        var depth = 0
        var inSingle = false, inDouble = false, escape = false
        for ch in s {
            if escape { escape = false; continue }
            if inDouble {
                if ch == "\\" { escape = true } else if ch == "\"" { inDouble = false }
                continue
            }
            if inSingle {
                if ch == "'" { inSingle = false }
                continue
            }
            switch ch {
            case "\"": inDouble = true
            case "'": inSingle = true
            case "[", "{": depth += 1
            case "]", "}": depth -= 1
            default: break
            }
        }
        return depth <= 0 && !inSingle && !inDouble
    }

    /// | and > text: the raw lines below the key, more indented than it.
    private mutating func blockScalar(header: String, line: YAMLLine, parentIndent: Int) throws -> String {
        let folded = header.first == ">"
        var chomp: Character = " "
        var explicit: Int?
        for ch in header.dropFirst() {
            if ch == "-" || ch == "+" { chomp = ch } else if let d = ch.wholeNumberValue, d > 0 { explicit = d } else if ch == " " { break } else {
                throw fail("Unexpected “\(ch)” after \(header.first!).", line)
            }
        }
        var contentIndent = explicit.map { max(parentIndent, 0) + $0 }
        var collected: [String] = []
        var r = line.raw + 1
        while r < raw.count {
            let text = raw[r]
            let indent = text.prefix(while: { $0 == " " }).count
            let blank = text.trimmingCharacters(in: .whitespaces).isEmpty
            if blank {
                collected.append("")
                r += 1
                continue
            }
            if contentIndent == nil {
                guard indent > parentIndent else { break }
                contentIndent = indent
            }
            guard let ci = contentIndent, indent >= ci else { break }
            collected.append(String(text.dropFirst(ci)))
            r += 1
        }
        // Trailing blank lines belong to the chomping, not the next key.
        var trailingBlanks = 0
        while let last = collected.last, last.isEmpty {
            collected.removeLast()
            trailingBlanks += 1
        }
        let lastRaw = line.raw + collected.count
        while pos < lines.count, lines[pos].raw <= lastRaw { pos += 1 }

        var body: String
        if folded {
            body = ""
            var previousWasText = false
            for l in collected {
                if l.isEmpty {
                    body += "\n"
                    previousWasText = false
                } else if l.first == " " || l.first == "\t" {
                    if previousWasText { body += "\n" }
                    body += l
                    previousWasText = false
                    body += "\n"
                } else {
                    if previousWasText { body += " " }
                    body += l
                    previousWasText = true
                }
            }
            if previousWasText { body += "\n" }
            while body.hasSuffix("\n\n") { body.removeLast() }
        } else {
            body = collected.joined(separator: "\n")
            if !collected.isEmpty { body += "\n" }
        }
        switch chomp {
        case "-":
            while body.hasSuffix("\n") { body.removeLast() }
        case "+":
            body += String(repeating: "\n", count: trailingBlanks)
        default:
            while body.hasSuffix("\n\n") { body.removeLast() }
        }
        return body
    }
}

// MARK: - Flow collections and quoted scalars

private struct FlowScanner {
    let chars: [Character]
    var i = 0

    init(_ chars: [Character]) {
        self.chars = chars
    }

    var atEnd: Bool { i >= chars.count }
    func peek() -> Character? { i < chars.count ? chars[i] : nil }
    mutating func advance() { i += 1 }
    func rest() -> String { i < chars.count ? String(chars[i...]) : "" }

    mutating func skipSpaces() {
        while i < chars.count, chars[i] == " " || chars[i] == "\t" { i += 1 }
    }

    mutating func value() throws -> DataNode {
        skipSpaces()
        guard let c = peek() else { return .null }
        switch c {
        case "[":
            i += 1
            var items: [DataNode] = []
            while true {
                skipSpaces()
                guard let p = peek() else { throw DataFormatError("A [ list is missing its closing ].") }
                if p == "]" { i += 1; return .array(items) }
                items.append(try value())
                skipSpaces()
                guard let q = peek() else { throw DataFormatError("A [ list is missing its closing ].") }
                if q == "," { i += 1 } else if q != "]" { throw DataFormatError("Expected a comma or ] in the list but found “\(q)”.") }
            }
        case "{":
            i += 1
            var members: [DataMember] = []
            while true {
                skipSpaces()
                guard let p = peek() else { throw DataFormatError("A { map is missing its closing }.") }
                if p == "}" { i += 1; return .object(members) }
                let key: String
                if p == "\"" || p == "'" { key = try quoted() } else { key = plain(stopAtColon: true) }
                skipSpaces()
                var v = DataNode.null
                if peek() == ":" {
                    i += 1
                    skipSpaces()
                    if let n = peek(), n != ",", n != "}" { v = try value() }
                }
                members.append(DataMember(key, v))
                skipSpaces()
                guard let q = peek() else { throw DataFormatError("A { map is missing its closing }.") }
                if q == "," { i += 1 } else if q != "}" { throw DataFormatError("Expected a comma or } in the map but found “\(q)”.") }
            }
        case "\"", "'":
            return .string(try quoted())
        default:
            return YAMLText.resolvePlain(plain(stopAtColon: false))
        }
    }

    mutating func plain(stopAtColon: Bool) -> String {
        let start = i
        while i < chars.count {
            let c = chars[i]
            if c == "," || c == "]" || c == "}" { break }
            if stopAtColon && c == ":" && (i + 1 >= chars.count || " ,}]".contains(chars[i + 1])) { break }
            i += 1
        }
        return String(chars[start..<i]).trimmingCharacters(in: .whitespaces)
    }

    mutating func quoted() throws -> String {
        guard let q = peek() else { throw DataFormatError("Expected a quoted value.") }
        i += 1
        var out = ""
        if q == "'" {
            while i < chars.count {
                let c = chars[i]
                if c == "'" {
                    if i + 1 < chars.count && chars[i + 1] == "'" { out.append("'"); i += 2; continue }
                    i += 1
                    return out
                }
                out.append(c)
                i += 1
            }
            throw DataFormatError("A quoted value is missing its closing '.")
        }
        while i < chars.count {
            let c = chars[i]
            if c == "\"" { i += 1; return out }
            if c == "\\" {
                i += 1
                guard i < chars.count else { break }
                let e = chars[i]
                i += 1
                switch e {
                case "n": out.append("\n")
                case "t", "\t": out.append("\t")
                case "r": out.append("\r")
                case "0": out.append("\0")
                case "b": out.append("\u{08}")
                case "f": out.append("\u{0C}")
                case "a": out.append("\u{07}")
                case "v": out.append("\u{0B}")
                case "e": out.append("\u{1B}")
                case " ": out.append(" ")
                case "\"": out.append("\"")
                case "/": out.append("/")
                case "\\": out.append("\\")
                case "N": out.append("\u{85}")
                case "_": out.append("\u{A0}")
                case "x", "u", "U":
                    let count = e == "x" ? 2 : e == "u" ? 4 : 8
                    guard i + count <= chars.count, let v = UInt32(String(chars[i..<(i + count)]), radix: 16) else {
                        throw DataFormatError("“\\\(e)” must be followed by \(count) hex digits.")
                    }
                    i += count
                    if (0xD800...0xDBFF).contains(v), i + 6 <= chars.count, chars[i] == "\\", chars[i + 1] == "u",
                       let low = UInt32(String(chars[(i + 2)..<(i + 6)]), radix: 16), (0xDC00...0xDFFF).contains(low) {
                        i += 6
                        out.unicodeScalars.append(Unicode.Scalar(0x10000 + ((v - 0xD800) << 10) + (low - 0xDC00)) ?? "\u{FFFD}")
                    } else {
                        out.unicodeScalars.append(Unicode.Scalar(v) ?? "\u{FFFD}")
                    }
                default:
                    throw DataFormatError("“\\\(e)” isn't a valid escape in double quotes.")
                }
                continue
            }
            out.append(c)
            i += 1
        }
        throw DataFormatError("A quoted value is missing its closing \".")
    }
}
