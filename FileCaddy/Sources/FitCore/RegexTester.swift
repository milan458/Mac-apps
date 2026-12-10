import Foundation

/// Regex Tester: runs a regular expression over sample text and reports every match, its groups
/// and where they are (line, column and character), plus the text with the matches replaced.
/// `NSRegularExpression` (ICU syntax), the same flavour Batch Rename uses.
public enum RegexTester {
    public struct Flags: Sendable, Equatable {
        public var ignoreCase = false
        /// ^ and $ match at the start and end of each line, not just of the whole text.
        public var anchorsMatchLines = false
        /// . matches line breaks too.
        public var dotMatchesLineBreaks = false
        /// Spaces in the pattern are ignored and # starts a comment.
        public var allowComments = false

        public init(ignoreCase: Bool = false, anchorsMatchLines: Bool = false, dotMatchesLineBreaks: Bool = false,
                    allowComments: Bool = false) {
            self.ignoreCase = ignoreCase
            self.anchorsMatchLines = anchorsMatchLines
            self.dotMatchesLineBreaks = dotMatchesLineBreaks
            self.allowComments = allowComments
        }

        var options: NSRegularExpression.Options {
            var o: NSRegularExpression.Options = []
            if ignoreCase { o.insert(.caseInsensitive) }
            if anchorsMatchLines { o.insert(.anchorsMatchLines) }
            if dotMatchesLineBreaks { o.insert(.dotMatchesLineSeparators) }
            if allowComments { o.insert(.allowCommentsAndWhitespace) }
            return o
        }

        /// "ignore case, ^ $ match each line", or "none".
        public var summary: String {
            var parts: [String] = []
            if ignoreCase { parts.append("ignore case") }
            if anchorsMatchLines { parts.append("^ and $ match each line") }
            if dotMatchesLineBreaks { parts.append(". matches line breaks") }
            if allowComments { parts.append("spaces and # comments ignored") }
            return parts.isEmpty ? "none" : parts.joined(separator: ", ")
        }
    }

    /// Why a pattern can't be used, with the character it goes wrong at when that can be told.
    public struct PatternError: Error, Sendable, Equatable, CustomStringConvertible {
        public let message: String
        /// 1-based character position in the pattern.
        public let position: Int?
        public let pattern: String

        public var description: String {
            guard let position else { return message }
            return "\(message) (character \(position))"
        }

        /// The pattern with a ^ under the character, for a monospaced report.
        public var pointer: String? {
            guard let position, !pattern.contains("\n") else { return nil }
            return pattern + "\n" + String(repeating: " ", count: max(0, position - 1)) + "^"
        }
    }

    /// Where a match or group is in the text.
    public struct Place: Sendable, Equatable {
        /// 1-based line and column (in characters).
        public var line: Int
        public var column: Int
        /// 1-based character offset in the whole text, and the length in characters.
        public var offset: Int
        public var length: Int
    }

    public struct Group: Sendable, Equatable {
        public var number: Int
        public var name: String?
        /// nil when the group took no part in the match.
        public var text: String?
        public var place: Place?
    }

    public struct Match: Sendable, Equatable {
        public var number: Int
        public var text: String
        public var place: Place
        public var groups: [Group]
    }

    public struct Outcome: Sendable, Equatable {
        public var matches: [Match]
        /// Matches in the whole text (more than `matches` when the list was cut short).
        public var total: Int
        public var groupCount: Int
        /// The text with every match replaced, when a replacement was given.
        public var replaced: String?
    }

    /// The most matches listed one by one; the count still covers them all.
    public static let listLimit = 1_000

    /// Compiles `pattern`, or throws a `PatternError` saying what's wrong and where.
    public static func compile(_ pattern: String, flags: Flags = Flags()) throws -> NSRegularExpression {
        guard !pattern.isEmpty else {
            throw PatternError(message: "Type a pattern to test.", position: nil, pattern: pattern)
        }
        do {
            return try NSRegularExpression(pattern: pattern, options: flags.options)
        } catch {
            if let problem = problem(in: pattern, allowComments: flags.allowComments) { throw problem }
            throw PatternError(message: "The pattern isn't a valid regular expression.", position: nil, pattern: pattern)
        }
    }

    /// Runs the pattern over `text`. `replacement` is an NSRegularExpression template ($1, $2, \$).
    public static func run(_ pattern: String, flags: Flags = Flags(), on text: String, replacement: String? = nil,
                           limit: Int = listLimit) throws -> Outcome {
        let regex = try compile(pattern, flags: flags)
        let ns = text as NSString
        let whole = NSRange(location: 0, length: ns.length)
        let names = groupNames(in: pattern, allowComments: flags.allowComments)
        let locator = Locator(text)
        var matches: [Match] = []
        var total = 0
        regex.enumerateMatches(in: text, options: [], range: whole) { result, _, _ in
            guard let result else { return }
            total += 1
            guard matches.count < limit else { return }
            var groups: [Group] = []
            if result.numberOfRanges > 1 {
                for g in 1..<result.numberOfRanges {
                    let r = result.range(at: g)
                    let name = g - 1 < names.count ? names[g - 1] : nil
                    if r.location == NSNotFound {
                        groups.append(Group(number: g, name: name, text: nil, place: nil))
                    } else {
                        groups.append(Group(number: g, name: name, text: ns.substring(with: r), place: locator.place(of: r)))
                    }
                }
            }
            matches.append(Match(number: total, text: ns.substring(with: result.range), place: locator.place(of: result.range),
                                 groups: groups))
        }
        var replaced: String?
        if let replacement {
            replaced = regex.stringByReplacingMatches(in: text, options: [], range: whole, withTemplate: replacement)
        }
        return Outcome(matches: matches, total: total, groupCount: regex.numberOfCaptureGroups, replaced: replaced)
    }

    /// The report the tool saves and shows: the pattern, then each match with its groups.
    public static func report(pattern: String, flags: Flags, outcome: Outcome, source: String, replacement: String?) -> String {
        var lines: [String] = []
        lines.append("Pattern: \(pattern)")
        lines.append("Options: \(flags.summary)")
        lines.append("Text: \(source)")
        if let replacement { lines.append("Replace with: \(replacement)") }
        lines.append("")
        switch outcome.total {
        case 0: lines.append("No matches.")
        case 1: lines.append("1 match.")
        default: lines.append("\(outcome.total) matches.")
        }
        if outcome.total > outcome.matches.count {
            lines.append("The first \(outcome.matches.count) are listed below.")
        }
        for m in outcome.matches {
            lines.append("")
            lines.append("Match \(m.number) · line \(m.place.line), column \(m.place.column) · " + span(m.place))
            lines.append("  “\(visible(m.text))”")
            for g in m.groups {
                let label = "Group \(g.number)" + (g.name.map { " (\($0))" } ?? "")
                if let text = g.text, let place = g.place {
                    lines.append("  \(label): “\(visible(text))” at line \(place.line), column \(place.column)")
                } else {
                    lines.append("  \(label): not used in this match")
                }
            }
        }
        if replacement != nil, outcome.replaced != nil {
            lines.append("")
            lines.append(outcome.total == 0 ? "Nothing was replaced." : "Replaced \(outcome.total) match\(outcome.total == 1 ? "" : "es"); the new text is saved alongside.")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// "character 7" or "characters 7–21".
    static func span(_ p: Place) -> String {
        if p.length <= 1 { return p.length == 0 ? "empty, at character \(p.offset)" : "character \(p.offset)" }
        return "characters \(p.offset)–\(p.offset + p.length - 1)"
    }

    /// Line breaks and tabs shown as ⏎ and ⇥ so a match stays on one line of the report.
    static func visible(_ s: String) -> String {
        s.replacingOccurrences(of: "\r\n", with: "⏎").replacingOccurrences(of: "\n", with: "⏎")
            .replacingOccurrences(of: "\r", with: "⏎").replacingOccurrences(of: "\t", with: "⇥")
    }

    // MARK: Positions

    /// Turns UTF-16 ranges into lines, columns and character offsets.
    final class Locator {
        let text: String
        /// UTF-16 offset of each line's start.
        private var lineStarts: [Int] = [0]
        private var matchCounter: Counter
        private var lineCounter: Counter

        /// Counts characters up to a UTF-16 offset, carrying on from the last offset asked (matches
        /// come in order, so this never starts from the beginning again).
        struct Counter {
            let text: String
            var utf16 = 0
            var index: String.Index
            var characters = 0

            init(_ text: String) {
                self.text = text
                index = text.startIndex
            }

            mutating func characters(before offset: Int) -> Int {
                if offset < utf16 {
                    utf16 = 0
                    index = text.startIndex
                    characters = 0
                }
                let target = String.Index(utf16Offset: min(max(0, offset), text.utf16.count), in: text)
                if target > index {
                    characters += text[index..<target].count
                    index = target
                }
                utf16 = offset
                return characters
            }
        }

        init(_ text: String) {
            self.text = text
            matchCounter = Counter(text)
            lineCounter = Counter(text)
            var offset = 0
            var previousWasCR = false
            for unit in text.utf16 {
                offset += 1
                if unit == 0x0A {
                    if previousWasCR { lineStarts[lineStarts.count - 1] = offset } else { lineStarts.append(offset) }
                } else if unit == 0x0D {
                    lineStarts.append(offset)
                }
                previousWasCR = unit == 0x0D
            }
        }

        func place(of range: NSRange) -> Place {
            let start = range.location
            // The line holding `start`.
            var lo = 0, hi = lineStarts.count - 1
            while lo < hi {
                let mid = (lo + hi + 1) / 2
                if lineStarts[mid] <= start { lo = mid } else { hi = mid - 1 }
            }
            let before = matchCounter.characters(before: start)
            let lineBefore = lineCounter.characters(before: lineStarts[lo])
            let length = (text as NSString).substring(with: range).count
            return Place(line: lo + 1, column: before - lineBefore + 1, offset: before + 1, length: length)
        }
    }

    // MARK: Reading the pattern

    /// The names of the capture groups in order (nil for unnamed ones): (?<year>…) is named "year".
    public static func groupNames(in pattern: String, allowComments: Bool = false) -> [String?] {
        var names: [String?] = []
        _ = scan(pattern, allowComments: allowComments) { name in names.append(name) }
        return names
    }

    /// Finds what's wrong with a pattern ICU refused, and where: brackets left open or closed
    /// twice, a lone backslash at the end, a repeat with nothing before it, a bad {count}.
    public static func problem(in pattern: String, allowComments: Bool = false) -> PatternError? {
        scan(pattern, allowComments: allowComments) { _ in }
    }

    /// Walks the pattern once, reporting each capture group (to `group`) and returning the first problem.
    private static func scan(_ pattern: String, allowComments: Bool, group: (String?) -> Void) -> PatternError? {
        let c = Array(pattern)
        func fail(_ message: String, _ index: Int) -> PatternError {
            PatternError(message: message, position: index + 1, pattern: pattern)
        }
        var open: [Int] = []
        // 0 = nothing to repeat, 1 = an atom, 2 = a repeated atom, 3 = a repeat with its lazy/possessive mark.
        var state = 0
        var i = 0
        while i < c.count {
            let ch = c[i]
            if allowComments {
                if ch.isWhitespace { i += 1; continue }
                if ch == "#" {
                    while i < c.count && !c[i].isNewline { i += 1 }
                    continue
                }
            }
            switch ch {
            case "\\":
                guard i + 1 < c.count else { return fail("The pattern ends with a lone \\. To match a backslash, write \\\\.", i) }
                let next = c[i + 1]
                if next == "Q" {
                    // \Q … \E is taken literally.
                    var j = i + 2
                    while j + 1 < c.count && !(c[j] == "\\" && c[j + 1] == "E") { j += 1 }
                    i = j + 1 < c.count ? j + 2 : c.count
                    state = 1
                    continue
                }
                if next.isLetter, next.isASCII, !"aAbBcdDeEfGhHkNnpPrRsStuUvVwWxXzZ".contains(next) {
                    return fail("\\\(next) isn't something regular expressions know. To match “\(next)”, leave out the backslash.", i)
                }
                if "pPNx".contains(next), i + 2 < c.count, c[i + 2] == "{" {
                    // \p{…}, \N{…}, \x{…}
                    guard let close = c[(i + 2)...].firstIndex(of: "}") else {
                        return fail("The { after \\\(next) is never closed with }.", i)
                    }
                    i = close + 1
                } else if next == "p" || next == "P" || next == "c" {
                    i += 3
                } else {
                    i += 2
                }
                state = ["b", "B", "A", "z", "Z", "G"].contains(next) ? 0 : 1
            case "[":
                guard let end = classEnd(c, from: i) else {
                    return fail("The [ here is never closed with ]. To match a [ itself, write \\[.", i)
                }
                i = end + 1
                state = 1
            case "(":
                open.append(i)
                state = 0
                if i + 1 < c.count && c[i + 1] == "?" {
                    guard i + 2 < c.count else { return fail("The (? here isn't finished.", i) }
                    let kind = c[i + 2]
                    switch kind {
                    case ":", "=", "!", ">", "|":
                        i += 3
                    case "#":
                        // A comment, up to the next ).
                        guard let close = c[(i + 3)...].firstIndex(of: ")") else {
                            return fail("The comment (?# here is never closed with ).", i)
                        }
                        open.removeLast()
                        i = close + 1
                        state = 0
                    case "<":
                        guard i + 3 < c.count else { return fail("The (?< here isn't finished.", i) }
                        if c[i + 3] == "=" || c[i + 3] == "!" {
                            i += 4
                        } else {
                            var j = i + 3
                            while j < c.count && (c[j].isLetter || c[j].isNumber) && c[j].isASCII { j += 1 }
                            guard j < c.count, c[j] == ">", j > i + 3 else {
                                return fail("A named group is written (?<name>…), with a name of letters and digits.", i)
                            }
                            group(String(c[(i + 3)..<j]))
                            i = j + 1
                        }
                    default:
                        // Flags: (?i) or (?i-m:…)
                        var j = i + 2
                        while j < c.count && "imsxwU-".contains(c[j]) { j += 1 }
                        guard j > i + 2, j < c.count, c[j] == ")" || c[j] == ":" else {
                            return fail("“(?\(kind)” isn't a kind of group. Use (?: for a group that doesn't capture, or \\( to match a bracket.", i)
                        }
                        if c[j] == ")" {
                            open.removeLast()
                            state = 0
                        }
                        i = j + 1
                    }
                } else {
                    group(nil)
                    i += 1
                }
            case ")":
                guard !open.isEmpty else {
                    return fail("This ) has no ( before it. To match a bracket itself, write \\).", i)
                }
                open.removeLast()
                i += 1
                state = 1
            case "|":
                state = 0
                i += 1
            case "^", "$":
                state = 0
                i += 1
            case "*", "+", "?", "{":
                var length = 1
                if ch == "{" {
                    guard let close = c[i...].firstIndex(of: "}") else {
                        return fail("This { is never closed. A count is written like {3} or {2,5}; to match a { itself, write \\{.", i)
                    }
                    let inside = String(c[(i + 1)..<close])
                    let parts = inside.split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
                    guard (1...2).contains(parts.count), let low = Int(parts[0]),
                          parts.count == 1 || parts[1].isEmpty || Int(parts[1]) != nil else {
                        return fail("“{\(inside)}” isn't a count. Write it like {3}, {2,} or {2,5}; to match a { itself, write \\{.", i)
                    }
                    if parts.count == 2, let high = Int(parts[1]), high < low {
                        return fail("In {\(inside)} the largest count is smaller than the smallest.", i)
                    }
                    length = close - i + 1
                }
                switch state {
                case 0:
                    return fail("“\(ch)” repeats what comes before it, but there's nothing there to repeat. To match “\(ch)” itself, write \\\(ch).", i)
                case 1:
                    state = 2
                case 2:
                    if ch == "?" || ch == "+" {
                        state = 3
                    } else {
                        return fail("“\(ch)” comes straight after another repeat. Put the part to repeat in brackets, like (a+)*.", i)
                    }
                default:
                    return fail("“\(ch)” comes straight after another repeat. Put the part to repeat in brackets, like (a+)*.", i)
                }
                i += length
            default:
                state = 1
                i += 1
            }
        }
        if let first = open.last {
            return fail("The ( here is never closed with ). To match a bracket itself, write \\(.", first)
        }
        return nil
    }

    /// The index of the ] that closes the class opened at `start`, allowing nested classes
    /// ([a-z&&[^aeiou]]), escapes and a ] first in the class.
    private static func classEnd(_ c: [Character], from start: Int) -> Int? {
        var depth = 0
        var i = start
        while i < c.count {
            let ch = c[i]
            if ch == "\\" {
                i += 2
                continue
            }
            if ch == "[" {
                depth += 1
                i += 1
                if i < c.count && c[i] == "^" { i += 1 }
                // A ] straight after [ or [^ is a literal.
                if i < c.count && c[i] == "]" { i += 1 }
                continue
            }
            if ch == "]" {
                depth -= 1
                if depth == 0 { return i }
            }
            i += 1
        }
        return nil
    }
}
