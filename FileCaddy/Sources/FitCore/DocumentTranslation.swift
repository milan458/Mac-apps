import Foundation

/// Translate Documents: what text in a plain text, Markdown or PDF document goes to the
/// translator, and how the answers go back so the layout stays (headings, list markers, quotes,
/// table pipes and code blocks are kept as they are). The translating is Apple's (FitTools).
public enum DocumentTranslation {
    public enum Piece: Sendable, Equatable {
        /// Kept exactly (code, blank lines, separators, line endings).
        case keep(String)
        /// `texts[index]` translated, between a prefix and a suffix that are kept.
        case translate(prefix: String, index: Int, suffix: String)
    }

    public struct Plan: Sendable, Equatable {
        public var pieces: [Piece] = []
        /// The distinct texts to translate, in document order.
        public var texts: [String] = []
        var lookup: [String: Int] = [:]

        mutating func keep(_ s: String) {
            guard !s.isEmpty else { return }
            if case .keep(let previous)? = pieces.last {
                pieces[pieces.count - 1] = .keep(previous + s)
            } else {
                pieces.append(.keep(s))
            }
        }

        /// Text worth translating (it has letters) goes to the translator; anything else is kept.
        mutating func translate(_ text: String, prefix: String = "", suffix: String = "") {
            let core = text.trimmingCharacters(in: .whitespaces)
            guard DocumentTranslation.hasWords(core) else {
                keep(prefix + text + suffix)
                return
            }
            let lead = String(text.prefix { $0 == " " || $0 == "\t" })
            let trail = String(text.reversed().prefix { $0 == " " || $0 == "\t" }.reversed())
            let index: Int
            if let i = lookup[core] {
                index = i
            } else {
                index = texts.count
                texts.append(core)
                lookup[core] = index
            }
            pieces.append(.translate(prefix: prefix + lead, index: index, suffix: trail + suffix))
        }
    }

    public static func hasWords(_ s: String) -> Bool { s.contains { $0.isLetter } }

    /// The document with each text replaced by its translation (`translations[i]` for `texts[i]`;
    /// a missing or empty answer keeps the original). Line breaks inside an answer become spaces.
    public static func apply(_ translations: [String], to plan: Plan) -> String {
        var out = ""
        for piece in plan.pieces {
            switch piece {
            case .keep(let s): out += s
            case .translate(let prefix, let i, let suffix):
                var t = i < translations.count ? translations[i] : plan.texts[i]
                t = t.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
                if t.trimmingCharacters(in: .whitespaces).isEmpty { t = plan.texts[i] }
                out += prefix + t + suffix
            }
        }
        return out
    }

    // MARK: Plain text

    /// Lines with their line endings ("\n", "\r\n" or none at the very end).
    static func lines(_ text: String) -> [(line: String, ending: String)] {
        var out: [(String, String)] = []
        var current = ""
        for ch in text {
            if ch == "\n" || ch == "\r\n" || ch == "\r" {
                out.append((current, String(ch)))
                current = ""
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { out.append((current, "")) }
        return out
    }

    static let listMarker = try? NSRegularExpression(pattern: "^(\\s*(?:[-*+•–]|\\d{1,3}[.)]|[a-zA-Z][.)])\\s+(?:\\[[ xX]\\]\\s+)?)")

    static func marker(_ line: String) -> String? {
        guard let re = listMarker else { return nil }
        let ns = line as NSString
        guard let m = re.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    /// Plain text: a paragraph of long lines wrapped by hand is translated as one (and comes back as
    /// one line); short lines, list items and single lines are translated line by line.
    public static func plainText(_ text: String) -> Plan {
        var plan = Plan()
        var paragraph: [(line: String, ending: String)] = []
        func flush() {
            guard !paragraph.isEmpty else { return }
            let wrapped = paragraph.count > 1 && paragraph.dropLast().allSatisfy { $0.line.count >= 50 }
                && !paragraph.contains { marker($0.line) != nil }
            if wrapped {
                let joined = paragraph.map { $0.line.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
                let indent = String(paragraph[0].line.prefix { $0 == " " || $0 == "\t" })
                plan.translate(joined, prefix: indent)
                plan.keep(paragraph.last?.ending ?? "")
            } else {
                for (line, ending) in paragraph {
                    let m = marker(line) ?? String(line.prefix { $0 == " " || $0 == "\t" })
                    plan.translate(String(line.dropFirst(m.count)), prefix: m)
                    plan.keep(ending)
                }
            }
            paragraph = []
        }
        for item in lines(text) {
            if item.line.trimmingCharacters(in: .whitespaces).isEmpty {
                flush()
                plan.keep(item.line + item.ending)
            } else {
                paragraph.append(item)
            }
        }
        flush()
        return plan
    }

    // MARK: Markdown

    /// Markdown: headings, quotes and list items keep their markers; table cells are translated one
    /// by one; code blocks, front matter, HTML and separator lines are kept.
    public static func markdown(_ text: String) -> Plan {
        var plan = Plan()
        let all = lines(text)
        var fence: String?
        var paragraph: [(line: String, ending: String)] = []
        var previousBlank = true
        var inCode = false
        func flush() {
            guard !paragraph.isEmpty else { return }
            let joined = paragraph.map { $0.line.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
            let indent = String(paragraph[0].line.prefix { $0 == " " || $0 == "\t" })
            // A line ending in two spaces or a backslash is a hard break: keep those lines apart.
            if paragraph.dropLast().contains(where: { $0.line.hasSuffix("  ") || $0.line.hasSuffix("\\") }) {
                for (line, ending) in paragraph {
                    let lead = String(line.prefix { $0 == " " || $0 == "\t" })
                    plan.translate(String(line.dropFirst(lead.count)), prefix: lead)
                    plan.keep(ending)
                }
            } else {
                plan.translate(joined, prefix: indent)
                plan.keep(paragraph.last?.ending ?? "")
            }
            paragraph = []
        }
        var k = 0
        // Front matter.
        if let first = all.first, first.line.trimmingCharacters(in: .whitespaces) == "---",
           let end = all.dropFirst().firstIndex(where: { $0.line.trimmingCharacters(in: .whitespaces) == "---" || $0.line.trimmingCharacters(in: .whitespaces) == "..." }) {
            for item in all[0...end] { plan.keep(item.line + item.ending) }
            k = end + 1
        }
        while k < all.count {
            let (line, ending) = all[k]
            k += 1
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let f = fence {
                plan.keep(line + ending)
                if trimmed.hasPrefix(f) { fence = nil }
                continue
            }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flush()
                fence = String(trimmed.prefix(3))
                plan.keep(line + ending)
                continue
            }
            if trimmed.isEmpty {
                flush()
                plan.keep(line + ending)
                previousBlank = true
                continue
            }
            // Indented code after a blank line, and the indented lines that follow it.
            let indented = line.hasPrefix("    ") || line.hasPrefix("\t")
            if indented && paragraph.isEmpty && (previousBlank || inCode) && marker(line) == nil {
                plan.keep(line + ending)
                inCode = true
                previousBlank = false
                continue
            }
            inCode = false
            previousBlank = false
            if trimmed.hasPrefix("<") || isRule(trimmed) {
                flush()
                plan.keep(line + ending)
                continue
            }
            if let heading = headingPrefix(line) {
                flush()
                var body = String(line.dropFirst(heading.count))
                var closing = ""
                if let r = body.range(of: "\\s+#+\\s*$", options: .regularExpression) {
                    closing = String(body[r])
                    body = String(body[..<r.lowerBound])
                }
                plan.translate(body, prefix: heading, suffix: closing)
                plan.keep(ending)
                continue
            }
            if trimmed.hasPrefix("|") {
                flush()
                if trimmed.allSatisfy({ "|:- ".contains($0) }) {
                    plan.keep(line + ending)
                    continue
                }
                let cells = line.components(separatedBy: "|")
                for (i, cell) in cells.enumerated() {
                    if i > 0 { plan.keep("|") }
                    plan.translate(cell)
                }
                plan.keep(ending)
                continue
            }
            var prefix = ""
            var rest = Substring(line)
            while true {
                let lead = rest.prefix { $0 == " " || $0 == "\t" }
                let after = rest.dropFirst(lead.count)
                if after.hasPrefix(">") {
                    let quote = after.prefix(1) + after.dropFirst().prefix { $0 == " " }
                    prefix += lead + quote
                    rest = after.dropFirst(quote.count)
                } else {
                    break
                }
            }
            if let m = marker(String(rest)) {
                flush()
                plan.translate(String(rest.dropFirst(m.count)), prefix: prefix + m)
                plan.keep(ending)
                continue
            }
            if !prefix.isEmpty {
                flush()
                plan.translate(String(rest), prefix: prefix)
                plan.keep(ending)
                continue
            }
            paragraph.append((line, ending))
        }
        flush()
        return plan
    }

    static func headingPrefix(_ line: String) -> String? {
        let lead = line.prefix { $0 == " " }
        guard lead.count <= 3 else { return nil }
        let hashes = line.dropFirst(lead.count).prefix { $0 == "#" }
        guard (1...6).contains(hashes.count) else { return nil }
        let after = line.dropFirst(lead.count + hashes.count)
        guard after.isEmpty || after.first == " " || after.first == "\t" else { return nil }
        let spaces = after.prefix { $0 == " " || $0 == "\t" }
        return String(lead) + String(hashes) + String(spaces)
    }

    static func isRule(_ trimmed: String) -> Bool {
        let chars = trimmed.filter { $0 != " " }
        guard chars.count >= 3, let c = chars.first, "-*_=".contains(c) else { return false }
        return chars.allSatisfy { $0 == c }
    }

    // MARK: Structured blocks (PDF text)

    /// The texts in Markdown blocks, one per heading, paragraph, list item, quote or table cell.
    public static func texts(of blocks: [MarkdownBlock]) -> [String] {
        var out: [String] = []
        func add(_ runs: [MarkdownRun]) { out.append(runs.map(\.text).joined()) }
        for b in blocks {
            switch b {
            case .heading(_, let r), .paragraph(let r), .listItem(_, _, _, let r), .quote(let r): add(r)
            case .table(let rows): for row in rows { for cell in row { add(cell) } }
            case .code, .image, .rule: break
            }
        }
        return out
    }

    /// The blocks with each text replaced by its translation, in `texts(of:)` order. Each text
    /// becomes one run; bold is kept when the whole original was bold.
    public static func applying(_ translations: [String], to blocks: [MarkdownBlock]) -> [MarkdownBlock] {
        var i = 0
        func next(_ runs: [MarkdownRun]) -> [MarkdownRun] {
            defer { i += 1 }
            let original = runs.map(\.text).joined()
            var t = i < translations.count ? translations[i] : original
            if t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { t = original }
            let visible = runs.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
            let bold = !visible.isEmpty && visible.allSatisfy(\.bold)
            let italic = !visible.isEmpty && visible.allSatisfy(\.italic)
            return [MarkdownRun(t, bold: bold, italic: italic)]
        }
        return blocks.map { b in
            switch b {
            case .heading(let l, let r): return .heading(l, next(r))
            case .paragraph(let r): return .paragraph(next(r))
            case .listItem(let o, let d, let n, let r): return .listItem(ordered: o, depth: d, number: n, next(r))
            case .quote(let r): return .quote(next(r))
            case .table(let rows): return .table(rows.map { $0.map { next($0) } })
            default: return b
            }
        }
    }

    /// Groups of texts small enough for one request: at most `maxCount` texts and about
    /// `maxCharacters` characters (a longer text goes on its own).
    public static func batches(_ texts: [String], maxCount: Int = 40, maxCharacters: Int = 4000) -> [Range<Int>] {
        var out: [Range<Int>] = []
        var start = 0
        var chars = 0
        for (i, t) in texts.enumerated() {
            if i > start && (i - start >= maxCount || chars + t.count > maxCharacters) {
                out.append(start..<i)
                start = i
                chars = 0
            }
            chars += t.count
        }
        if start < texts.count { out.append(start..<texts.count) }
        return out
    }
}
