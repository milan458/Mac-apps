import Foundation

/// Translating SRT and WebVTT files cue by cue (Translate Subtitles). This part decides what text
/// is sent to the translator and how the answers go back, so the times, cue ids, settings, styles
/// and notes stay exactly as they were. The translating itself is Apple's (FitTools).
public enum SubtitleTranslation {
    /// The languages Apple's on-device translation offers, by identifier.
    public static let languages: [(id: String, name: String)] = [
        ("ar", "Arabic"), ("zh-Hans", "Chinese (Simplified)"), ("zh-Hant", "Chinese (Traditional)"), ("nl", "Dutch"),
        ("en", "English"), ("fr", "French"), ("de", "German"), ("hi", "Hindi"), ("id", "Indonesian"), ("it", "Italian"),
        ("ja", "Japanese"), ("ko", "Korean"), ("pl", "Polish"), ("pt", "Portuguese"), ("ru", "Russian"), ("es", "Spanish"),
        ("th", "Thai"), ("tr", "Turkish"), ("uk", "Ukrainian"), ("vi", "Vietnamese"),
    ]

    /// "French", "fr", "FR", "fr_FR", "pt-BR" → a language identifier ("fr", "pt-BR"). nil when it
    /// doesn't look like a language.
    public static func languageID(_ text: String) -> String? {
        let s = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "_", with: "-")
        guard !s.isEmpty else { return nil }
        if let match = languages.first(where: { $0.id.caseInsensitiveCompare(s) == .orderedSame || $0.name.caseInsensitiveCompare(s) == .orderedSame }) {
            return match.id
        }
        if s.lowercased() == "chinese" { return "zh-Hans" }
        let parts = s.split(separator: "-").map(String.init)
        guard let first = parts.first, (2...3).contains(first.count), first.allSatisfy({ $0.isASCII && $0.isLetter }),
              parts.dropFirst().allSatisfy({ (2...4).contains($0.count) && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } }) else {
            return nil
        }
        return ([first.lowercased()] + parts.dropFirst().map { $0.count == 4 ? $0.prefix(1).uppercased() + $0.dropFirst().lowercased() : $0.uppercased() })
            .joined(separator: "-")
    }

    /// "French" for "fr"; the identifier itself when it isn't in the list.
    public static func languageName(_ id: String) -> String {
        languages.first { $0.id.caseInsensitiveCompare(id) == .orderedSame }?.name
            ?? languages.first { $0.id == id.split(separator: "-").first.map(String.init) }?.name
            ?? id
    }

    /// Whether two identifiers name the same language ("en" and "en-GB" do; "zh-Hans" and "zh-Hant" don't).
    public static func sameLanguage(_ a: String, _ b: String) -> Bool {
        let x = a.lowercased(), y = b.lowercased()
        if x == y { return true }
        let xs = x.split(separator: "-"), ys = y.split(separator: "-")
        guard xs.first == ys.first else { return false }
        if xs.first == "zh" { return (xs.count > 1 ? xs[1] : "hans") == (ys.count > 1 ? ys[1] : "hans") }
        return xs.count == 1 || ys.count == 1
    }

    /// "Film.en.srt" translated to French → "Film.fr.srt": a language code already at the end of
    /// the name is replaced, so players still pick the file up as that language's subtitles.
    public static func outputName(for fileName: String, target: String) -> String {
        let ns = fileName as NSString
        let ext = ns.pathExtension
        var base = ns.deletingPathExtension
        let lastDot = (base as NSString).pathExtension
        if !lastDot.isEmpty, looksLikeLanguageTag(lastDot) {
            base = (base as NSString).deletingPathExtension
        }
        return "\(base).\(target)" + (ext.isEmpty ? "" : ".\(ext)")
    }

    static func looksLikeLanguageTag(_ s: String) -> Bool {
        let parts = s.split(separator: "-", omittingEmptySubsequences: false)
        guard let first = parts.first, (2...3).contains(first.count), first.allSatisfy({ $0.isASCII && $0.isLetter }) else { return false }
        return parts.count <= 3 && parts.dropFirst().allSatisfy { (2...4).contains($0.count) && $0.allSatisfy { $0.isASCII && $0.isLetter } }
    }

    // MARK: Planning

    /// What each cue needs translated, and how to put it back.
    struct CuePlan: Equatable {
        /// Indexes into `Plan.texts`, one per piece (one for most cues, one per line for dialogue).
        var pieces: [Int]
        /// "- " dialogue lines, each translated on its own.
        var dialogue: Bool
        /// The whole cue was in <i>…</i>.
        var italic: Bool
        /// A leading position tag such as {\an8}, kept as it was.
        var prefix: String
        var lineCount: Int
    }

    public struct Plan: Sendable {
        public let document: SubtitleDocument
        /// The distinct pieces of text to translate, in file order.
        public let texts: [String]
        let cues: [Int: CuePlan]

        /// Cues that are only music notes, dots or numbers, left as they are.
        public var untouchedCount: Int { document.cueCount - cues.count }
    }

    public static func plan(_ document: SubtitleDocument) -> Plan {
        var texts: [String] = []
        var index: [String: Int] = [:]
        var cues: [Int: CuePlan] = [:]
        func piece(_ s: String) -> Int {
            if let i = index[s] { return i }
            texts.append(s)
            index[s] = texts.count - 1
            return texts.count - 1
        }
        for (b, block) in document.blocks.enumerated() {
            guard case .cue(let cue) = block else { continue }
            var raw = cue.text.trimmingCharacters(in: .whitespacesAndNewlines)
            var prefix = ""
            if raw.hasPrefix("{\\"), let close = raw.firstIndex(of: "}") {
                prefix = String(raw[...close])
                raw = String(raw[raw.index(after: close)...])
            }
            let lower = raw.lowercased()
            let italic = lower.hasPrefix("<i>") && lower.hasSuffix("</i>")
            let lines = raw.split(separator: "\n").map { SubtitleText.plain(String($0)) }.filter { !$0.isEmpty }
            guard lines.contains(where: { $0.contains(where: \.isLetter) }) else { continue }
            let dialogue = lines.count >= 2 && lines.allSatisfy { $0.hasPrefix("-") || $0.hasPrefix("–") }
            let pieces: [Int]
            if dialogue {
                pieces = lines.map { line in
                    piece(String(line.drop(while: { $0 == "-" || $0 == "–" })).trimmingCharacters(in: .whitespaces))
                }
            } else {
                pieces = [piece(lines.joined(separator: " "))]
            }
            cues[b] = CuePlan(pieces: pieces, dialogue: dialogue, italic: italic, prefix: prefix, lineCount: lines.count)
        }
        return Plan(document: document, texts: texts, cues: cues)
    }

    /// The document with each planned cue's text replaced by its translation (`translations[i]`
    /// for `plan.texts[i]`). Lines are re-broken to the cue's shape: two lines stay two lines, and
    /// a line that grew too long is split.
    public static func apply(_ translations: [String], to plan: Plan, lineLength: Int = 42) -> SubtitleDocument {
        var doc = plan.document
        for (b, cuePlan) in plan.cues {
            guard case .cue(var cue) = doc.blocks[b] else { continue }
            func translated(_ i: Int) -> String {
                let t = i < translations.count ? translations[i] : plan.texts[i]
                let clean = t.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
                return clean.isEmpty ? plan.texts[i] : clean
            }
            var lines: [String]
            if cuePlan.dialogue {
                lines = cuePlan.pieces.map { "- " + translated($0) }
            } else {
                lines = balancedLines(translated(cuePlan.pieces[0]), lines: cuePlan.lineCount, lineLength: lineLength)
            }
            if doc.format == .vtt { lines = lines.map(SubtitleText.escapeForVTT) }
            var text = lines.joined(separator: "\n")
            if cuePlan.italic { text = "<i>\(text)</i>" }
            cue.text = cuePlan.prefix + text
            doc.blocks[b] = .cue(cue)
        }
        return doc
    }

    /// Breaks a translation like the cue it replaces: a two-line cue stays on two lines (split near
    /// the middle) unless the translation is short, and a line that grew too long is split.
    public static func balancedLines(_ text: String, lines: Int, lineLength: Int) -> [String] {
        let width = lines >= 2 && text.count >= 16 ? min(lineLength, text.count - 1) : lineLength
        return Transcript.wrap(text, lineLength: width).components(separatedBy: "\n")
    }
}
