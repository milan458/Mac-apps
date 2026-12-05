import Foundation

/// A document ready to be read aloud: a title, an author and its chapters as plain text.
/// Text to Speech reads it straight through; Make Audiobook makes one chapter marker per chapter.
public struct SpokenDocument: Equatable, Sendable {
    public struct Chapter: Equatable, Sendable {
        public var title: String
        public var text: String

        public init(title: String, text: String) {
            self.title = title
            self.text = text
        }
    }

    public var title: String
    public var author: String?
    public var chapters: [Chapter]
    public var cover: AudioTags.Artwork?

    public init(title: String, author: String? = nil, chapters: [Chapter], cover: AudioTags.Artwork? = nil) {
        self.title = title
        self.author = author
        self.chapters = chapters
        self.cover = cover
    }

    public var wordCount: Int { chapters.reduce(0) { $0 + SpokenText.words(in: $1.title) + SpokenText.words(in: $1.text) } }
    public var isEmpty: Bool { chapters.allSatisfy { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
}

/// A heading or a paragraph, the common shape every document format is reduced to.
public enum DocumentBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(String)
}

/// One step of reading a document aloud.
public enum SpeechPiece: Equatable, Sendable {
    case text(String)
    case pause(Double)
    /// Chapter `index` starts here (Make Audiobook records the time).
    case chapter(Int)
}

public enum SpokenText {
    /// Documents these tools read: text, Markdown, rich text, Word, OpenDocument, web pages, EPUB and PDF.
    public static let documentExtensions: Set<String> = [
        "txt", "text", "md", "markdown", "rtf", "doc", "docx", "odt", "html", "htm", "xhtml", "epub", "pdf",
    ]

    public static func isDocument(_ url: URL) -> Bool { documentExtensions.contains(url.pathExtension.lowercased()) }

    public static func words(in text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).count
    }

    // MARK: Chapters from headings

    /// Splits blocks into chapters at the highest heading level that appears at least twice (so a
    /// lone "# Book title" isn't a chapter of its own). Deeper headings stay in the text; text
    /// before the first chapter becomes an opening chapter.
    public static func document(_ blocks: [DocumentBlock], fallbackTitle: String, author: String? = nil,
                                cover: AudioTags.Artwork? = nil, title knownTitle: String? = nil) -> SpokenDocument {
        var blocks = blocks.filter {
            switch $0 {
            case .heading(_, let t), .paragraph(let t): return !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
        }
        var counts: [Int: Int] = [:]
        for case .heading(let level, _) in blocks { counts[level, default: 0] += 1 }
        let chapterLevel = counts.keys.sorted().first { counts[$0]! >= 2 } ?? counts.keys.min()
        var title = knownTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        // A single heading above the chapter level at the very top is the book's title.
        if case .heading(let level, let text)? = blocks.first, let chapterLevel {
            if level < chapterLevel || (counts[level] == 1 && blocks.count > 1 && counts.count > 1) {
                if title.isEmpty { title = text }
                blocks.removeFirst()
            } else if counts.count == 1, counts[level] == 1, title.isEmpty {
                title = text
            }
        }
        // Front matter and a "# Title" heading often both name the book.
        if case .heading(_, let text)? = blocks.first, !title.isEmpty, text.caseInsensitiveCompare(title) == .orderedSame {
            blocks.removeFirst()
        }
        if title.isEmpty { title = fallbackTitle }

        var chapters: [SpokenDocument.Chapter] = []
        var currentTitle: String?
        var paragraphs: [String] = []
        func flush() {
            let text = paragraphs.joined(separator: "\n\n")
            if currentTitle != nil || !text.isEmpty {
                chapters.append(SpokenDocument.Chapter(title: currentTitle ?? "", text: text))
            }
            paragraphs = []
        }
        for block in blocks {
            switch block {
            case .heading(let level, let text):
                if let chapterLevel, level <= chapterLevel {
                    flush()
                    currentTitle = text
                } else {
                    paragraphs.append(text)
                }
            case .paragraph(let text):
                paragraphs.append(text)
            }
        }
        flush()
        // Untitled opening text: called after the document when it's all there is.
        for i in chapters.indices where chapters[i].title.isEmpty {
            chapters[i].title = chapters.count == 1 ? title : (i == 0 ? "Introduction" : "Part \(i + 1)")
        }
        return SpokenDocument(title: title, author: author, chapters: chapters, cover: cover)
    }

    // MARK: Plain text

    static let chapterWords = #"^(chapter|part|book|volume|prologue|epilogue|introduction|preface|foreword|afterword|appendix|conclusion|interlude|acknowledg(e)?ments)\b"#

    /// Paragraphs at blank lines (lines inside one are joined), or one per line when the text has
    /// no blank lines. Short lines starting "Chapter", "Part", "Prologue"… are headings.
    public static func blocks(plainText text: String) -> [DocumentBlock] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        let hasBlankLines = lines.contains { $0.trimmingCharacters(in: .whitespaces).isEmpty }
        var blocks: [DocumentBlock] = []
        var current: [String] = []
        func flush() {
            guard !current.isEmpty else { return }
            let joined = current.joined(separator: " ")
            current = []
            blocks.append(isPlainHeading(joined) ? .heading(level: 1, text: joined) : .paragraph(joined))
        }
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { flush(); continue }
            if !hasBlankLines || isPlainHeading(line) { flush(); current = [line]; flush(); continue }
            current.append(line)
        }
        flush()
        return blocks
    }

    public static func isPlainHeading(_ line: String) -> Bool {
        line.count <= 70 && line.range(of: chapterWords, options: [.regularExpression, .caseInsensitive]) != nil
            && !line.hasSuffix(",") && words(in: line) <= 10
    }

    // MARK: Markdown

    public static func blocks(markdown: String) -> [DocumentBlock] {
        var lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var blocks: [DocumentBlock] = []
        // YAML front matter: keep its title as a heading, drop the rest.
        if lines.first?.trimmingCharacters(in: .whitespaces) == "---", let end = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) {
            for line in lines[1..<end] where line.lowercased().hasPrefix("title:") {
                let t = line.dropFirst(6).trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
                if !t.isEmpty { blocks.append(.heading(level: 0, text: t)) }
            }
            lines.removeSubrange(0...end)
        }
        var paragraph: [String] = []
        var fence: String?
        func flush() {
            guard !paragraph.isEmpty else { return }
            let text = cleanInline(paragraph.joined(separator: " "))
            paragraph = []
            if !text.isEmpty { blocks.append(.paragraph(text)) }
        }
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let f = fence {
                if line.hasPrefix(f) { fence = nil }
                continue
            }
            if line.hasPrefix("```") || line.hasPrefix("~~~") { flush(); fence = String(line.prefix(3)); continue }
            if line.isEmpty { flush(); continue }
            if let m = line.range(of: #"^#{1,6}\s+"#, options: .regularExpression) {
                flush()
                let level = line[m].filter { $0 == "#" }.count
                let text = cleanInline(String(line[m.upperBound...]).replacingOccurrences(of: #"\s+#+\s*$"#, with: "", options: .regularExpression))
                if !text.isEmpty { blocks.append(.heading(level: level, text: text)) }
                continue
            }
            // Setext headings: a single line underlined with === or ---.
            if paragraph.count == 1, line.range(of: #"^(=+|-+)$"#, options: .regularExpression) != nil {
                let text = cleanInline(paragraph[0])
                paragraph = []
                blocks.append(.heading(level: line.hasPrefix("=") ? 1 : 2, text: text))
                continue
            }
            if line.range(of: #"^([-*_])(\s*\1){2,}$"#, options: .regularExpression) != nil { flush(); continue }
            if line.hasPrefix("|") || line.range(of: #"^[^|]+\|[^|]+"#, options: .regularExpression) != nil && line.contains(" | ") {
                flush()
                if line.range(of: #"^\|?[\s:|-]+\|?$"#, options: .regularExpression) != nil { continue }
                let cells = line.split(separator: "|").map { cleanInline(String($0)) }.filter { !$0.isEmpty }
                if !cells.isEmpty { blocks.append(.paragraph(cells.joined(separator: ", "))) }
                continue
            }
            if let m = line.range(of: #"^([-*+]|\d{1,3}[.)])\s+"#, options: .regularExpression) {
                flush()
                paragraph = [String(line[m.upperBound...])]
                continue
            }
            var content = line
            while content.hasPrefix(">") { content = String(content.dropFirst()).trimmingCharacters(in: .whitespaces) }
            if content.range(of: #"^\[[^\]]+\]:\s*\S+"#, options: .regularExpression) != nil { continue } // link reference
            paragraph.append(content)
        }
        flush()
        return blocks
    }

    /// Markdown inline syntax and HTML tags out, the words in.
    public static func cleanInline(_ s: String) -> String {
        var t = s
        let rules: [(String, String)] = [
            (#"!\[[^\]]*\]\([^)]*\)"#, ""),
            (#"\[\^[^\]]+\]"#, ""),
            (#"\[([^\]]+)\]\([^)]*\)"#, "$1"),
            (#"\[([^\]]+)\]\[[^\]]*\]"#, "$1"),
            (#"<https?://[^>]+>"#, ""),
            (#"<[^>]+>"#, ""),
            (#"(\*\*|__)(.+?)\1"#, "$2"),
            (#"(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?![\w*])"#, "$1"),
            (#"(?<![\w_])_(?!\s)(.+?)(?<!\s)_(?![\w_])"#, "$1"),
            (#"~~(.+?)~~"#, "$1"),
            (#"`+([^`]*)`+"#, "$1"),
            (#"\\([\\`*_{}\[\]()#+\-.!>|])"#, "$1"),
        ]
        for (pattern, template) in rules {
            t = t.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
        }
        return collapse(HTMLParser.decodeEntities(t))
    }

    static func collapse(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: HTML

    static let skippedElements: Set<String> = ["script", "style", "head", "title", "nav", "svg", "math", "noscript", "template", "button", "select", "form"]
    static let blockElements: Set<String> = [
        "p", "div", "section", "article", "main", "header", "footer", "aside", "li", "ul", "ol", "blockquote", "pre", "table", "tr",
        "td", "th", "dl", "dt", "dd", "figure", "figcaption", "body", "html", "br", "hr", "hgroup", "address", "center", "caption",
    ]

    public static func blocks(html: String) -> [DocumentBlock] {
        blocks(nodes: HTMLParser.parse(html))
    }

    static func blocks(nodes: [HTMLNode]) -> [DocumentBlock] {
        var out: [DocumentBlock] = []
        var buffer = ""
        func flush() {
            let t = collapse(buffer)
            buffer = ""
            if !t.isEmpty { out.append(.paragraph(t)) }
        }
        func walk(_ nodes: [HTMLNode]) {
            for node in nodes {
                switch node {
                case .text(let t):
                    buffer += t
                case .element(let name, let attrs, let children):
                    let local = name.split(separator: ":").last.map(String.init) ?? name
                    if skippedElements.contains(local) || attrs["hidden"] != nil || attrs["aria-hidden"] == "true" { continue }
                    if let type = attrs["epub:type"], type.contains("pagebreak") || type.contains("footnote") || type.contains("noteref") { continue }
                    if local.count == 2, local.hasPrefix("h"), let level = Int(local.dropFirst()), (1...6).contains(level) {
                        flush()
                        let t = collapse(inlineText(children))
                        if !t.isEmpty { out.append(.heading(level: level, text: t)) }
                    } else if blockElements.contains(local) {
                        flush()
                        walk(children)
                        flush()
                    } else {
                        walk(children)
                    }
                }
            }
        }
        walk(nodes)
        flush()
        return out
    }

    static func inlineText(_ nodes: [HTMLNode]) -> String {
        nodes.map { node -> String in
            switch node {
            case .text(let t): return t
            case .element(let name, _, let children):
                if skippedElements.contains(name) { return "" }
                return (name == "br" ? " " : "") + inlineText(children)
            }
        }.joined()
    }

    // MARK: Word (.docx)

    public static func docx(_ data: Data, fallbackTitle: String) throws -> SpokenDocument {
        let zip: ZipArchive
        do { zip = try ZipArchive(data: data) } catch { throw ToolFailure("This Word document is damaged.", suggestion: "Open it in Word or Pages and save it again.") }
        guard zip.contains("word/document.xml") else {
            throw ToolFailure("This isn't a Word document FileCaddy can read.", suggestion: "Open it in Word or Pages and save it as .docx again.")
        }
        // Heading levels by style: outline level, or a style named "heading 2".
        var styleLevels: [String: Int] = [:]
        if let styles = try? zip.text("word/styles.xml") {
            for case .element(_, let attrs, let children) in elements(named: "w:style", in: HTMLParser.parse(styles)) {
                guard let id = attrs["w:styleid"] else { continue }
                if let lvl = first("w:outlinelvl", in: children).flatMap({ Int($0.1["w:val"] ?? "") }), lvl < 9 {
                    styleLevels[id] = lvl + 1
                } else if let name = first("w:name", in: children)?.1["w:val"]?.lowercased() {
                    if name == "title" { styleLevels[id] = 0 }
                    if name.hasPrefix("heading "), let n = Int(name.dropFirst(8)) { styleLevels[id] = n }
                }
            }
        }
        var blocks: [DocumentBlock] = []
        let body = HTMLParser.parse(try zip.text("word/document.xml"))
        for case .element(_, _, let children) in elements(named: "w:p", in: body) {
            let text = collapse(docxText(children))
            guard !text.isEmpty else { continue }
            var level: Int?
            if let pPr = first("w:ppr", in: children)?.2 {
                if let lvl = first("w:outlinelvl", in: pPr).flatMap({ Int($0.1["w:val"] ?? "") }), lvl < 9 { level = lvl + 1 }
                if level == nil, let style = first("w:pstyle", in: pPr)?.1["w:val"] {
                    level = styleLevels[style] ?? (style.lowercased() == "title" ? 0 : style.lowercased().hasPrefix("heading") ? Int(style.dropFirst(7)) : nil)
                }
            }
            blocks.append(level.map { .heading(level: $0, text: text) } ?? .paragraph(text))
        }
        var title: String?, author: String?
        if let core = try? zip.text("docProps/core.xml") {
            let nodes = HTMLParser.parse(core)
            title = first("dc:title", in: nodes).map { collapse(inlineText($0.2)) }.flatMap { $0.isEmpty ? nil : $0 }
            author = first("dc:creator", in: nodes).map { collapse(inlineText($0.2)) }.flatMap { $0.isEmpty ? nil : $0 }
        }
        return document(blocks, fallbackTitle: fallbackTitle, author: author, title: title)
    }

    private static func docxText(_ nodes: [HTMLNode]) -> String {
        var s = ""
        for node in nodes {
            guard case .element(let name, _, let children) = node else { continue }
            switch name {
            case "w:t": s += inlineText(children)
            case "w:tab", "w:br", "w:cr": s += " "
            case "w:ppr", "w:rpr", "w:deltext", "w:instrtext", "w:txbxcontent", "w:footnotereference", "w:fldchar": break
            default: s += docxText(children)
            }
        }
        return s
    }

    // MARK: EPUB

    public static func epub(_ data: Data, fallbackTitle: String) throws -> SpokenDocument {
        let zip: ZipArchive
        do { zip = try ZipArchive(data: data) } catch { throw ToolFailure("This EPUB is damaged.", suggestion: "Try exporting it again from the app that made it.") }
        guard let container = try? zip.text("META-INF/container.xml"),
              let rootfile = first("rootfile", in: HTMLParser.parse(container))?.1["full-path"],
              let opfText = try? zip.text(rootfile) else {
            throw ToolFailure("This EPUB has no table of contents FileCaddy can read.", suggestion: "Try exporting it again from the app that made it.")
        }
        // Font obfuscation is fine; encrypted chapters mean DRM.
        if let encryption = try? zip.text("META-INF/encryption.xml"),
           encryption.range(of: #"URI="[^"]*\.x?html?""#, options: .regularExpression) != nil {
            throw ToolFailure("This book is copy-protected (DRM), so it can't be read aloud here.", suggestion: "Use a DRM-free EPUB.")
        }
        let opfDir = (rootfile as NSString).deletingLastPathComponent
        let opf = HTMLParser.parse(opfText)
        let title = first("dc:title", in: opf).map { collapse(inlineText($0.2)) }
        let author = first("dc:creator", in: opf).map { collapse(inlineText($0.2)) }

        struct Item { let href: String; let type: String; let properties: String }
        var manifest: [String: Item] = [:]
        for case .element(_, let a, _) in elements(named: "item", in: opf) {
            guard let id = a["id"], let href = a["href"] else { continue }
            manifest[id] = Item(href: resolve(href, from: opfDir), type: a["media-type"] ?? "", properties: a["properties"] ?? "")
        }
        var cover: AudioTags.Artwork?
        let coverID = manifest.first { $0.value.properties.split(separator: " ").contains("cover-image") }?.key
            ?? elements(named: "meta", in: opf).compactMap { node -> String? in
                guard case .element(_, let a, _) = node, a["name"] == "cover" else { return nil }
                return a["content"]
            }.first
        if let coverID, let item = manifest[coverID], let bytes = try? zip.read(item.href) { cover = AudioTags.Artwork.sniff(bytes) }

        // Chapter names from the table of contents (EPUB 3 nav, else EPUB 2 NCX).
        var tocTitles: [String: String] = [:]
        if let nav = manifest.values.first(where: { $0.properties.split(separator: " ").contains("nav") }), let navText = try? zip.text(nav.href) {
            let dir = (nav.href as NSString).deletingLastPathComponent
            let navs = elements(named: "nav", in: HTMLParser.parse(navText))
            let toc = navs.first { node in
                if case .element(_, let a, _) = node { return (a["epub:type"] ?? a["role"] ?? "").contains("toc") }
                return false
            } ?? navs.first
            if let toc {
                for case .element(_, let a, let children) in elements(named: "a", in: [toc]) {
                    guard let href = a["href"] else { continue }
                    let key = resolve(String(href.split(separator: "#", omittingEmptySubsequences: false)[0]), from: dir)
                    let name = collapse(inlineText(children))
                    if tocTitles[key] == nil, !name.isEmpty { tocTitles[key] = name }
                }
            }
        }
        if tocTitles.isEmpty, let ncx = manifest.values.first(where: { $0.type == "application/x-dtbncx+xml" }), let ncxText = try? zip.text(ncx.href) {
            let dir = (ncx.href as NSString).deletingLastPathComponent
            for case .element(_, _, let children) in elements(named: "navpoint", in: HTMLParser.parse(ncxText), nested: true) {
                guard let label = first("navlabel", in: children), let src = first("content", in: children)?.1["src"] else { continue }
                let key = resolve(String(src.split(separator: "#", omittingEmptySubsequences: false)[0]), from: dir)
                let name = collapse(inlineText(label.2))
                if tocTitles[key] == nil, !name.isEmpty { tocTitles[key] = name }
            }
        }

        var parts: [(title: String?, blocks: [DocumentBlock])] = []
        for case .element(_, let a, _) in elements(named: "itemref", in: opf) {
            guard let idref = a["idref"], let item = manifest[idref], a["linear"] != "no",
                  item.type.contains("html") || item.href.lowercased().hasSuffix("html") else { continue }
            guard let html = try? zip.text(item.href) else { continue }
            let b = blocks(html: html)
            guard b.contains(where: { if case .paragraph = $0 { return true }; return false }) || tocTitles[item.href] != nil else { continue }
            parts.append((tocTitles[item.href], b))
        }
        guard !parts.isEmpty else { throw ToolFailure("This EPUB has no text to read.", suggestion: "Books made only of pictures can't be read aloud.") }
        if parts.count == 1 {
            return document(parts[0].blocks, fallbackTitle: fallbackTitle, author: author, cover: cover, title: title)
        }
        var chapters: [SpokenDocument.Chapter] = []
        for (i, part) in parts.enumerated() {
            var b = part.blocks
            var name = part.title
            if name == nil, case .heading(_, let text)? = b.first { name = text }
            if case .heading(_, let text)? = b.first, text == name { b.removeFirst() }
            let text = b.map { block -> String in
                switch block { case .heading(_, let t), .paragraph(let t): return t }
            }.joined(separator: "\n\n")
            chapters.append(SpokenDocument.Chapter(title: name ?? "Chapter \(i + 1)", text: text))
        }
        return SpokenDocument(title: title.flatMap { $0.isEmpty ? nil : $0 } ?? fallbackTitle, author: author.flatMap { $0.isEmpty ? nil : $0 },
                              chapters: chapters, cover: cover)
    }

    /// An href inside an archive, relative to `dir`, with %-escapes, "." and ".." resolved.
    static func resolve(_ href: String, from dir: String) -> String {
        let decoded = href.removingPercentEncoding ?? href
        var parts = dir.isEmpty || decoded.hasPrefix("/") ? [] : dir.split(separator: "/").map(String.init)
        for p in decoded.split(separator: "/") {
            if p == ".." { if !parts.isEmpty { parts.removeLast() } } else if p != "." { parts.append(String(p)) }
        }
        return parts.joined(separator: "/")
    }

    // MARK: XML helpers (HTMLParser lowercases names)

    /// Every element with this name, in document order. Not inside each other unless `nested`.
    static func elements(named name: String, in nodes: [HTMLNode], nested: Bool = false) -> [HTMLNode] {
        var out: [HTMLNode] = []
        for node in nodes {
            guard case .element(let n, _, let children) = node else { continue }
            if n == name { out.append(node) }
            if n != name || nested { out += elements(named: name, in: children, nested: nested) }
        }
        return out
    }

    static func first(_ name: String, in nodes: [HTMLNode]) -> (String, [String: String], [HTMLNode])? {
        for node in nodes {
            guard case .element(let n, let a, let children) = node else { continue }
            if n == name { return (n, a, children) }
            if let found = first(name, in: children) { return found }
        }
        return nil
    }

    // MARK: PDF text

    /// PDF page text has a line break at the end of every printed line. Joins lines into paragraphs,
    /// mends words hyphenated across lines and drops lines that are only a page number.
    public static func reflow(pdfText: String) -> [DocumentBlock] {
        let lines = pdfText.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let longest = lines.map(\.count).max() ?? 0
        var blocks: [DocumentBlock] = []
        var current = ""
        func flush() {
            let t = collapse(current)
            current = ""
            guard !t.isEmpty else { return }
            blocks.append(isPlainHeading(t) ? .heading(level: 1, text: t) : .paragraph(t))
        }
        for (i, line) in lines.enumerated() {
            if line.isEmpty || line.range(of: #"^\d{1,4}$"#, options: .regularExpression) != nil { flush(); continue }
            if isPlainHeading(line) { flush(); current = line; flush(); continue }
            if current.hasSuffix("-"), let next = line.first, next.isLowercase {
                current.removeLast()
                current += line
            } else {
                current += current.isEmpty ? line : " " + line
            }
            // A short line ending a sentence closes its paragraph.
            let next = i + 1 < lines.count ? lines[i + 1] : ""
            if line.count < longest * 7 / 10, let last = line.last, ".!?:\"”’".contains(last), next.first?.isUppercase ?? true { flush() }
        }
        flush()
        return blocks
    }

    // MARK: Speaking

    /// What to say, in order: each chapter's title (when wanted), a pause, its paragraphs (long ones
    /// cut at sentence ends, so no single request is too long), and a longer pause between chapters.
    public static func pieces(_ doc: SpokenDocument, chapterTitles: Bool, maxLength: Int = 1000) -> [SpeechPiece] {
        var out: [SpeechPiece] = []
        for (i, chapter) in doc.chapters.enumerated() {
            out.append(.chapter(i))
            if i > 0 { out.append(.pause(1.2)) }
            if chapterTitles, !chapter.title.isEmpty {
                out.append(.text(chapter.title))
                out.append(.pause(0.8))
            }
            let paragraphs = chapter.text.components(separatedBy: "\n\n").map(collapse).filter { !$0.isEmpty }
            for (k, paragraph) in paragraphs.enumerated() {
                if k > 0 { out.append(.pause(0.35)) }
                for piece in split(paragraph, maxLength: maxLength) { out.append(.text(piece)) }
            }
        }
        return out
    }

    /// Cuts text at sentence ends (then commas, then spaces) into pieces of at most `maxLength`.
    public static func split(_ text: String, maxLength: Int) -> [String] {
        guard text.count > maxLength else { return [text] }
        var pieces: [String] = []
        var current = ""
        let sentences = text.replacingOccurrences(of: #"([.!?…;])\s+"#, with: "$1\u{1}", options: .regularExpression)
            .split(separator: "\u{1}").map(String.init)
        func add(_ s: String) {
            if current.isEmpty { current = s } else if current.count + 1 + s.count <= maxLength { current += " " + s } else { pieces.append(current); current = s }
        }
        for sentence in sentences {
            if sentence.count <= maxLength { add(sentence); continue }
            var rest = Substring(sentence)
            while rest.count > maxLength {
                let window = rest.prefix(maxLength)
                var cut = window.lastIndex(of: ",").map { rest.index(after: $0) } ?? window.lastIndex(of: " ") ?? window.endIndex
                if cut == rest.startIndex { cut = window.endIndex }
                add(rest[..<cut].trimmingCharacters(in: .whitespaces))
                rest = rest[cut...]
            }
            let tail = rest.trimmingCharacters(in: .whitespaces)
            if !tail.isEmpty { add(tail) }
        }
        if !current.isEmpty { pieces.append(current) }
        return pieces
    }
}
