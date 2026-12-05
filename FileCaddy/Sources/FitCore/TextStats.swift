import Foundation

/// Word & Character Counter's numbers for one document: words, characters with and without
/// spaces, sentences, paragraphs and lines, and how long it takes to read and to say aloud.
/// On a Mac, words and sentences come from NaturalLanguage's tokenizer (any language, Chinese and
/// Japanese too) and are passed in; elsewhere (and in tests) a simple counter stands in.
public struct TextStats: Sendable, Equatable {
    public var words: Int
    public var characters: Int
    public var charactersNoSpaces: Int
    public var sentences: Int
    public var paragraphs: Int
    public var lines: Int

    /// Average silent reading speed for adults, in words a minute.
    public static let readingSpeed = 238
    /// A comfortable speaking pace for talks and voice-overs, in words a minute.
    public static let speakingSpeed = 140

    public init(words: Int, characters: Int, charactersNoSpaces: Int, sentences: Int, paragraphs: Int, lines: Int) {
        self.words = words
        self.characters = characters
        self.charactersNoSpaces = charactersNoSpaces
        self.sentences = sentences
        self.paragraphs = paragraphs
        self.lines = lines
    }

    /// Counts `text`. Pass `words` and `sentences` from a real tokenizer when there is one.
    public static func count(_ text: String, words: Int? = nil, sentences: Int? = nil) -> TextStats {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var characters = 0, noSpaces = 0
        for ch in normalized where ch != "\n" && ch != "\u{2028}" && ch != "\u{2029}" && ch != "\u{FFFC}" {
            characters += 1
            if !ch.isWhitespace { noSpaces += 1 }
        }
        let allLines = normalized.components(separatedBy: "\n")
        let filled = allLines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        // Blank lines between paragraphs (text, Markdown): count the blocks. Otherwise every line
        // with text is a paragraph, as in Word.
        var paragraphs = 0
        if allLines.contains(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty }) && filled.count > 1 {
            var inBlock = false
            for line in allLines {
                let blank = line.trimmingCharacters(in: .whitespaces).isEmpty
                if !blank && !inBlock { paragraphs += 1 }
                inBlock = !blank
            }
        } else {
            paragraphs = filled.count
        }
        let w = words ?? simpleWords(normalized)
        let s = sentences ?? simpleSentences(normalized)
        return TextStats(words: w, characters: characters, charactersNoSpaces: noSpaces, sentences: w == 0 ? 0 : max(s, 1),
                         paragraphs: paragraphs, lines: filled.count)
    }

    /// Whitespace-separated pieces with a letter or digit in them.
    public static func simpleWords(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).filter { $0.contains { $0.isLetter || $0.isNumber } }.count
    }

    /// Runs of . ! ? (and their CJK forms) that end a sentence: followed by a space, a line end or the end.
    public static func simpleSentences(_ text: String) -> Int {
        let enders: Set<Character> = [".", "!", "?", "。", "！", "？", "…"]
        let chars = Array(text)
        var count = 0
        var i = 0
        var sawWord = false
        while i < chars.count {
            let c = chars[i]
            if c.isLetter || c.isNumber { sawWord = true }
            if enders.contains(c) {
                var j = i
                while j + 1 < chars.count, enders.contains(chars[j + 1]) || "\"'”’)".contains(chars[j + 1]) { j += 1 }
                let atEnd = j + 1 >= chars.count || chars[j + 1].isWhitespace
                if atEnd && sawWord {
                    count += 1
                    sawWord = false
                }
                i = j + 1
                continue
            }
            i += 1
        }
        if sawWord { count += 1 }
        return count
    }

    /// Seconds to read silently, at `wordsPerMinute`.
    public func readingSeconds(wordsPerMinute: Int = TextStats.readingSpeed) -> Int {
        Int((Double(words) * 60 / Double(max(1, wordsPerMinute))).rounded())
    }

    public func speakingSeconds(wordsPerMinute: Int = TextStats.speakingSpeed) -> Int {
        Int((Double(words) * 60 / Double(max(1, wordsPerMinute))).rounded())
    }

    /// "45 sec", "3 min", "1 hr 5 min".
    public static func duration(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds) sec" }
        let minutes = Int((Double(seconds) / 60).rounded())
        if minutes < 60 { return "\(minutes) min" }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "\(h) hr" : "\(h) hr \(m) min"
    }

    /// "12,345".
    public static func number(_ n: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "en_US")
        return formatter.string(from: NSNumber(value: n)) ?? String(n)
    }

    /// The report for one document, as shown in the results and saved as text.
    public func report(name: String, readingSpeed: Int = TextStats.readingSpeed, speakingSpeed: Int = TextStats.speakingSpeed) -> String {
        [
            name,
            "",
            "Words: \(Self.number(words))",
            "Characters (with spaces): \(Self.number(characters))",
            "Characters (no spaces): \(Self.number(charactersNoSpaces))",
            "Sentences: \(Self.number(sentences))",
            "Paragraphs: \(Self.number(paragraphs))",
            "Lines: \(Self.number(lines))",
            "Reading time: \(Self.duration(readingSeconds(wordsPerMinute: readingSpeed))) (at \(readingSpeed) words a minute)",
            "Speaking time: \(Self.duration(speakingSeconds(wordsPerMinute: speakingSpeed))) (at \(speakingSpeed) words a minute)",
        ].joined(separator: "\n")
    }

    public static let csvHeader = ["File", "Words", "Characters", "Characters (no spaces)", "Sentences", "Paragraphs", "Lines",
                                   "Reading time (min)", "Speaking time (min)"]

    public func csvRow(name: String, readingSpeed: Int = TextStats.readingSpeed, speakingSpeed: Int = TextStats.speakingSpeed) -> [String] {
        func minutes(_ s: Int) -> String { String(format: "%.1f", Double(s) / 60) }
        return [name, String(words), String(characters), String(charactersNoSpaces), String(sentences), String(paragraphs), String(lines),
                minutes(readingSeconds(wordsPerMinute: readingSpeed)), minutes(speakingSeconds(wordsPerMinute: speakingSpeed))]
    }

    public static func + (a: TextStats, b: TextStats) -> TextStats {
        TextStats(words: a.words + b.words, characters: a.characters + b.characters,
                  charactersNoSpaces: a.charactersNoSpaces + b.charactersNoSpaces, sentences: a.sentences + b.sentences,
                  paragraphs: a.paragraphs + b.paragraphs, lines: a.lines + b.lines)
    }

    // MARK: Markdown

    /// Markdown as the words a reader sees: no heading marks, emphasis stars, link addresses,
    /// picture links, HTML tags or code fences.
    public static func plainMarkdown(_ markdown: String) -> String {
        var lines: [String] = []
        for raw in markdown.components(separatedBy: .newlines) {
            var line = raw
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") { continue }
            if trimmed.count >= 3, trimmed.allSatisfy({ "-*_= ".contains($0) }) { lines.append(""); continue }
            if trimmed.hasPrefix("|"), trimmed.allSatisfy({ "|-: ".contains($0) }) { continue }
            line = replace(line, #"^\s{0,3}#{1,6}\s+"#, "")
            line = replace(line, #"^\s*>\s?"#, "")
            line = replace(line, #"^\s*([-*+]|\d+[.)])\s+(\[[ xX]\]\s+)?"#, "")
            line = replace(line, #"!\[([^\]]*)\]\([^)]*\)"#, "$1")
            line = replace(line, #"\[([^\]]*)\]\([^)]*\)"#, "$1")
            line = replace(line, #"<[^>]+>"#, "")
            line = replace(line, #"(\*\*|__|~~|`)"#, "")
            line = replace(line, #"(?<![\w*])[*_](?=\S)|(?<=\S)[*_](?![\w*])"#, "")
            line = line.replacingOccurrences(of: "|", with: " ")
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    static func replace(_ s: String, _ pattern: String, _ template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return s }
        return regex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: template)
    }
}
