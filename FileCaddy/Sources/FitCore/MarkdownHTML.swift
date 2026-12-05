import Foundation

/// Turns Markdown into HTML: CommonMark blocks and inlines (headings, lists, quotes, code, links,
/// images, emphasis) plus GitHub's tables, task lists, strike-through and bare links. Raw HTML in
/// the file is passed through. Our own, small parser; it covers what notes and READMEs use rather
/// than every corner of the spec.
public struct MarkdownHTML {
    /// Rewrites an image address (for example a local picture into a data: address). nil keeps it;
    /// an empty string leaves the picture out and shows its description instead.
    public var imageSource: ((String) -> String?)?

    public init(imageSource: ((String) -> String?)? = nil) {
        self.imageSource = imageSource
    }

    /// The HTML for the document's body.
    public func html(_ markdown: String) -> String {
        let doc = Self.prepare(markdown)
        var renderer = Renderer(references: doc.references, imageSource: imageSource)
        return renderer.blocks(doc.lines)
    }

    /// The title: front matter `title:`, else the first heading, else nil.
    public static func title(of markdown: String) -> String? {
        let doc = prepare(markdown)
        if let t = doc.frontTitle, !t.isEmpty { return t }
        var inFence: String?
        for (k, line) in doc.lines.enumerated() {
            let t = line.trimmingCharacters(in: .whitespaces)
            if let fence = inFence {
                if t.hasPrefix(fence) { inFence = nil }
                continue
            }
            if t.hasPrefix("```") || t.hasPrefix("~~~") { inFence = String(t.prefix(3)); continue }
            if t.hasPrefix("#") {
                let hashes = t.prefix { $0 == "#" }.count
                if hashes <= 6, t.dropFirst(hashes).first == " " {
                    let text = Renderer.stripClosingHashes(String(t.dropFirst(hashes)))
                    return Renderer.plainText(text).nilIfEmpty
                }
            }
            if k + 1 < doc.lines.count, !t.isEmpty {
                let next = doc.lines[k + 1].trimmingCharacters(in: .whitespaces)
                if !next.isEmpty, next.allSatisfy({ $0 == "=" }) { return Renderer.plainText(t).nilIfEmpty }
            }
        }
        return nil
    }

    // MARK: Preparing

    struct Prepared {
        var lines: [String]
        var references: [String: (url: String, title: String?)]
        var frontTitle: String?
    }

    static func prepare(_ markdown: String) -> Prepared {
        var text = markdown.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { expandTabs(String($0)) }
        var frontTitle: String?
        // YAML front matter: dropped, but its title is used.
        if lines.first?.trimmingCharacters(in: .whitespaces) == "---",
           let end = lines.dropFirst().prefix(200).firstIndex(where: { ["---", "..."].contains($0.trimmingCharacters(in: .whitespaces)) }) {
            for line in lines[1..<end] where line.lowercased().hasPrefix("title:") {
                var v = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                if v.count >= 2, let f = v.first, f == "\"" || f == "'", v.last == f { v = String(v.dropFirst().dropLast()) }
                frontTitle = v
            }
            lines.removeSubrange(0...end)
        }
        // Link reference definitions, outside code.
        var references: [String: (url: String, title: String?)] = [:]
        var kept: [String] = []
        var fence: String?
        for line in lines {
            let t = line.trimmingCharacters(in: .whitespaces)
            if let f = fence {
                if t.hasPrefix(f) { fence = nil }
                kept.append(line)
                continue
            }
            if t.hasPrefix("```") || t.hasPrefix("~~~") { fence = String(t.prefix(3)); kept.append(line); continue }
            if leadingSpaces(line) < 4, let def = referenceDefinition(t) {
                references[def.label] = (def.url, def.title)
                continue
            }
            kept.append(line)
        }
        return Prepared(lines: kept, references: references, frontTitle: frontTitle)
    }

    static func referenceDefinition(_ line: String) -> (label: String, url: String, title: String?)? {
        guard line.hasPrefix("["), !line.hasPrefix("[^"), let close = line.range(of: "]:") else { return nil }
        let label = normalizeLabel(String(line[line.index(after: line.startIndex)..<close.lowerBound]))
        guard !label.isEmpty else { return nil }
        var rest = line[close.upperBound...].trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty else { return nil }
        var url: String
        if rest.hasPrefix("<"), let end = rest.firstIndex(of: ">") {
            url = String(rest[rest.index(after: rest.startIndex)..<end])
            rest = String(rest[rest.index(after: end)...]).trimmingCharacters(in: .whitespaces)
        } else {
            let end = rest.firstIndex(of: " ") ?? rest.endIndex
            url = String(rest[..<end])
            rest = String(rest[end...]).trimmingCharacters(in: .whitespaces)
        }
        var title: String?
        if let f = rest.first, f == "\"" || f == "'" || f == "(", rest.count >= 2 {
            title = String(rest.dropFirst().dropLast())
        } else if !rest.isEmpty {
            return nil
        }
        url = url.trimmingCharacters(in: .whitespaces)
        return (label, url, title)
    }

    static func normalizeLabel(_ s: String) -> String {
        s.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    static func expandTabs(_ line: String) -> String {
        guard line.contains("\t") else { return line }
        var out = ""
        var col = 0
        var leading = true
        for ch in line {
            if ch == "\t" && leading {
                let n = 4 - col % 4
                out += String(repeating: " ", count: n)
                col += n
            } else {
                if ch != " " { leading = false }
                out.append(ch)
                col += 1
            }
        }
        return out
    }

    static func leadingSpaces(_ line: String) -> Int { line.prefix { $0 == " " }.count }

    /// The page around the body: a clean, print-ready style. `style` is "sans", "serif" or
    /// "office" (named fonts only: Word doesn't know the system font).
    public static func document(body: String, title: String, style: String = "sans") -> String {
        let font: String
        switch style {
        case "serif": font = "\"Iowan Old Style\", \"Charter\", Georgia, \"Times New Roman\", serif"
        case "office": font = "\"Helvetica Neue\", Helvetica, Arial, sans-serif"
        default: font = "-apple-system, BlinkMacSystemFont, \"Helvetica Neue\", Helvetica, Arial, sans-serif"
        }
        return """
        <!doctype html>
        <html><head><meta charset="utf-8"><title>\(PackageXML.escape(title))</title>
        <style>
        :root { color-scheme: light; }
        html { -webkit-text-size-adjust: 100%; }
        body { margin: 0; padding: 0; font: 15px/1.6 \(font); color: #1d1d1f; background: #fff; overflow-wrap: break-word; }
        h1, h2, h3, h4, h5, h6 { line-height: 1.25; margin: 1.5em 0 .6em; font-weight: 650; color: #111; }
        h1 { font-size: 2em; padding-bottom: .3em; border-bottom: 1px solid #e3e3e8; }
        h2 { font-size: 1.5em; padding-bottom: .25em; border-bottom: 1px solid #ececf0; }
        h3 { font-size: 1.25em; } h4 { font-size: 1.05em; } h5, h6 { font-size: .95em; color: #555; }
        body > :first-child { margin-top: 0; }
        p, ul, ol, dl, blockquote, pre, table, figure { margin: 0 0 1em; }
        ul, ol { padding-left: 1.8em; } li { margin: .2em 0; } li > p { margin: .35em 0; }
        li > ul, li > ol { margin: .2em 0; }
        ul.tasks { list-style: none; padding-left: 1.4em; } li.task > input { margin: 0 .5em 0 -1.4em; vertical-align: middle; }
        a { color: #0a63c9; text-decoration: none; }
        strong { font-weight: 650; }
        code, kbd, samp { font-family: "SF Mono", Menlo, Consolas, monospace; font-size: .86em; }
        :not(pre) > code { background: #f2f2f5; border-radius: 4px; padding: .12em .36em; }
        pre { background: #f6f6f8; border: 1px solid #e6e6eb; border-radius: 8px; padding: 12px 14px; line-height: 1.45;
              white-space: pre-wrap; overflow-wrap: anywhere; }
        pre code { font-size: .84em; }
        blockquote { margin-left: 0; padding: .1em 1em; color: #4a4a50; border-left: 4px solid #d5d5dd; }
        table { border-collapse: collapse; max-width: 100%; font-size: .94em; }
        th, td { border: 1px solid #d9d9e0; padding: 6px 10px; vertical-align: top; }
        th { background: #f3f3f6; font-weight: 600; }
        tbody tr:nth-child(even) td { background: #fafafc; }
        img { max-width: 100%; height: auto; }
        hr { border: 0; border-top: 1px solid #dedee4; margin: 1.8em 0; }
        del { color: #6e6e73; }
        </style></head>
        <body>
        \(body)
        </body></html>
        """
    }
}

// MARK: - Blocks

private struct Renderer {
    let references: [String: (url: String, title: String?)]
    let imageSource: ((String) -> String?)?
    var usedIDs: [String: Int] = [:]

    init(references: [String: (url: String, title: String?)], imageSource: ((String) -> String?)?) {
        self.references = references
        self.imageSource = imageSource
    }

    static let htmlBlockTags: Set<String> = [
        "address", "article", "aside", "blockquote", "center", "details", "dialog", "div", "dl", "fieldset", "figcaption",
        "figure", "footer", "form", "h1", "h2", "h3", "h4", "h5", "h6", "header", "hr", "iframe", "img", "main", "nav", "ol",
        "p", "picture", "pre", "section", "summary", "table", "ul", "video", "audio", "br", "style", "svg",
    ]

    mutating func blocks(_ lines: [String]) -> String {
        var out: [String] = []
        var para: [String] = []
        var i = 0

        func flush(_ out: inout [String], _ renderer: inout Renderer) {
            guard !para.isEmpty else { return }
            out.append("<p>" + renderer.inline(para.joined(separator: "\n")) + "</p>")
            para = []
        }

        while i < lines.count {
            let line = lines[i]
            let indent = MarkdownHTML.leadingSpaces(line)
            let t = String(line.dropFirst(min(indent, 3)))
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty { flush(&out, &self); i += 1; continue }

            // Indented code (not inside a paragraph).
            if indent >= 4 && para.isEmpty {
                var code: [String] = []
                while i < lines.count {
                    let l = lines[i]
                    if l.trimmingCharacters(in: .whitespaces).isEmpty { code.append(""); i += 1; continue }
                    guard MarkdownHTML.leadingSpaces(l) >= 4 else { break }
                    code.append(String(l.dropFirst(4)))
                    i += 1
                }
                while code.last == "" { code.removeLast() }
                out.append("<pre><code>" + PackageXML.escape(code.joined(separator: "\n")) + "\n</code></pre>")
                continue
            }
            if indent < 4, let fence = Self.fenceOpening(t) {
                flush(&out, &self)
                i += 1
                var code: [String] = []
                while i < lines.count {
                    let l = lines[i]
                    let lt = String(l.dropFirst(min(MarkdownHTML.leadingSpaces(l), 3)))
                    if lt.hasPrefix(String(repeating: String(fence.char), count: fence.length)),
                       lt.trimmingCharacters(in: .whitespaces).allSatisfy({ $0 == fence.char }) { i += 1; break }
                    code.append(String(l.dropFirst(min(MarkdownHTML.leadingSpaces(l), indent))))
                    i += 1
                }
                let lang = fence.info.split(separator: " ").first.map(String.init) ?? ""
                let cls = lang.isEmpty ? "" : " class=\"language-\(PackageXML.escape(lang))\""
                out.append("<pre><code\(cls)>" + PackageXML.escape(code.joined(separator: "\n")) + (code.isEmpty ? "" : "\n") + "</code></pre>")
                continue
            }
            // Setext heading underline.
            if !para.isEmpty, indent < 4, !trimmed.isEmpty, trimmed.allSatisfy({ $0 == "=" }) || trimmed.allSatisfy({ $0 == "-" }) {
                let level = trimmed.first == "=" ? 1 : 2
                let text = para.joined(separator: "\n")
                para = []
                out.append(heading(level, text))
                i += 1
                continue
            }
            if indent < 4, Self.isThematicBreak(t) { flush(&out, &self); out.append("<hr>"); i += 1; continue }
            if indent < 4, t.hasPrefix("#") {
                let hashes = t.prefix { $0 == "#" }.count
                let after = t.dropFirst(hashes)
                if hashes <= 6, after.isEmpty || after.first == " " {
                    flush(&out, &self)
                    out.append(heading(hashes, Self.stripClosingHashes(String(after))))
                    i += 1
                    continue
                }
            }
            if indent < 4, t.hasPrefix(">") {
                flush(&out, &self)
                var inner: [String] = []
                while i < lines.count {
                    let l = lines[i]
                    let li = MarkdownHTML.leadingSpaces(l)
                    let lt = String(l.dropFirst(min(li, 3)))
                    if li < 4, lt.hasPrefix(">") {
                        var rest = String(lt.dropFirst())
                        if rest.hasPrefix(" ") { rest.removeFirst() }
                        inner.append(rest)
                        i += 1
                    } else if !l.trimmingCharacters(in: .whitespaces).isEmpty, let last = inner.last,
                              !last.trimmingCharacters(in: .whitespaces).isEmpty, !Self.startsBlock(l) {
                        inner.append(l) // lazy continuation of a quoted paragraph
                        i += 1
                    } else {
                        break
                    }
                }
                out.append("<blockquote>\n" + blocks(inner) + "\n</blockquote>")
                continue
            }
            if indent < 4, t.contains("|"), i + 1 < lines.count, let aligns = Self.tableDelimiter(lines[i + 1]) {
                let header = Self.cells(t)
                if header.count == aligns.count {
                    flush(&out, &self)
                    var rows: [[String]] = []
                    i += 2
                    while i < lines.count {
                        let l = lines[i]
                        let lt = l.trimmingCharacters(in: .whitespaces)
                        if lt.isEmpty || Self.startsBlock(l) && !lt.hasPrefix("|") { break }
                        rows.append(Self.cells(lt))
                        i += 1
                    }
                    out.append(table(header: header, aligns: aligns, rows: rows))
                    continue
                }
            }
            if indent < 4, let marker = Self.listMarker(t), para.isEmpty || marker.canInterrupt {
                flush(&out, &self)
                out.append(list(lines, from: &i))
                continue
            }
            if indent < 4, para.isEmpty, Self.isHTMLBlockStart(t) {
                var raw: [String] = []
                while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).isEmpty {
                    raw.append(lines[i])
                    i += 1
                }
                out.append(raw.joined(separator: "\n"))
                continue
            }
            para.append(trimmed.isEmpty ? line : String(line.drop { $0 == " " }))
            i += 1
        }
        flush(&out, &self)
        return out.joined(separator: "\n")
    }

    mutating func heading(_ level: Int, _ text: String) -> String {
        let html = inline(text.trimmingCharacters(in: .whitespaces))
        var slug = Self.plainText(text).lowercased().map { $0.isLetter || $0.isNumber ? String($0) : ($0 == " " || $0 == "-" ? "-" : "") }.joined()
        if slug.isEmpty { slug = "section" }
        let n = usedIDs[slug, default: 0]
        usedIDs[slug] = n + 1
        if n > 0 { slug += "-\(n)" }
        return "<h\(level) id=\"\(PackageXML.escape(slug))\">\(html)</h\(level)>"
    }

    static func stripClosingHashes(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespaces)
        if t.allSatisfy({ $0 == "#" }) { return "" }
        if t.hasSuffix("#") {
            let stripped = t.reversed().drop { $0 == "#" }
            if stripped.first == " " { t = String(stripped.reversed()).trimmingCharacters(in: .whitespaces) }
        }
        return t
    }

    /// Text with Markdown punctuation removed, for titles and anchors.
    static func plainText(_ s: String) -> String {
        var out = ""
        var skipLink = false
        var k = s.startIndex
        while k < s.endIndex {
            let ch = s[k]
            if ch == "]", s.index(after: k) < s.endIndex, s[s.index(after: k)] == "(" { skipLink = true }
            if skipLink {
                if ch == ")" { skipLink = false }
                k = s.index(after: k)
                continue
            }
            if !"*_`[]!#~\\".contains(ch) { out.append(ch) }
            k = s.index(after: k)
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    static func fenceOpening(_ t: String) -> (char: Character, length: Int, info: String)? {
        guard let c = t.first, c == "`" || c == "~" else { return nil }
        let n = t.prefix { $0 == c }.count
        guard n >= 3 else { return nil }
        let info = t.dropFirst(n).trimmingCharacters(in: .whitespaces)
        if c == "`" && info.contains("`") { return nil }
        return (c, n, info)
    }

    static func isThematicBreak(_ t: String) -> Bool {
        let chars = t.filter { $0 != " " }
        guard chars.count >= 3, let c = chars.first, c == "-" || c == "*" || c == "_" else { return false }
        return chars.allSatisfy { $0 == c }
    }

    struct ListMarker {
        let ordered: Bool
        let bullet: Character
        let start: Int
        let width: Int
        var canInterrupt: Bool { (!ordered || start == 1) && !contentEmpty }
        let contentEmpty: Bool
    }

    static func listMarker(_ t: String) -> ListMarker? {
        if let c = t.first, c == "-" || c == "*" || c == "+" {
            let rest = t.dropFirst()
            guard rest.isEmpty || rest.first == " " else { return nil }
            return ListMarker(ordered: false, bullet: c, start: 0, width: 1, contentEmpty: rest.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        let digits = t.prefix { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty, digits.count <= 9 else { return nil }
        let rest = t.dropFirst(digits.count)
        guard let d = rest.first, d == "." || d == ")" else { return nil }
        let after = rest.dropFirst()
        guard after.isEmpty || after.first == " " else { return nil }
        return ListMarker(ordered: true, bullet: d, start: Int(digits) ?? 1, width: digits.count + 1,
                          contentEmpty: after.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    static func startsBlock(_ line: String) -> Bool {
        let indent = MarkdownHTML.leadingSpaces(line)
        guard indent < 4 else { return false }
        let t = String(line.dropFirst(indent))
        return t.hasPrefix("#") || t.hasPrefix(">") || fenceOpening(t) != nil || isThematicBreak(t) || listMarker(t) != nil
    }

    static func isHTMLBlockStart(_ t: String) -> Bool {
        guard t.hasPrefix("<") else { return false }
        if t.hasPrefix("<!--") { return true }
        var name = t.dropFirst()
        if name.hasPrefix("/") { name = name.dropFirst() }
        let tag = name.prefix { $0.isLetter || $0.isNumber }.lowercased()
        guard htmlBlockTags.contains(tag) else { return false }
        let after = name.dropFirst(tag.count).first
        return after == nil || after == ">" || after == " " || after == "/"
    }

    // MARK: Lists

    mutating func list(_ lines: [String], from i: inout Int) -> String {
        let firstIndent = MarkdownHTML.leadingSpaces(lines[i])
        guard let first = Self.listMarker(String(lines[i].dropFirst(firstIndent))) else { return "" }
        var items: [[String]] = []
        var loose = false
        var sawBlankBetween = false

        while i < lines.count {
            let line = lines[i]
            let indent = MarkdownHTML.leadingSpaces(line)
            let t = String(line.dropFirst(indent))
            guard indent < firstIndent + 4 || items.isEmpty, let m = Self.listMarker(t), m.ordered == first.ordered,
                  m.bullet == first.bullet, indent < 4 + firstIndent else { break }
            if sawBlankBetween { loose = true }
            // Where the item's content starts: after the marker and 1 to 4 spaces.
            let afterMarker = t.dropFirst(m.width)
            let spaces = afterMarker.prefix { $0 == " " }.count
            let pad = (spaces >= 1 && spaces <= 4 && !m.contentEmpty) ? spaces : 1
            let contentIndent = indent + m.width + pad
            var body: [String] = [m.contentEmpty ? "" : String(afterMarker.dropFirst(pad))]
            i += 1
            var blankRun = false
            while i < lines.count {
                let l = lines[i]
                if l.trimmingCharacters(in: .whitespaces).isEmpty {
                    body.append("")
                    blankRun = true
                    i += 1
                    continue
                }
                let li = MarkdownHTML.leadingSpaces(l)
                if li >= contentIndent {
                    if blankRun, body.count > 1 { loose = loose || body.dropLast().contains("") }
                    body.append(String(l.dropFirst(contentIndent)))
                    blankRun = false
                    i += 1
                } else if !blankRun, !Self.startsBlock(l), li < contentIndent {
                    body.append(l.trimmingCharacters(in: .whitespaces)) // lazy continuation
                    i += 1
                } else {
                    break
                }
            }
            sawBlankBetween = false
            while body.last == "" { body.removeLast(); sawBlankBetween = true }
            if body.dropFirst().contains("") && Self.hasBlankBetweenBlocks(body) { loose = true }
            items.append(body)
            if sawBlankBetween, i < lines.count {
                let next = lines[i]
                let ni = MarkdownHTML.leadingSpaces(next)
                if ni >= 4 + firstIndent || Self.listMarker(String(next.dropFirst(ni))) == nil { break }
            }
        }

        let isTasks = !first.ordered && items.contains { Self.taskState($0.first ?? "") != nil }
        var html = first.ordered ? (first.start == 1 ? "<ol>" : "<ol start=\"\(first.start)\">") : (isTasks ? "<ul class=\"tasks\">" : "<ul>")
        for var body in items {
            var prefix = ""
            var cls = ""
            if !first.ordered, let done = Self.taskState(body[0]) {
                body[0] = String(body[0].dropFirst(3)).trimmingCharacters(in: .whitespaces)
                prefix = "<input type=\"checkbox\" disabled\(done ? " checked" : "")> "
                cls = " class=\"task\""
            }
            var inner = blocks(body)
            if !loose {
                // Tight lists: paragraphs without <p>.
                inner = inner.replacingOccurrences(of: "<p>", with: "").replacingOccurrences(of: "</p>", with: "")
            }
            html += "\n<li\(cls)>" + prefix + inner + "</li>"
        }
        return html + (first.ordered ? "\n</ol>" : "\n</ul>")
    }

    static func taskState(_ s: String) -> Bool? {
        if s.hasPrefix("[ ] ") || s == "[ ]" { return false }
        if s.lowercased().hasPrefix("[x] ") || s.lowercased() == "[x]" { return true }
        return nil
    }

    static func hasBlankBetweenBlocks(_ body: [String]) -> Bool {
        guard let firstBlank = body.firstIndex(of: "") else { return false }
        return body[firstBlank...].contains { !$0.isEmpty }
    }

    // MARK: Tables

    static func tableDelimiter(_ line: String) -> [String?]? {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard t.contains("-"), t.allSatisfy({ "|:- ".contains($0) }) else { return nil }
        let parts = cells(t)
        guard !parts.isEmpty else { return nil }
        var aligns: [String?] = []
        for p in parts {
            let c = p.trimmingCharacters(in: .whitespaces)
            guard c.contains("-"), c.filter({ $0 != "-" && $0 != ":" }).isEmpty else { return nil }
            let left = c.hasPrefix(":"), right = c.hasSuffix(":")
            aligns.append(left && right ? "center" : right ? "right" : left ? "left" : nil)
        }
        return aligns
    }

    static func cells(_ line: String) -> [String] {
        var t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") && !t.hasSuffix("\\|") { t.removeLast() }
        var cells: [String] = []
        var current = ""
        var inCode = false
        var escaped = false
        for ch in t {
            if escaped { current.append(ch == "|" ? "|" : "\\\(ch)"); escaped = false; continue }
            if ch == "\\" { escaped = true; continue }
            if ch == "`" { inCode.toggle() }
            if ch == "|" && !inCode { cells.append(current.trimmingCharacters(in: .whitespaces)); current = ""; continue }
            current.append(ch)
        }
        if escaped { current.append("\\") }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }

    func table(header: [String], aligns: [String?], rows: [[String]]) -> String {
        func cell(_ tag: String, _ text: String, _ k: Int) -> String {
            let style = aligns[k].map { " style=\"text-align: \($0)\"" } ?? ""
            return "<\(tag)\(style)>" + inline(text) + "</\(tag)>"
        }
        var html = "<table>\n<thead><tr>"
        for (k, h) in header.enumerated() { html += cell("th", h, k) }
        html += "</tr></thead>"
        if !rows.isEmpty {
            html += "\n<tbody>"
            for row in rows {
                html += "\n<tr>"
                for k in 0..<header.count { html += cell("td", k < row.count ? row[k] : "", k) }
                html += "</tr>"
            }
            html += "\n</tbody>"
        }
        return html + "\n</table>"
    }

    // MARK: Inlines

    enum Piece {
        case text(String)
        case html(String)
        case delimiter(char: Character, count: Int, original: Int, canOpen: Bool, canClose: Bool)
    }

    func inline(_ s: String, inLink: Bool = false) -> String {
        let chars = Array(s)
        var pieces: [Piece] = []
        var text = ""
        var i = 0
        let n = chars.count

        func flushText() {
            if !text.isEmpty { pieces.append(.text(text)); text = "" }
        }
        func isPunct(_ c: Character?) -> Bool {
            guard let c else { return false }
            return c.isPunctuation || c.isSymbol
        }
        func isSpace(_ c: Character?) -> Bool { c == nil || c!.isWhitespace }

        while i < n {
            let c = chars[i]
            switch c {
            case "\\":
                if i + 1 < n, chars[i + 1] == "\n" {
                    flushText(); pieces.append(.html("<br>\n")); i += 2
                } else if i + 1 < n, chars[i + 1].isASCII, isPunct(chars[i + 1]) {
                    text.append(chars[i + 1]); i += 2
                } else {
                    text.append(c); i += 1
                }
            case "`":
                let run = Self.runLength(chars, i, "`")
                if let close = Self.findBacktickRun(chars, from: i + run, length: run) {
                    var code = String(chars[(i + run)..<close]).replacingOccurrences(of: "\n", with: " ")
                    if code.count >= 2, code.hasPrefix(" "), code.hasSuffix(" "), code.contains(where: { $0 != " " }) {
                        code = String(code.dropFirst().dropLast())
                    }
                    flushText()
                    pieces.append(.html("<code>" + PackageXML.escape(code) + "</code>"))
                    i = close + run
                } else {
                    text += String(repeating: "`", count: run); i += run
                }
            case "!" where i + 1 < n && chars[i + 1] == "[":
                if let link = parseLink(chars, at: i + 1) {
                    flushText()
                    let alt = Self.plainText(link.text)
                    let src = imageSource?(link.url) ?? link.url
                    let title = link.title.map { " title=\"\(PackageXML.escape($0))\"" } ?? ""
                    if src.isEmpty {
                        pieces.append(.text(alt))
                        i = link.end
                        continue
                    }
                    pieces.append(.html("<img src=\"\(PackageXML.escape(Self.safeURL(src, image: true)))\" alt=\"\(PackageXML.escape(alt))\"\(title)>"))
                    i = link.end
                } else {
                    text.append(c); i += 1
                }
            case "[":
                if !inLink, let link = parseLink(chars, at: i) {
                    flushText()
                    let title = link.title.map { " title=\"\(PackageXML.escape($0))\"" } ?? ""
                    pieces.append(.html("<a href=\"\(PackageXML.escape(Self.safeURL(link.url, image: false)))\"\(title)>"
                                        + inline(link.text, inLink: true) + "</a>"))
                    i = link.end
                } else {
                    text.append(c); i += 1
                }
            case "<":
                if case let (html, end)? = Self.angleBracket(chars, at: i) {
                    flushText(); pieces.append(.html(html)); i = end
                } else {
                    text.append(c); i += 1
                }
            case "*", "_", "~":
                let run = Self.runLength(chars, i, c)
                let before: Character? = i > 0 ? chars[i - 1] : nil
                let after: Character? = i + run < n ? chars[i + run] : nil
                let left = !isSpace(after) && (!isPunct(after) || isSpace(before) || isPunct(before))
                let right = !isSpace(before) && (!isPunct(before) || isSpace(after) || isPunct(after))
                var canOpen = left, canClose = right
                if c == "_" {
                    canOpen = left && (!right || isPunct(before))
                    canClose = right && (!left || isPunct(after))
                }
                if c == "~" && run > 2 { text += String(repeating: "~", count: run); i += run; continue }
                flushText()
                pieces.append(.delimiter(char: c, count: run, original: run, canOpen: canOpen, canClose: canClose))
                i += run
            case "&":
                if let end = Self.entityEnd(chars, at: i) {
                    flushText(); pieces.append(.html(String(chars[i..<end]))); i = end
                } else {
                    text.append(c); i += 1
                }
            case "\n":
                var trailing = 0
                while text.hasSuffix(" ") { text.removeLast(); trailing += 1 }
                flushText()
                pieces.append(.html(trailing >= 2 ? "<br>\n" : "\n"))
                i += 1
            case "h", "w":
                if !inLink, case let (url, end)? = Self.bareURL(chars, at: i), i == 0 || !(chars[i - 1].isLetter || chars[i - 1].isNumber) {
                    flushText()
                    let href = url.hasPrefix("www.") ? "http://" + url : url
                    pieces.append(.html("<a href=\"\(PackageXML.escape(href))\">\(PackageXML.escape(url))</a>"))
                    i = end
                } else {
                    text.append(c); i += 1
                }
            default:
                text.append(c); i += 1
            }
        }
        flushText()
        Self.processEmphasis(&pieces)
        return pieces.map { piece -> String in
            switch piece {
            case .text(let t): return PackageXML.escape(t).replacingOccurrences(of: "&quot;", with: "\"")
            case .html(let h): return h
            case .delimiter(let ch, let count, _, _, _): return String(repeating: String(ch), count: count)
            }
        }.joined()
    }

    static func runLength(_ chars: [Character], _ i: Int, _ c: Character) -> Int {
        var k = i
        while k < chars.count, chars[k] == c { k += 1 }
        return k - i
    }

    static func findBacktickRun(_ chars: [Character], from start: Int, length: Int) -> Int? {
        var k = start
        while k < chars.count {
            if chars[k] == "`" {
                let run = runLength(chars, k, "`")
                if run == length { return k }
                k += run
            } else {
                k += 1
            }
        }
        return nil
    }

    struct ParsedLink { let text: String; let url: String; let title: String?; let end: Int }

    /// `[text](url "title")`, `[text][ref]`, `[text][]` or `[text]` with `chars[at] == "["`.
    func parseLink(_ chars: [Character], at start: Int) -> ParsedLink? {
        var depth = 0
        var k = start
        var close: Int?
        while k < chars.count {
            let c = chars[k]
            if c == "\\" { k += 2; continue }
            if c == "`" {
                let run = Self.runLength(chars, k, "`")
                if let end = Self.findBacktickRun(chars, from: k + run, length: run) { k = end + run; continue }
                k += run
                continue
            }
            if c == "[" { depth += 1 }
            if c == "]" {
                depth -= 1
                if depth == 0 { close = k; break }
            }
            k += 1
        }
        guard let close else { return nil }
        let text = String(chars[(start + 1)..<close])
        var p = close + 1
        if p < chars.count, chars[p] == "(" {
            p += 1
            while p < chars.count, chars[p] == " " || chars[p] == "\n" { p += 1 }
            var url = ""
            if p < chars.count, chars[p] == "<" {
                p += 1
                while p < chars.count, chars[p] != ">", chars[p] != "\n" { url.append(chars[p]); p += 1 }
                guard p < chars.count, chars[p] == ">" else { return nil }
                p += 1
            } else {
                var parens = 0
                while p < chars.count {
                    let c = chars[p]
                    if c == " " || c == "\n" { break }
                    if c == "\\", p + 1 < chars.count { url.append(chars[p + 1]); p += 2; continue }
                    if c == "(" { parens += 1 }
                    if c == ")" { if parens == 0 { break }; parens -= 1 }
                    url.append(c)
                    p += 1
                }
            }
            while p < chars.count, chars[p] == " " || chars[p] == "\n" { p += 1 }
            var title: String?
            if p < chars.count, let q = Optional(chars[p]), q == "\"" || q == "'" || q == "(" {
                let closing: Character = q == "(" ? ")" : q
                var t = ""
                p += 1
                while p < chars.count, chars[p] != closing {
                    if chars[p] == "\\", p + 1 < chars.count { t.append(chars[p + 1]); p += 2; continue }
                    t.append(chars[p]); p += 1
                }
                guard p < chars.count else { return nil }
                p += 1
                title = t
                while p < chars.count, chars[p] == " " || chars[p] == "\n" { p += 1 }
            }
            guard p < chars.count, chars[p] == ")" else { return nil }
            return ParsedLink(text: text, url: HTMLParser.decodeEntities(url), title: title, end: p + 1)
        }
        // Reference links.
        var label = text
        var end = close + 1
        if p < chars.count, chars[p] == "[" {
            if let refClose = chars[(p + 1)...].firstIndex(of: "]") {
                let ref = String(chars[(p + 1)..<refClose])
                if !ref.isEmpty { label = ref }
                end = refClose + 1
            }
        }
        guard let def = references[MarkdownHTML.normalizeLabel(label)] else { return nil }
        return ParsedLink(text: text, url: def.url, title: def.title, end: end)
    }

    /// Autolinks (`<https://…>`, `<me@example.com>`), inline HTML tags and comments.
    static func angleBracket(_ chars: [Character], at i: Int) -> (String, Int)? {
        guard let close = chars[(i + 1)...].firstIndex(of: ">") else { return nil }
        let inner = String(chars[(i + 1)..<close])
        if inner.hasPrefix("!--") {
            guard let end = String(chars[i...]).range(of: "-->") else { return nil }
            let length = String(chars[i...])[..<end.upperBound].count
            return ("", i + length)
        }
        if !inner.contains(" "), !inner.contains("<"), let colon = inner.firstIndex(of: ":"), inner[..<colon].count >= 2,
           inner[..<colon].allSatisfy({ $0.isLetter || $0.isNumber || "+.-".contains($0) }) {
            return ("<a href=\"\(PackageXML.escape(safeURL(inner, image: false)))\">\(PackageXML.escape(inner))</a>", close + 1)
        }
        if !inner.contains(" "), inner.contains("@"), inner.contains("."), !inner.hasPrefix("/") {
            return ("<a href=\"mailto:\(PackageXML.escape(inner))\">\(PackageXML.escape(inner))</a>", close + 1)
        }
        var name = Substring(inner)
        if name.hasPrefix("/") { name = name.dropFirst() }
        guard let first = name.first, first.isLetter, !inner.contains("\n\n"),
              name.prefix(while: { $0.isLetter || $0.isNumber || $0 == "-" }).count > 0 else { return nil }
        let tag = name.prefix(while: { $0.isLetter || $0.isNumber || $0 == "-" })
        let after = name.dropFirst(tag.count)
        guard after.isEmpty || after.first == " " || after.first == "/" || after.first == "\n" else { return nil }
        return ("<" + inner + ">", close + 1)
    }

    static func entityEnd(_ chars: [Character], at i: Int) -> Int? {
        var k = i + 1
        var body = ""
        while k < chars.count, k - i <= 32, chars[k] != ";" {
            guard chars[k].isLetter || chars[k].isNumber || chars[k] == "#" else { return nil }
            body.append(chars[k]); k += 1
        }
        guard k < chars.count, chars[k] == ";", !body.isEmpty else { return nil }
        if body.hasPrefix("#") {
            let digits = body.dropFirst()
            let ok = digits.lowercased().hasPrefix("x") ? digits.dropFirst().allSatisfy(\.isHexDigit) && digits.count > 1 : digits.allSatisfy(\.isNumber) && !digits.isEmpty
            return ok ? k + 1 : nil
        }
        return body.first!.isLetter ? k + 1 : nil
    }

    static func bareURL(_ chars: [Character], at i: Int) -> (String, Int)? {
        let rest = String(chars[i..<min(chars.count, i + 8)])
        guard rest.hasPrefix("https://") || rest.hasPrefix("http://") || rest.hasPrefix("www.") else { return nil }
        var k = i
        while k < chars.count, !chars[k].isWhitespace, chars[k] != "<" { k += 1 }
        var url = String(chars[i..<k])
        // Trailing punctuation belongs to the sentence, and a closing bracket only if it opened in the link.
        while let last = url.last, ".,:;!?\"'*_~".contains(last) || (last == ")" && url.filter({ $0 == "(" }).count < url.filter({ $0 == ")" }).count) {
            url.removeLast()
        }
        guard url.count > (url.hasPrefix("www.") ? 4 : 8) else { return nil }
        return (url, i + url.count)
    }

    static func safeURL(_ url: String, image: Bool) -> String {
        let lower = url.trimmingCharacters(in: .whitespaces).lowercased()
        if lower.hasPrefix("javascript:") || lower.hasPrefix("vbscript:") { return "#" }
        if lower.hasPrefix("data:") && !(image && lower.hasPrefix("data:image/")) { return "#" }
        return url.replacingOccurrences(of: " ", with: "%20")
    }

    /// Pairs `*`, `_` and `~` runs into <em>, <strong> and <del> (CommonMark's delimiter rules, simplified).
    static func processEmphasis(_ pieces: inout [Piece]) {
        var closer = 0
        while closer < pieces.count {
            guard case .delimiter(let ch, let cc, let co, _, let canClose) = pieces[closer], canClose, cc > 0 else { closer += 1; continue }
            var opener = closer - 1
            var found = false
            while opener >= 0 {
                if case .delimiter(let oc, let oCount, let oOrig, let oOpen, let oClose) = pieces[opener], oc == ch, oOpen, oCount > 0 {
                    let closerCanOpen: Bool
                    if case .delimiter(_, _, _, let o, _) = pieces[closer] { closerCanOpen = o } else { closerCanOpen = false }
                    let ruleOfThree = (oClose || closerCanOpen) && (oOrig + co) % 3 == 0 && !(oOrig % 3 == 0 && co % 3 == 0)
                    let tildeMismatch = ch == "~" && oCount != cc
                    if !ruleOfThree && !tildeMismatch { found = true; break }
                }
                opener -= 1
            }
            guard found, case .delimiter(_, let oCount, let oOrig, let oOpen, let oClose) = pieces[opener],
                  case .delimiter(_, _, _, let cOpen, _) = pieces[closer] else { closer += 1; continue }
            let use = ch == "~" ? cc : (oCount >= 2 && cc >= 2 ? 2 : 1)
            let tag = ch == "~" ? "del" : (use == 2 ? "strong" : "em")
            // Delimiters between the pair can no longer match anything.
            for k in (opener + 1)..<closer {
                if case .delimiter(let dc, let dCount, _, _, _) = pieces[k] {
                    pieces[k] = .text(String(repeating: String(dc), count: dCount))
                }
            }
            pieces[opener] = .delimiter(char: ch, count: oCount - use, original: oOrig, canOpen: oOpen, canClose: oClose)
            pieces[closer] = .delimiter(char: ch, count: cc - use, original: co, canOpen: cOpen, canClose: canClose)
            pieces.insert(.html("</\(tag)>"), at: closer)
            pieces.insert(.html("<\(tag)>"), at: opener + 1)
            closer += 2
            if case .delimiter(_, let left, _, _, _) = pieces[closer], left > 0 { continue }
            closer += 1
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
