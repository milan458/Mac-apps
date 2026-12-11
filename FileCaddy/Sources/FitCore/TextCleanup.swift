import Foundation

/// Clean Up Text's engine, in plain Swift so it is tested on Linux too: changes of case, broken
/// lines joined back into paragraphs, extra spaces and blank lines removed, lines sorted and
/// de-duplicated, and quotes made straight or curly. Line endings (LF or CRLF) are kept.
public enum TextCleanup {
    public enum Case: String, Sendable, CaseIterable, Codable {
        case keep, upper, lower, title, sentence, camel, snake, kebab
    }

    public enum BlankLines: String, Sendable, CaseIterable, Codable {
        /// Leave them as they are.
        case keep
        /// At most one blank line in a row, none at the start or end.
        case collapse
        /// No blank lines at all.
        case remove
    }

    public enum Sort: String, Sendable, CaseIterable, Codable {
        case none, az, za
    }

    public enum Quotes: String, Sendable, CaseIterable, Codable {
        case keep, straight, smart
    }

    public struct Settings: Sendable, Equatable {
        public var textCase: Case = .keep
        public var joinLines = false
        public var spaces = true
        public var blankLines: BlankLines = .collapse
        public var sort: Sort = .none
        public var removeDuplicates = false
        public var quotes: Quotes = .keep

        public init() {}
    }

    /// What was changed, for the result row.
    public struct Report: Sendable, Equatable {
        public var linesBefore = 0
        public var linesAfter = 0
        public var joinedLines = 0
        public var duplicatesRemoved = 0
        public var changed = false
    }

    /// Applies every step in a fixed order: join lines, spaces, quotes, case, duplicates, sort, blank lines.
    public static func clean(_ text: String, _ s: Settings) -> (text: String, report: Report) {
        var report = Report()
        let newline = text.contains("\r\n") ? "\r\n" : "\n"
        // "\r\n" is one Character in Swift, so look at the last scalar.
        let hadFinalNewline = text.unicodeScalars.last == "\n" || text.unicodeScalars.last == "\r"
        var lines = splitLines(text)
        if hadFinalNewline, lines.last == "" { lines.removeLast() }
        report.linesBefore = lines.count

        if s.joinLines {
            let joined = joinBrokenLines(lines)
            report.joinedLines = lines.count - joined.count
            lines = joined
        }
        if s.spaces { lines = lines.map(tidySpaces) }
        switch s.quotes {
        case .keep: break
        case .straight: lines = lines.map(straightQuotes)
        case .smart: lines = lines.map(smartQuotes)
        }
        if s.textCase != .keep { lines = changeCase(lines, to: s.textCase) }
        if s.removeDuplicates {
            var seen = Set<String>()
            var kept: [String] = []
            for line in lines {
                if line.trimmingCharacters(in: .whitespaces).isEmpty || seen.insert(line).inserted {
                    kept.append(line)
                } else {
                    report.duplicatesRemoved += 1
                }
            }
            lines = kept
        }
        if s.sort != .none {
            // Blank lines carry no order, so they go; everything else sorts as Finder does.
            let content = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            let sorted = content.sorted { a, b in
                let order = compareNatural(a, b)
                return s.sort == .az ? order < 0 : order > 0
            }
            lines = sorted
        }
        switch s.blankLines {
        case .keep: break
        case .collapse:
            var out: [String] = []
            for line in lines {
                let blank = line.trimmingCharacters(in: .whitespaces).isEmpty
                if blank {
                    if let last = out.last, !last.isEmpty { out.append("") }
                } else {
                    out.append(line)
                }
            }
            while out.last == "" { out.removeLast() }
            lines = out
        case .remove:
            lines = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        }

        report.linesAfter = lines.count
        var result = lines.joined(separator: newline)
        if hadFinalNewline && !lines.isEmpty { result += newline }
        report.changed = result != text
        return (result, report)
    }

    /// Lines without their endings; "\r\n", "\n" and a lone "\r" all end a line.
    public static func splitLines(_ text: String) -> [String] {
        var lines: [String] = []
        var current = ""
        var previousWasCR = false
        for scalar in text.unicodeScalars {
            if scalar == "\n" {
                if previousWasCR { previousWasCR = false; continue }
                lines.append(current)
                current = ""
            } else if scalar == "\r" {
                lines.append(current)
                current = ""
                previousWasCR = true
                continue
            } else {
                current.unicodeScalars.append(scalar)
            }
            previousWasCR = false
        }
        lines.append(current)
        return lines
    }

    // MARK: Lines and spaces

    /// Joins lines that were broken in the middle of a sentence (text copied out of a PDF or an
    /// email). Blank lines still separate paragraphs; list items, headings and lines that end a
    /// sentence and are clearly short stay on their own. "exam-" + "ple" becomes "example".
    public static func joinBrokenLines(_ lines: [String]) -> [String] {
        var out: [String] = []
        var paragraph: String?
        func flush() {
            if let p = paragraph { out.append(p) }
            paragraph = nil
        }
        for raw in lines {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                flush()
                out.append(raw)
                continue
            }
            if startsBlock(trimmed) {
                flush()
                paragraph = raw
                if trimmed.hasPrefix("#") { flush() }
                continue
            }
            guard let current = paragraph else {
                paragraph = raw
                continue
            }
            let end = current.trimmingCharacters(in: .whitespaces)
            if end.hasSuffix("-"), end.count > 1, let first = trimmed.first, first.isLowercase,
               let beforeHyphen = end.dropLast().last, beforeHyphen.isLetter {
                paragraph = String(current.trimmingCharacters(in: .whitespaces).dropLast()) + trimmed
            } else {
                paragraph = current.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) + " " + trimmed
            }
        }
        flush()
        return out
    }

    /// A line that starts a list item, a heading or a quote rather than continuing a sentence.
    static func startsBlock(_ trimmed: String) -> Bool {
        if trimmed.hasPrefix("#") || trimmed.hasPrefix(">") || trimmed.hasPrefix("|") { return true }
        for bullet in ["- ", "* ", "+ ", "• ", "– ", "— "] where trimmed.hasPrefix(bullet) { return true }
        // "1. ", "12) ", "a) "
        var digits = 0
        for ch in trimmed {
            if ch.isNumber { digits += 1; continue }
            if digits > 0 && (ch == "." || ch == ")") {
                return trimmed.dropFirst(digits + 1).first == " "
            }
            break
        }
        return false
    }

    /// Runs of spaces and tabs inside a line become one space; spaces at the end go; indentation
    /// at the start stays (Markdown and code depend on it). Non-breaking spaces count as spaces.
    public static func tidySpaces(_ line: String) -> String {
        var indentEnd = line.startIndex
        while indentEnd < line.endIndex, line[indentEnd] == " " || line[indentEnd] == "\t" { indentEnd = line.index(after: indentEnd) }
        let indent = line[line.startIndex..<indentEnd]
        var body = ""
        var lastWasSpace = false
        for ch in line[indentEnd...] {
            if ch == " " || ch == "\t" || ch == "\u{00A0}" || ch == "\u{2009}" || ch == "\u{3000}" {
                if !lastWasSpace { body.append(" ") }
                lastWasSpace = true
            } else {
                body.append(ch)
                lastWasSpace = false
            }
        }
        while body.hasSuffix(" ") { body.removeLast() }
        if body.isEmpty { return "" }
        return indent + body
    }

    // MARK: Quotes

    public static func straightQuotes(_ line: String) -> String {
        var out = ""
        for ch in line {
            switch ch {
            case "\u{2018}", "\u{2019}", "\u{201A}", "\u{201B}", "\u{2032}": out.append("'")
            case "\u{201C}", "\u{201D}", "\u{201E}", "\u{201F}", "\u{2033}", "\u{00AB}", "\u{00BB}": out.append("\"")
            default: out.append(ch)
            }
        }
        return out
    }

    /// Straight quotes become curly ones: an opening quote after a space, bracket or the start of
    /// the line, a closing one elsewhere; an apostrophe inside a word (don't) is a closing quote.
    public static func smartQuotes(_ line: String) -> String {
        var out = ""
        var previous: Character?
        for ch in line {
            let opens = previous == nil || previous!.isWhitespace || "([{<—–-/".contains(previous!)
            switch ch {
            case "\"": out.append(opens ? "\u{201C}" : "\u{201D}")
            case "'": out.append(opens ? "\u{2018}" : "\u{2019}")
            default: out.append(ch)
            }
            previous = ch
        }
        return out
    }

    // MARK: Case

    static let minorWords: Set<String> = [
        "a", "an", "and", "as", "at", "but", "by", "en", "for", "if", "in", "nor", "of", "on", "or", "per", "the", "to", "via", "vs", "up",
    ]

    /// Most letters are capitals: written in caps lock, so capitals carry no meaning.
    static func isShouting(_ lines: [String]) -> Bool {
        var upper = 0, letters = 0
        for line in lines {
            for ch in line where ch.isLetter {
                letters += 1
                if ch.isUppercase { upper += 1 }
            }
        }
        return letters >= 4 && Double(upper) / Double(letters) > 0.8
    }

    public static func changeCase(_ lines: [String], to style: Case) -> [String] {
        switch style {
        case .keep: return lines
        case .upper: return lines.map { $0.uppercased() }
        case .lower: return lines.map { $0.lowercased() }
        case .title:
            let shouting = isShouting(lines)
            return lines.map { titleCase($0, shouting: shouting) }
        case .sentence:
            let shouting = isShouting(lines)
            var startOfSentence = true
            return lines.map { line in
                if line.trimmingCharacters(in: .whitespaces).isEmpty { startOfSentence = true }
                return sentenceCase(line, shouting: shouting, startOfSentence: &startOfSentence)
            }
        case .camel, .snake, .kebab:
            return lines.map { line in
                let words = identifierWords(line)
                guard !words.isEmpty else { return line }
                let indent = String(line.prefix { $0 == " " || $0 == "\t" })
                switch style {
                case .snake: return indent + words.map { $0.lowercased() }.joined(separator: "_")
                case .kebab: return indent + words.map { $0.lowercased() }.joined(separator: "-")
                default:
                    let lowered = words.map { $0.lowercased() }
                    return indent + lowered[0] + lowered.dropFirst().map(capitalisedFirst).joined()
                }
            }
        }
    }

    /// The first letter made a capital ("'hello" → "'Hello").
    static func capitalisedFirst(_ word: String) -> String {
        guard let index = word.firstIndex(where: \.isLetter) else { return word }
        return word[..<index] + String(word[index]).uppercased() + word[word.index(after: index)...]
    }

    /// Words in a line or an identifier: runs of letters and digits, split again where a
    /// lowercase letter meets a capital ("fileCaddy", "parseHTMLText" → parse, HTML, Text).
    public static func identifierWords(_ line: String) -> [String] {
        var words: [String] = []
        var current: [Character] = []
        func flush() {
            if !current.isEmpty { words.append(String(current)) }
            current = []
        }
        let chars = Array(line)
        for (i, ch) in chars.enumerated() {
            guard ch.isLetter || ch.isNumber else { flush(); continue }
            if let last = current.last {
                let next = i + 1 < chars.count ? chars[i + 1] : nil
                if ch.isUppercase && last.isLowercase { flush() }
                // "HTMLText": the T starts a new word because a lowercase letter follows it.
                else if ch.isUppercase && last.isUppercase, let next, next.isLowercase { flush() }
            }
            current.append(ch)
        }
        flush()
        return words
    }

    /// Splits a line into words and the gaps between them, keeping every character.
    static func tokens(_ line: String) -> [(text: String, isWord: Bool)] {
        var out: [(String, Bool)] = []
        var current = ""
        var inWord = false
        for ch in line {
            let wordChar = ch.isLetter || ch.isNumber || ch == "'" || ch == "\u{2019}"
            if wordChar != inWord, !current.isEmpty {
                out.append((current, inWord))
                current = ""
            }
            inWord = wordChar
            current.append(ch)
        }
        if !current.isEmpty { out.append((current, inWord)) }
        return out
    }

    /// Keeps a word's capitals when they mean something: iPhone, macOS, NASA (unless all the text
    /// was in capitals).
    static func keepsOwnCapitals(_ word: String, shouting: Bool) -> Bool {
        let letters = word.filter(\.isLetter)
        guard letters.count > 1 else { return false }
        let upper = letters.filter(\.isUppercase).count
        if upper == 0 { return false }
        if upper == letters.count { return !shouting }
        // A capital after the first letter: iPhone, McDonald, macOS.
        return letters.dropFirst().contains(where: \.isUppercase)
    }

    static func titleCase(_ line: String, shouting: Bool) -> String {
        let parts = tokens(line)
        let wordIndexes = parts.indices.filter { parts[$0].isWord }
        var out = ""
        var afterColon = false
        for (i, part) in parts.enumerated() {
            guard part.isWord else {
                out += part.text
                if part.text.contains(":") || part.text.contains("—") || part.text.contains("?") || part.text.contains("!")
                    || part.text.contains(".") { afterColon = true }
                continue
            }
            let word = part.text
            if keepsOwnCapitals(word, shouting: shouting) {
                out += word
            } else {
                let lower = word.lowercased()
                let isFirst = i == wordIndexes.first, isLast = i == wordIndexes.last
                if minorWords.contains(lower) && !isFirst && !isLast && !afterColon {
                    out += lower
                } else {
                    out += capitalisedFirst(lower)
                }
            }
            afterColon = false
        }
        return out
    }

    static func sentenceCase(_ line: String, shouting: Bool, startOfSentence: inout Bool) -> String {
        var out = ""
        for part in tokens(line) {
            guard part.isWord else {
                out += part.text
                if part.text.contains(where: { ".!?".contains($0) }) { startOfSentence = true }
                continue
            }
            let word = part.text
            let lower = word.lowercased()
            if keepsOwnCapitals(word, shouting: shouting) {
                out += word
            } else if startOfSentence || lower == "i" || lower.hasPrefix("i'") || lower.hasPrefix("i\u{2019}") {
                out += capitalisedFirst(lower)
            } else {
                out += lower
            }
            startOfSentence = false
        }
        return out
    }

    // MARK: Sorting

    /// Compares as Finder does: case-insensitive, numbers by value ("file 2" before "file 10").
    public static func compareNatural(_ a: String, _ b: String) -> Int {
        let x = Array(a.lowercased()), y = Array(b.lowercased())
        var i = 0, j = 0
        while i < x.count && j < y.count {
            if x[i].isNumber && y[j].isNumber, x[i].isASCII, y[j].isASCII {
                var ni = i, nj = j
                while ni < x.count, x[ni].isNumber, x[ni].isASCII { ni += 1 }
                while nj < y.count, y[nj].isNumber, y[nj].isASCII { nj += 1 }
                let na = String(x[i..<ni]).drop { $0 == "0" }, nb = String(y[j..<nj]).drop { $0 == "0" }
                if na.count != nb.count { return na.count < nb.count ? -1 : 1 }
                if na != nb { return na < nb ? -1 : 1 }
                i = ni
                j = nj
                continue
            }
            if x[i] != y[j] { return String(x[i]) < String(y[j]) ? -1 : 1 }
            i += 1
            j += 1
        }
        if x.count - i != y.count - j { return (x.count - i) < (y.count - j) ? -1 : 1 }
        return a < b ? -1 : (a == b ? 0 : 1)
    }
}
