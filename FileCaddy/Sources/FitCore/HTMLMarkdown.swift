import Foundation

/// A node of parsed HTML: an element with lowercased name and attributes, or text (entities decoded).
public indirect enum HTMLNode: Equatable, Sendable {
    case element(String, [String: String], [HTMLNode])
    case text(String)
}

/// A small, forgiving HTML reader. It is meant for the tidy HTML a browser serialises (Readability's
/// article, or `body.innerHTML` as a fallback), but copes with hand-written HTML too: unclosed
/// `<p>` and `<li>`, stray end tags, comments, void elements and raw-text elements.
public enum HTMLParser {
    static let voidElements: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr",
    ]
    /// Their content is not HTML: kept as one text child, not parsed.
    static let rawTextElements: Set<String> = ["script", "style", "noscript", "textarea", "title", "xmp", "template"]
    /// Opening one of these closes an open `<p>`, as browsers do.
    static let closesParagraph: Set<String> = [
        "p", "div", "ul", "ol", "dl", "h1", "h2", "h3", "h4", "h5", "h6", "pre", "blockquote", "table", "section",
        "article", "aside", "header", "footer", "nav", "figure", "hr", "main", "form", "details", "address",
    ]

    public static func parse(_ html: String) -> [HTMLNode] {
        let s = Array(html.unicodeScalars)
        let n = s.count
        var i = 0
        var stack: [(name: String, attrs: [String: String], children: [HTMLNode])] = [("#root", [:], [])]
        var text = String.UnicodeScalarView()

        func append(_ node: HTMLNode) { stack[stack.count - 1].children.append(node) }
        func flushText() {
            guard !text.isEmpty else { return }
            append(.text(decodeEntities(String(text))))
            text = String.UnicodeScalarView()
        }
        /// Closes every element from the top of the stack down to (and including) `index`.
        func close(downTo index: Int) {
            while stack.count > max(index, 1) {
                let top = stack.removeLast()
                append(.element(top.name, top.attrs, top.children))
            }
        }
        func openIndex(of name: String, stopAt barriers: Set<String> = []) -> Int? {
            var k = stack.count - 1
            while k >= 1 {
                if stack[k].name == name { return k }
                if barriers.contains(stack[k].name) { return nil }
                k -= 1
            }
            return nil
        }
        func starts(_ prefix: String, at index: Int) -> Bool {
            var k = index
            for p in prefix.unicodeScalars {
                guard k < n, lower(s[k]) == p else { return false }
                k += 1
            }
            return true
        }
        func skip(past terminator: String, from index: Int) -> Int {
            var k = index
            while k < n {
                if starts(terminator, at: k) { return k + terminator.unicodeScalars.count }
                k += 1
            }
            return n
        }

        while i < n {
            let c = s[i]
            guard c == "<", i + 1 < n else {
                text.append(c)
                i += 1
                continue
            }
            let next = s[i + 1]
            if starts("<!--", at: i) {
                flushText()
                i = skip(past: "-->", from: i + 4)
            } else if next == "!" || next == "?" {
                flushText()
                i = skip(past: ">", from: i + 2)
            } else if next == "/" {
                var k = i + 2
                var name = ""
                while k < n, isNameChar(s[k]) { name.unicodeScalars.append(lower(s[k])); k += 1 }
                i = skip(past: ">", from: k)
                guard !name.isEmpty else { continue }
                flushText()
                if let index = openIndex(of: name) { close(downTo: index) }
            } else if isLetter(next) {
                flushText()
                var k = i + 1
                var name = ""
                while k < n, isNameChar(s[k]) { name.unicodeScalars.append(lower(s[k])); k += 1 }
                var attrs: [String: String] = [:]
                var selfClosing = false
                // Attributes.
                while k < n {
                    while k < n, isSpace(s[k]) { k += 1 }
                    guard k < n else { break }
                    if s[k] == ">" { k += 1; break }
                    if s[k] == "/" {
                        if k + 1 < n, s[k + 1] == ">" { selfClosing = true; k += 2; break }
                        k += 1
                        continue
                    }
                    var attr = ""
                    while k < n, !isSpace(s[k]), s[k] != "=", s[k] != ">", !(s[k] == "/" && k + 1 < n && s[k + 1] == ">") {
                        attr.unicodeScalars.append(lower(s[k]))
                        k += 1
                    }
                    while k < n, isSpace(s[k]) { k += 1 }
                    var value = ""
                    if k < n, s[k] == "=" {
                        k += 1
                        while k < n, isSpace(s[k]) { k += 1 }
                        if k < n, s[k] == "\"" || s[k] == "'" {
                            let quote = s[k]
                            k += 1
                            while k < n, s[k] != quote { value.unicodeScalars.append(s[k]); k += 1 }
                            k += 1
                        } else {
                            while k < n, !isSpace(s[k]), s[k] != ">" { value.unicodeScalars.append(s[k]); k += 1 }
                        }
                    }
                    if !attr.isEmpty && attrs[attr] == nil { attrs[attr] = decodeEntities(value) }
                    if attr.isEmpty { k += 1 }
                }
                i = k

                // Implied end tags, as browsers apply them to hand-written HTML.
                if closesParagraph.contains(name), let p = openIndex(of: "p", stopAt: ["div", "li", "td", "th", "blockquote"]) {
                    close(downTo: p)
                }
                switch name {
                case "li":
                    if let li = openIndex(of: "li", stopAt: ["ul", "ol"]) { close(downTo: li) }
                case "dt", "dd":
                    if let d = openIndex(of: "dt", stopAt: ["dl"]) ?? openIndex(of: "dd", stopAt: ["dl"]) { close(downTo: d) }
                case "tr":
                    if let tr = openIndex(of: "tr", stopAt: ["table"]) { close(downTo: tr) }
                case "td", "th":
                    if let cell = openIndex(of: "td", stopAt: ["tr", "table"]) ?? openIndex(of: "th", stopAt: ["tr", "table"]) {
                        close(downTo: cell)
                    }
                default: break
                }

                if voidElements.contains(name) || selfClosing {
                    append(.element(name, attrs, []))
                } else if rawTextElements.contains(name) {
                    // Everything up to the matching end tag is text.
                    var end = i
                    while end < n, !starts("</" + name, at: end) { end += 1 }
                    let raw = String(String.UnicodeScalarView(s[i..<end]))
                    append(.element(name, attrs, raw.isEmpty ? [] : [.text(name == "title" || name == "textarea" ? decodeEntities(raw) : raw)]))
                    i = end < n ? skip(past: ">", from: end) : n
                } else {
                    stack.append((name, attrs, []))
                }
            } else {
                text.append(c)
                i += 1
            }
        }
        flushText()
        close(downTo: 1)
        return stack[0].children
    }

    // MARK: Characters

    private static func lower(_ c: Unicode.Scalar) -> Unicode.Scalar {
        (c.value >= 65 && c.value <= 90) ? Unicode.Scalar(c.value + 32)! : c
    }
    private static func isLetter(_ c: Unicode.Scalar) -> Bool {
        (c.value >= 65 && c.value <= 90) || (c.value >= 97 && c.value <= 122)
    }
    private static func isNameChar(_ c: Unicode.Scalar) -> Bool {
        isLetter(c) || (c.value >= 48 && c.value <= 57) || c == "-" || c == ":" || c == "_"
    }
    private static func isSpace(_ c: Unicode.Scalar) -> Bool {
        c == " " || c == "\n" || c == "\t" || c == "\r" || c == "\u{0C}"
    }

    // MARK: Entities

    static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}",
        "mdash": "—", "ndash": "–", "hellip": "…", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”",
        "sbquo": "‚", "bdquo": "„", "laquo": "«", "raquo": "»", "lsaquo": "‹", "rsaquo": "›",
        "copy": "©", "reg": "®", "trade": "™", "middot": "·", "bull": "•", "times": "×", "divide": "÷",
        "deg": "°", "euro": "€", "pound": "£", "yen": "¥", "cent": "¢", "sect": "§", "para": "¶",
        "shy": "", "thinsp": "\u{2009}", "ensp": "\u{2002}", "emsp": "\u{2003}", "zwj": "\u{200D}", "zwnj": "\u{200C}",
        "plusmn": "±", "frac12": "½", "frac14": "¼", "frac34": "¾", "prime": "′", "Prime": "″", "larr": "←",
        "rarr": "→", "uarr": "↑", "darr": "↓", "harr": "↔", "check": "✓", "hearts": "♥", "star": "☆",
    ]

    /// `&amp;`, `&#39;`, `&#x1F600;` and the common named entities; anything else is left as written.
    public static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = ""
        var rest = Substring(text)
        while let amp = rest.firstIndex(of: "&") {
            out += rest[..<amp]
            let after = rest[rest.index(after: amp)...]
            if let semi = after.prefix(32).firstIndex(of: ";") {
                let name = String(after[..<semi])
                var decoded: String?
                if name.hasPrefix("#x") || name.hasPrefix("#X") {
                    decoded = UInt32(name.dropFirst(2), radix: 16).flatMap { Unicode.Scalar($0) }.map { String(Character($0)) }
                } else if name.hasPrefix("#") {
                    decoded = UInt32(name.dropFirst(), radix: 10).flatMap { Unicode.Scalar($0) }.map { String(Character($0)) }
                } else {
                    decoded = namedEntities[name]
                }
                if let decoded {
                    out += decoded
                    rest = after[after.index(after: semi)...]
                    continue
                }
            }
            out += "&"
            rest = after
        }
        out += rest
        return out
    }
}

/// Turns HTML into Markdown: headings, paragraphs, emphasis, links, images (as links to where they
/// live), lists, code blocks, quotes, rules and simple tables. Scripts, styles, forms and hidden
/// parts are left out.
public struct HTMLMarkdown: Sendable {
    /// Relative links and images are made absolute against this.
    public var baseURL: URL?
    public var includeImages: Bool

    public init(baseURL: URL? = nil, includeImages: Bool = true) {
        self.baseURL = baseURL
        self.includeImages = includeImages
    }

    public func markdown(fromHTML html: String) -> String {
        joinBlocks(blocks(HTMLParser.parse(html)))
    }

    // MARK: Element kinds

    static let skipped: Set<String> = [
        "script", "style", "noscript", "template", "svg", "canvas", "iframe", "object", "embed", "button", "input",
        "select", "textarea", "nav", "head", "title", "meta", "link", "video", "audio", "map", "dialog",
    ]
    static let blockElements: Set<String> = [
        "p", "div", "section", "article", "main", "header", "footer", "aside", "h1", "h2", "h3", "h4", "h5", "h6",
        "ul", "ol", "li", "blockquote", "pre", "hr", "table", "thead", "tbody", "tfoot", "tr", "figure", "figcaption",
        "dl", "dt", "dd", "details", "summary", "address", "center", "form", "fieldset", "body", "html", "hgroup",
    ]

    private func isHidden(_ attrs: [String: String]) -> Bool {
        if attrs["hidden"] != nil || attrs["aria-hidden"] == "true" { return true }
        let style = (attrs["style"] ?? "").lowercased().replacingOccurrences(of: " ", with: "")
        return style.contains("display:none") || style.contains("visibility:hidden")
    }

    // MARK: Blocks

    /// Renders nodes as a list of Markdown blocks; runs of inline content become paragraphs.
    func blocks(_ nodes: [HTMLNode]) -> [String] {
        var out: [String] = []
        var inline = ""
        func flush() {
            let p = Self.paragraph(inline)
            if !p.isEmpty { out.append(p) }
            inline = ""
        }
        for node in nodes {
            if case .element(let name, let attrs, _) = node {
                if Self.skipped.contains(name) || isHidden(attrs) { continue }
                if Self.blockElements.contains(name) {
                    flush()
                    out += block(node)
                    continue
                }
            }
            inline += self.inline(node)
        }
        flush()
        return out
    }

    private func block(_ node: HTMLNode) -> [String] {
        guard case .element(let name, let attrs, let children) = node else { return [] }
        switch name {
        case "h1", "h2", "h3", "h4", "h5", "h6":
            let level = Int(String(name.dropFirst())) ?? 1
            let text = Self.singleLine(inlines(children))
            return text.isEmpty ? [] : [String(repeating: "#", count: level) + " " + text]
        case "p", "summary", "address":
            let p = Self.paragraph(inlines(children))
            if p.isEmpty { return [] }
            return [name == "summary" ? Self.wrap(p, "**") : p]
        case "dt":
            let p = Self.singleLine(inlines(children))
            return p.isEmpty ? [] : [Self.wrap(p, "**")]
        case "figcaption":
            let p = Self.paragraph(inlines(children))
            return p.isEmpty ? [] : [Self.wrap(p, "*")]
        case "ul", "ol":
            let list = self.list(children, ordered: name == "ol", start: Int(attrs["start"] ?? "") ?? 1)
            return list.isEmpty ? [] : [list]
        case "li":
            // A list item outside a list: render it as a bullet anyway.
            let list = self.list([node], ordered: false, start: 1)
            return list.isEmpty ? [] : [list]
        case "blockquote":
            let inner = joinBlocks(blocks(children))
            guard !inner.isEmpty else { return [] }
            return [inner.split(separator: "\n", omittingEmptySubsequences: false)
                .map { $0.isEmpty ? ">" : "> " + $0 }.joined(separator: "\n")]
        case "pre":
            return codeBlock(node)
        case "hr":
            return ["---"]
        case "table":
            let t = table(node)
            return t.isEmpty ? [] : [t]
        default:
            return blocks(children)
        }
    }

    private func list(_ items: [HTMLNode], ordered: Bool, start: Int) -> String {
        var lines: [String] = []
        var number = start
        for item in items {
            guard case .element(let name, let attrs, let children) = item, !isHidden(attrs) else { continue }
            let content: String
            if name == "li" {
                content = joinBlocks(blocks(children), tight: true)
            } else if name == "ul" || name == "ol" {
                // A list nested directly in a list: indent it under the previous item.
                let nested = list(children, ordered: name == "ol", start: 1)
                guard !nested.isEmpty else { continue }
                let indent = String(repeating: " ", count: ordered ? 3 : 2)
                lines.append(nested.split(separator: "\n", omittingEmptySubsequences: false)
                    .map { $0.isEmpty ? "" : indent + $0 }.joined(separator: "\n"))
                continue
            } else {
                continue
            }
            guard !content.isEmpty else { continue }
            let marker = ordered ? "\(number). " : "- "
            number += 1
            let indent = String(repeating: " ", count: marker.count)
            var rows = content.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            rows[0] = marker + rows[0]
            for k in rows.indices.dropFirst() where !rows[k].isEmpty { rows[k] = indent + rows[k] }
            lines.append(rows.joined(separator: "\n"))
        }
        return lines.joined(separator: "\n")
    }

    private func codeBlock(_ node: HTMLNode) -> [String] {
        guard case .element(_, let attrs, let children) = node else { return [] }
        var language = Self.language(attrs["class"])
        if language == nil {
            for child in children {
                if case .element("code", let codeAttrs, _) = child, let l = Self.language(codeAttrs["class"]) { language = l }
            }
        }
        var code = Self.rawText(children)
        while code.hasSuffix("\n") { code.removeLast() }
        while code.hasPrefix("\n") { code.removeFirst() }
        guard !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        let fence = String(repeating: "`", count: max(3, Self.longestRun(of: "`", in: code) + 1))
        return ["\(fence)\(language ?? "")\n\(code)\n\(fence)"]
    }

    private static func language(_ classes: String?) -> String? {
        guard let classes else { return nil }
        for c in classes.split(separator: " ") {
            for prefix in ["language-", "lang-"] where c.hasPrefix(prefix) {
                let l = c.dropFirst(prefix.count)
                if !l.isEmpty { return String(l) }
            }
        }
        return nil
    }

    private func table(_ node: HTMLNode) -> String {
        var rows: [[String]] = []
        func collect(_ nodes: [HTMLNode]) {
            for n in nodes {
                guard case .element(let name, _, let children) = n else { continue }
                switch name {
                case "tr":
                    let cells = children.compactMap { cell -> String? in
                        guard case .element(let c, _, let content) = cell, c == "td" || c == "th" else { return nil }
                        let text = Self.singleLine(joinBlocks(blocks(content), tight: true).replacingOccurrences(of: "\n", with: " "))
                        return text.replacingOccurrences(of: "|", with: "\\|")
                    }
                    if !cells.isEmpty { rows.append(cells) }
                case "table": continue // nested tables are left out
                default: collect(children)
                }
            }
        }
        guard case .element(_, _, let children) = node else { return "" }
        collect(children)
        guard let width = rows.map(\.count).max(), width > 0 else { return "" }
        let padded = rows.map { $0 + Array(repeating: "", count: width - $0.count) }
        var lines = ["| " + padded[0].joined(separator: " | ") + " |",
                     "|" + Array(repeating: " --- |", count: width).joined()]
        lines += padded.dropFirst().map { "| " + $0.joined(separator: " | ") + " |" }
        return lines.joined(separator: "\n")
    }

    // MARK: Inline

    private func inlines(_ nodes: [HTMLNode]) -> String {
        nodes.map(inline).joined()
    }

    private func inline(_ node: HTMLNode) -> String {
        switch node {
        case .text(let t):
            return Self.escape(Self.collapse(t))
        case .element(let name, let attrs, let children):
            if Self.skipped.contains(name) || isHidden(attrs) { return "" }
            switch name {
            case "br": return "\n"
            case "strong", "b": return Self.wrap(inlines(children), "**")
            case "em", "i", "cite", "dfn": return Self.wrap(inlines(children), "*")
            case "del", "s", "strike": return Self.wrap(inlines(children), "~~")
            case "code", "kbd", "samp", "tt":
                let code = Self.rawText(children).replacingOccurrences(of: "\n", with: " ")
                guard !code.trimmingCharacters(in: .whitespaces).isEmpty else { return code }
                let ticks = String(repeating: "`", count: Self.longestRun(of: "`", in: code) + 1)
                let pad = code.hasPrefix("`") || code.hasSuffix("`") ? " " : ""
                return ticks + pad + code + pad + ticks
            case "a":
                let text = inlines(children)
                guard let href = attrs["href"], let url = resolve(href) else { return text }
                let label = text.trimmingCharacters(in: .whitespaces)
                if label.isEmpty { return "" }
                let lead = text.first?.isWhitespace == true ? " " : ""
                let trail = text.last?.isWhitespace == true ? " " : ""
                return "\(lead)[\(label.replacingOccurrences(of: "\n", with: " "))](\(Self.linkTarget(url)))\(trail)"
            case "img":
                guard includeImages else { return "" }
                let src = attrs["src"].flatMap { $0.hasPrefix("data:") ? nil : $0 } ?? attrs["data-src"]
                guard let src, let url = resolve(src) else { return "" }
                let alt = Self.escape(Self.collapse(attrs["alt"] ?? "")).trimmingCharacters(in: .whitespaces)
                return "![\(alt)](\(Self.linkTarget(url)))"
            case "picture":
                // <source> elements are alternatives; the <img> inside is the picture.
                return inlines(children.filter { if case .element("source", _, _) = $0 { return false }; return true })
            default:
                if Self.blockElements.contains(name) {
                    // A block inside inline content (a <p> inside a <span>): keep its words apart.
                    return " " + joinBlocks(blocks(children)).replacingOccurrences(of: "\n\n", with: "\n") + " "
                }
                return inlines(children)
            }
        }
    }

    /// An absolute link, or nil for in-page anchors and links that do nothing outside the page.
    private func resolve(_ ref: String) -> URL? {
        let trimmed = ref.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return nil }
        guard let url = URL(string: trimmed, relativeTo: baseURL)?.absoluteURL
                ?? URL(string: trimmed.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? "", relativeTo: baseURL)?.absoluteURL,
              let scheme = url.scheme?.lowercased() else { return nil }
        guard ["http", "https", "mailto", "file", "ftp", "tel"].contains(scheme) else { return nil }
        return url
    }

    // MARK: Text helpers

    static func linkTarget(_ url: URL) -> String {
        url.absoluteString
            .replacingOccurrences(of: " ", with: "%20")
            .replacingOccurrences(of: "(", with: "%28")
            .replacingOccurrences(of: ")", with: "%29")
    }

    /// Every run of whitespace (line breaks included) becomes one space, as a browser shows it.
    static func collapse(_ text: String) -> String {
        var out = ""
        var lastWasSpace = false
        for ch in text {
            if ch.isWhitespace {
                if !lastWasSpace { out.append(" ") }
                lastWasSpace = true
            } else {
                out.append(ch)
                lastWasSpace = false
            }
        }
        return out
    }

    /// Backslash-escapes characters that would otherwise turn into Markdown formatting.
    static func escape(_ text: String) -> String {
        var out = ""
        let chars = Array(text)
        for (k, ch) in chars.enumerated() {
            switch ch {
            case "\\", "`", "*", "_", "[", "]":
                out.append("\\")
            case "<":
                if k + 1 < chars.count, chars[k + 1].isLetter || chars[k + 1] == "/" || chars[k + 1] == "!" { out.append("\\") }
            default: break
            }
            out.append(ch)
        }
        return out
    }

    /// `**text**` around the words, with surrounding spaces kept outside the markers.
    static func wrap(_ text: String, _ marker: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return text }
        let lead = text.first?.isWhitespace == true ? " " : ""
        let trail = text.last?.isWhitespace == true ? " " : ""
        return lead + marker + trimmed + marker + trail
    }

    /// Inline content as a paragraph: spaces tidied, `<br>` as hard line breaks, blank lines kept as
    /// paragraph breaks, and line starts that Markdown would read as a heading or list escaped.
    static func paragraph(_ inline: String) -> String {
        var out = ""
        var pendingBreak = false
        for raw in inline.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = collapse(String(raw)).trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                if !out.isEmpty { pendingBreak = true }
                continue
            }
            if !out.isEmpty { out += pendingBreak ? "\n\n" : "  \n" }
            pendingBreak = false
            out += escapeLineStart(line)
        }
        return out
    }

    static func singleLine(_ inline: String) -> String {
        collapse(inline.replacingOccurrences(of: "\n", with: " ")).trimmingCharacters(in: .whitespaces)
    }

    static func escapeLineStart(_ line: String) -> String {
        guard let first = line.first else { return line }
        if first == "#" || first == ">" { return "\\" + line }
        if (first == "-" || first == "+") && (line.count == 1 || line.dropFirst().first == " ") { return "\\" + line }
        if first == "=" && line.allSatisfy({ $0 == "=" }) { return "\\" + line }
        // "1. " at the start would become a numbered list.
        let digits = line.prefix(while: \.isNumber)
        if !digits.isEmpty, digits.count < 10 {
            let rest = line.dropFirst(digits.count)
            if let mark = rest.first, mark == "." || mark == ")", rest.dropFirst().first == " " || rest.count == 1 {
                return String(digits) + "\\" + String(rest)
            }
        }
        return line
    }

    static func rawText(_ nodes: [HTMLNode]) -> String {
        nodes.map { node -> String in
            switch node {
            case .text(let t): return t
            case .element("br", _, _): return "\n"
            case .element(let name, _, let children):
                if ["script", "style", "noscript", "template"].contains(name) { return "" }
                return rawText(children)
            }
        }.joined()
    }

    static func longestRun(of ch: Character, in text: String) -> Int {
        var best = 0, run = 0
        for c in text {
            run = c == ch ? run + 1 : 0
            best = max(best, run)
        }
        return best
    }

    /// Blocks separated by blank lines; with `tight`, a list right after a paragraph starts on the next line.
    func joinBlocks(_ blocks: [String], tight: Bool = false) -> String {
        var out = ""
        for b in blocks where !b.isEmpty {
            if !out.isEmpty {
                let isList = b.hasPrefix("- ") || b.first?.isNumber == true && b.contains(". ")
                out += tight && isList ? "\n" : "\n\n"
            }
            out += b
        }
        return out
    }
}
