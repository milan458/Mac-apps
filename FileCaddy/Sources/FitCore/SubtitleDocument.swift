import Foundation

/// The subtitle file formats FileCaddy reads and writes.
public enum SubtitleFormat: String, Sendable, Codable, CaseIterable {
    case srt, vtt

    public var fileExtension: String { rawValue }
    public var title: String { self == .srt ? "SRT" : "WebVTT" }

    public static func of(extension ext: String) -> SubtitleFormat? {
        switch ext.lowercased() {
        case "srt": return .srt
        case "vtt", "webvtt": return .vtt
        default: return nil
        }
    }
}

/// A parsed SRT or WebVTT file that keeps everything it doesn't understand (VTT header, STYLE,
/// REGION and NOTE blocks, cue ids and cue settings), so retiming a file changes only the times.
public struct SubtitleDocument: Sendable, Equatable {
    public struct Cue: Sendable, Equatable {
        /// SRT number or VTT cue id, as written. SRT numbers are rewritten in order on output.
        public var identifier: String?
        public var start: Double
        public var end: Double
        /// Text after the end time on the timing line ("align:start position:10%").
        public var settings: String
        public var text: String

        public init(identifier: String? = nil, start: Double, end: Double, settings: String = "", text: String) {
            self.identifier = identifier
            self.start = start
            self.end = end
            self.settings = settings
            self.text = text
        }
    }

    public enum Block: Sendable, Equatable {
        case cue(Cue)
        /// Anything else, written back exactly as read (VTT header, NOTE, STYLE, REGION).
        case other(String)
    }

    public var format: SubtitleFormat
    public var blocks: [Block]

    public init(format: SubtitleFormat, blocks: [Block]) {
        self.format = format
        self.blocks = blocks
    }

    /// Just the timed text, in file order.
    public var cues: [SubtitleCue] {
        blocks.compactMap { if case .cue(let c) = $0 { return SubtitleCue(start: c.start, end: c.end, text: c.text) }; return nil }
    }

    public var cueCount: Int { blocks.reduce(0) { n, b in if case .cue = b { return n + 1 }; return n } }

    // MARK: Reading

    /// Reads subtitle bytes in UTF-8 (with or without BOM), UTF-16 with a BOM, or Windows Latin-1,
    /// the encodings subtitle files are found in.
    public static func decode(_ data: Data) -> String? {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        if let s = String(data: data, encoding: .utf8) { return s }
        return String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1)
    }

    /// Opens an .srt or .vtt file. Fails in plain English for other files or unreadable content.
    public static func read(_ url: URL) throws -> SubtitleDocument {
        guard let hint = SubtitleFormat.of(extension: url.pathExtension) else {
            throw ToolFailure("“\(url.lastPathComponent)” isn't a subtitle file.",
                              suggestion: "This tool works on .srt and .vtt subtitle files.")
        }
        let data: Data
        do { data = try Data(contentsOf: url) } catch { throw ToolFailure.unreadable(url) }
        guard let text = decode(data) else {
            throw ToolFailure("Couldn't read the text in “\(url.lastPathComponent)”.",
                              suggestion: "Save it as UTF-8 in a text editor and try again.")
        }
        do {
            return try parse(text, format: hint)
        } catch let failure as ToolFailure {
            throw ToolFailure("“\(url.lastPathComponent)”: \(failure.message)", suggestion: failure.suggestion)
        }
    }

    /// Parses SRT or WebVTT text. The format comes from the content ("WEBVTT" header) when it's
    /// clear, else from `format`. Damaged cues are skipped; no cues at all is an error.
    public static func parse(_ text: String, format hint: SubtitleFormat? = nil) throws -> SubtitleDocument {
        var s = text
        if s.hasPrefix("\u{FEFF}") { s.removeFirst() }
        s = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let trimmedStart = s.drop(while: { $0 == "\n" || $0 == " " || $0 == "\t" })
        if trimmedStart.hasPrefix("WEBVTT") { return try parseBlocks(s, format: .vtt) }
        // A .vtt without its header is still read as VTT (and gets the header back when written).
        return try parseBlocks(s, format: hint == .vtt ? .vtt : .srt)
    }

    private static func splitBlocks(_ s: String) -> [[String]] {
        var blocks: [[String]] = []
        var current: [String] = []
        for line in s.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                if !current.isEmpty { blocks.append(current); current = [] }
            } else {
                current.append(String(line))
            }
        }
        if !current.isEmpty { blocks.append(current) }
        return blocks
    }

    private static func parseBlocks(_ s: String, format: SubtitleFormat) throws -> SubtitleDocument {
        var raw = splitBlocks(s)
        var blocks: [Block] = []
        if format == .vtt, let first = raw.first, first[0].hasPrefix("WEBVTT") {
            blocks.append(.other(first.joined(separator: "\n")))
            raw.removeFirst()
        }
        var skipped = 0
        for lines in raw {
            if format == .vtt, let head = lines.first?.trimmingCharacters(in: .whitespaces),
               head == "NOTE" || head.hasPrefix("NOTE ") || head == "STYLE" || head == "REGION" {
                blocks.append(.other(lines.joined(separator: "\n")))
                continue
            }
            guard let timingIndex = lines.prefix(2).firstIndex(where: { $0.contains("-->") }) else {
                // SRT text that had a blank line inside it: keep it with the cue before.
                let loneNumber = lines.count == 1 && lines[0].trimmingCharacters(in: .whitespaces).allSatisfy(\.isNumber)
                if format == .srt, !loneNumber, case .cue(var last)? = blocks.last {
                    last.text += "\n\n" + lines.joined(separator: "\n")
                    blocks[blocks.count - 1] = .cue(last)
                } else if format == .vtt {
                    blocks.append(.other(lines.joined(separator: "\n")))
                } else {
                    skipped += 1
                }
                continue
            }
            guard let timing = parseTimingLine(lines[timingIndex]) else { skipped += 1; continue }
            let id = timingIndex == 1 ? lines[0].trimmingCharacters(in: .whitespaces) : nil
            let text = lines.dropFirst(timingIndex + 1).joined(separator: "\n")
            blocks.append(.cue(Cue(identifier: id, start: timing.start, end: timing.end, settings: timing.settings, text: text)))
        }
        let doc = SubtitleDocument(format: format, blocks: blocks)
        guard doc.cueCount > 0 else {
            throw ToolFailure(skipped > 0 ? "None of its subtitle times could be read." : "It has no subtitles in it.",
                              suggestion: "Check it opens in a text editor and has lines like 00:00:01,000 --> 00:00:03,000.")
        }
        return doc
    }

    static func parseTimingLine(_ line: String) -> (start: Double, end: Double, settings: String)? {
        let parts = line.components(separatedBy: "-->")
        guard parts.count == 2 else { return nil }
        let rest = parts[1].trimmingCharacters(in: .whitespaces)
        let endText = rest.prefix(while: { !$0.isWhitespace })
        let settings = rest.dropFirst(endText.count).trimmingCharacters(in: .whitespaces)
        guard let start = Subtitles.parseStamp(parts[0]), let end = Subtitles.parseStamp(String(endText)) else { return nil }
        return (start, max(start, end), settings)
    }

    // MARK: Writing

    /// The document in its own format, with everything it was read with kept.
    public func rendered() -> String {
        switch format {
        case .srt:
            var n = 0
            return blocks.compactMap { block -> String? in
                guard case .cue(let c) = block else { return nil }
                n += 1
                let timing = "\(Subtitles.stamp(c.start, separator: ",")) --> \(Subtitles.stamp(c.end, separator: ","))"
                return "\(n)\n\(c.settings.isEmpty ? timing : timing + " " + c.settings)\n\(c.text)\n"
            }.joined(separator: "\n")
        case .vtt:
            var parts: [String] = []
            var hasHeader = false
            if case .other(let first)? = blocks.first { hasHeader = first.hasPrefix("WEBVTT") }
            if !hasHeader { parts.append("WEBVTT") }
            for block in blocks {
                switch block {
                case .other(let text):
                    parts.append(text)
                case .cue(let c):
                    var lines: [String] = []
                    if let id = c.identifier, !id.isEmpty { lines.append(id) }
                    let timing = "\(Subtitles.stamp(c.start, separator: ".")) --> \(Subtitles.stamp(c.end, separator: "."))"
                    lines.append(c.settings.isEmpty ? timing : timing + " " + c.settings)
                    lines.append(c.text)
                    parts.append(lines.joined(separator: "\n"))
                }
            }
            return parts.joined(separator: "\n\n") + "\n"
        }
    }

    /// The cues written as `target`, with tags the target can't show removed. VTT header,
    /// styles and notes are left out when writing SRT.
    public func converted(to target: SubtitleFormat) -> String {
        if target == format { return rendered() }
        switch target {
        case .srt:
            return Subtitles.srt(cues.map { SubtitleCue(start: $0.start, end: $0.end, text: SubtitleText.forSRT($0.text)) })
        case .vtt:
            return Subtitles.vtt(cues.map { SubtitleCue(start: $0.start, end: $0.end, text: SubtitleText.forVTT($0.text)) })
        }
    }

    /// Readable text without times or tags: one line per cue, repeated lines (rolling captions) once.
    public func plainText() -> String {
        var lines: [String] = []
        for cue in cues {
            let line = SubtitleText.plain(cue.text)
            if line.isEmpty || line == lines.last { continue }
            lines.append(line)
        }
        return lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n")
    }
}

extension Subtitles {
    /// "00:01:02,500", "01:02.5", "1:02:03.25" → seconds. Hours are optional; "," or "." before
    /// the fraction.
    public static func parseStamp(_ text: String) -> Double? {
        let s = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        let parts = s.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2 || parts.count == 3 else { return nil }
        var total = 0.0
        for (i, part) in parts.enumerated() {
            let last = i == parts.count - 1
            guard !part.isEmpty, part.allSatisfy({ $0.isNumber || (last && $0 == ".") }), let v = Double(part) else { return nil }
            if i > 0 && v >= 60 { return nil }
            total = total * 60 + v
        }
        return total
    }
}

/// Cleaning cue text for each output.
public enum SubtitleText {
    /// SRT shows <i>, <b>, <u> and <font>; VTT voice/class tags and inline times are removed.
    public static func forSRT(_ text: String) -> String {
        decodeEntities(removeTags(text, keeping: ["i", "b", "u"]))
    }

    /// VTT shows <i>, <b>, <u> (and its own tags); SRT <font> and {\an8}-style tags are removed and
    /// bare "&" and "<" are escaped as VTT requires.
    public static func forVTT(_ text: String) -> String {
        let cleaned = removeTags(removeBraceTags(text), keeping: ["i", "b", "u", "c", "v", "lang", "ruby", "rt"])
        return escapeForVTT(cleaned)
    }

    /// No tags, no entities, one line.
    public static func plain(_ text: String) -> String {
        let noTags = decodeEntities(removeTags(removeBraceTags(text), keeping: []))
        return noTags.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// Removes <tag …> and </tag> except the named ones; also VTT inline times like <00:01.500>.
    static func removeTags(_ text: String, keeping kept: Set<String>) -> String {
        var out = ""
        var i = text.startIndex
        while i < text.endIndex {
            if text[i] == "<", let close = text[i...].firstIndex(of: ">") {
                let inner = text[text.index(after: i)..<close]
                let name = inner.drop(while: { $0 == "/" }).prefix(while: { $0.isLetter || $0.isNumber })
                let looksLikeTag = !name.isEmpty || inner.first?.isNumber == true
                if looksLikeTag && !inner.contains("<") {
                    let base = name.split(separator: ".").first.map { String($0).lowercased() } ?? ""
                    if !name.isEmpty && kept.contains(base) && !(inner.first?.isNumber ?? false) {
                        out += text[i...close]
                    }
                    i = text.index(after: close)
                    continue
                }
            }
            out.append(text[i])
            i = text.index(after: i)
        }
        return out
    }

    /// Removes SSA/ASS override tags some SRT files carry ("{\an8}", "{\i1}").
    static func removeBraceTags(_ text: String) -> String {
        var out = ""
        var i = text.startIndex
        while i < text.endIndex {
            if text[i] == "{", text.index(after: i) < text.endIndex, text[text.index(after: i)] == "\\",
               let close = text[i...].firstIndex(of: "}") {
                i = text.index(after: close)
                continue
            }
            out.append(text[i])
            i = text.index(after: i)
        }
        return out
    }

    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        return text.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&lrm;", with: "")
            .replacingOccurrences(of: "&rlm;", with: "")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    /// Escapes "&" that doesn't start an entity, and "<" that doesn't start a tag.
    static func escapeForVTT(_ text: String) -> String {
        var out = ""
        var i = text.startIndex
        while i < text.endIndex {
            let ch = text[i]
            if ch == "&" {
                let rest = text[text.index(after: i)...]
                let entity = rest.prefix(while: { $0.isLetter || $0.isNumber || $0 == "#" })
                let isEntity = !entity.isEmpty && rest.dropFirst(entity.count).first == ";"
                out += isEntity ? "&" : "&amp;"
            } else if ch == "<" {
                let rest = text[text.index(after: i)...]
                let isTag = rest.contains(">") && (rest.first.map { $0.isLetter || $0 == "/" || $0.isNumber } ?? false)
                out += isTag ? "<" : "&lt;"
            } else {
                out.append(ch)
            }
            i = text.index(after: i)
        }
        return out
    }
}
