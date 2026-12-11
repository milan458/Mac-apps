import Foundation

/// Writes reflowable EPUB 3 books: chapters of XHTML made from text blocks (headings, paragraphs,
/// lists, tables, pictures), a table of contents (nav, plus an NCX for older readers), and the
/// package file. The mimetype is the first entry, stored uncompressed, as e-readers require.
/// `EPUBBook` reads the result back.
public enum EPUBWriter {
    public struct Chapter: Sendable, Equatable {
        public var title: String
        public var blocks: [MarkdownBlock]

        public init(title: String, blocks: [MarkdownBlock]) {
            self.title = title
            self.blocks = blocks
        }
    }

    public struct Picture: Sendable, Equatable {
        /// File name inside the book ("page-3-1.jpg"); `.image` blocks refer to it by this name.
        public var name: String
        public var data: Data
        /// "image/jpeg" or "image/png".
        public var mediaType: String

        public init(name: String, data: Data, mediaType: String) {
            self.name = name
            self.data = data
            self.mediaType = mediaType
        }
    }

    public struct Book: Sendable {
        public var title: String
        public var author: String?
        /// BCP 47 language tag ("en").
        public var language: String
        public var chapters: [Chapter]
        public var pictures: [Picture]
        public var identifier: String

        public init(title: String, author: String? = nil, language: String = "en", chapters: [Chapter], pictures: [Picture] = [],
                    identifier: String = "urn:uuid:" + UUID().uuidString.lowercased()) {
            self.title = title
            self.author = author
            self.language = language
            self.chapters = chapters
            self.pictures = pictures
            self.identifier = identifier
        }
    }

    // MARK: Chapters from a document's blocks

    /// Splits blocks into chapters at headings: at the highest heading level used at least twice
    /// (so one title heading on top doesn't make a one-chapter book). Text before the first such
    /// heading becomes an opening chapter named `title`. Chapters over `maxCharacters` are split
    /// into parts, so e-readers don't slow down on huge files.
    public static func chapters(from blocks: [MarkdownBlock], title: String, maxCharacters: Int = 60_000) -> [Chapter] {
        var levelCounts: [Int: Int] = [:]
        for case .heading(let level, _) in blocks { levelCounts[level, default: 0] += 1 }
        let splitLevel = levelCounts.keys.sorted().first { levelCounts[$0]! >= 2 }
        var chapters: [Chapter] = []
        var current = Chapter(title: title, blocks: [])
        for block in blocks {
            if case .heading(let level, let runs) = block, level == splitLevel {
                if !current.blocks.isEmpty { chapters.append(current) }
                current = Chapter(title: plain(runs), blocks: [])
            }
            current.blocks.append(block)
        }
        if !current.blocks.isEmpty { chapters.append(current) }

        // Shift heading levels so each chapter's own heading is a level 1 heading.
        let shift = (splitLevel ?? (levelCounts.keys.min() ?? 1)) - 1
        var out: [Chapter] = []
        for chapter in chapters {
            let blocks = chapter.blocks.map { block -> MarkdownBlock in
                if case .heading(let level, let runs) = block { return .heading(min(6, max(1, level - shift)), runs) }
                return block
            }
            var part: [MarkdownBlock] = []
            var size = 0
            var parts: [[MarkdownBlock]] = []
            for block in blocks {
                let n = characters(block)
                if size + n > maxCharacters && !part.isEmpty {
                    parts.append(part)
                    part = []
                    size = 0
                }
                part.append(block)
                size += n
            }
            if !part.isEmpty { parts.append(part) }
            for (i, p) in parts.enumerated() {
                out.append(Chapter(title: parts.count > 1 && i > 0 ? "\(chapter.title) (\(i + 1))" : chapter.title, blocks: p))
            }
        }
        return out
    }

    static func characters(_ block: MarkdownBlock) -> Int {
        switch block {
        case .heading(_, let r), .paragraph(let r), .quote(let r), .listItem(_, _, _, let r): return r.reduce(0) { $0 + $1.text.count }
        case .code(let s, _): return s.count
        case .table(let rows): return rows.reduce(0) { $0 + $1.reduce(0) { $0 + $1.reduce(0) { $0 + $1.text.count } } }
        case .image: return 200
        case .rule: return 1
        }
    }

    static func plain(_ runs: [MarkdownRun]) -> String {
        runs.map(\.text).joined().replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
    }

    // MARK: Pictures among PDF lines

    static let marker: Character = "\u{FFFC}"

    /// Adds a placeholder line for each picture at the end of its page's text (0-based pages), so
    /// `PDFTextLayout.blocks` keeps it in reading order; `placingPictures` then turns the
    /// placeholders into `.image` blocks. `pageHeights` is used for pages that have no text.
    public static func addingPictures(_ lines: [PDFTextLine], pictures: [(page: Int, name: String)],
                                      pageHeights: [Int: Double] = [:]) -> [PDFTextLine] {
        guard !pictures.isEmpty else { return lines }
        let sizes = lines.map(\.fontSize).sorted()
        let size = sizes.isEmpty ? 12 : sizes[sizes.count / 2]
        var out = lines
        for picture in pictures {
            let insertAt = (out.lastIndex { $0.page <= picture.page }).map { $0 + 1 } ?? 0
            let height = pageHeights[picture.page] ?? out.first { $0.page == picture.page }?.pageHeight ?? 792
            var top = height * 0.5
            if insertAt > 0, out[insertAt - 1].page == picture.page { top = out[insertAt - 1].bottom + 1 }
            top = min(max(top, height * 0.1), height * 0.85)
            let run = MarkdownRun("\(marker)\(picture.name)\(marker)")
            out.insert(PDFTextLine(runs: [run], page: picture.page, x: 0, top: top, bottom: top + size,
                                   pageHeight: height, fontSize: size), at: insertAt)
        }
        return out
    }

    /// Turns picture placeholders inside blocks into `.image` blocks of their own, splitting a
    /// paragraph around them when the picture sat in the middle of it.
    public static func placingPictures(_ blocks: [MarkdownBlock]) -> [MarkdownBlock] {
        var out: [MarkdownBlock] = []
        for block in blocks {
            switch block {
            case .paragraph(let runs):
                var part: [MarkdownRun] = []
                for run in runs {
                    let names = pictureNames(in: run.text)
                    guard !names.isEmpty else { part.append(run); continue }
                    let pieces = run.text.split(separator: marker, omittingEmptySubsequences: false)
                    // Pieces alternate: text, name, text, name, text.
                    for (i, piece) in pieces.enumerated() {
                        if i % 2 == 0 {
                            if !piece.isEmpty { var r = run; r.text = String(piece); part.append(r) }
                        } else {
                            flush(&part, into: &out)
                            out.append(.image(alt: "", source: String(piece)))
                        }
                    }
                }
                flush(&part, into: &out)
            case .heading(let l, let runs):
                let cleaned = strip(runs)
                if !cleaned.allSatisfy({ $0.text.trimmingCharacters(in: .whitespaces).isEmpty }) { out.append(.heading(l, cleaned)) }
                out += runs.flatMap { pictureNames(in: $0.text) }.map { .image(alt: "", source: $0) }
            case .listItem(let o, let d, let n, let runs):
                out.append(.listItem(ordered: o, depth: d, number: n, strip(runs)))
                out += runs.flatMap { pictureNames(in: $0.text) }.map { .image(alt: "", source: $0) }
            default:
                out.append(block)
            }
        }
        return out
    }

    static func flush(_ part: inout [MarkdownRun], into out: inout [MarkdownBlock]) {
        while let last = part.last, last.text.trimmingCharacters(in: .whitespaces).isEmpty { part.removeLast() }
        while let first = part.first, first.text.trimmingCharacters(in: .whitespaces).isEmpty { part.removeFirst() }
        if !part.isEmpty { out.append(.paragraph(part)) }
        part = []
    }

    static func pictureNames(in text: String) -> [String] {
        guard text.contains(marker) else { return [] }
        let pieces = text.split(separator: marker, omittingEmptySubsequences: false)
        return pieces.enumerated().filter { $0.offset % 2 == 1 }.map { String($0.element) }
    }

    static func strip(_ runs: [MarkdownRun]) -> [MarkdownRun] {
        runs.compactMap { r in
            guard r.text.contains(marker) else { return r }
            let pieces = r.text.split(separator: marker, omittingEmptySubsequences: false)
            var c = r
            c.text = pieces.enumerated().filter { $0.offset % 2 == 0 }.map { String($0.element) }.joined()
            return c.text.isEmpty ? nil : c
        }
    }

    // MARK: Writing

    public static func write(_ book: Book, date: Date = Date()) throws -> Data {
        guard !book.chapters.isEmpty else { throw ToolFailure("There's no text to put in the book.") }
        var zip = PackageZipWriter()
        try zip.add("mimetype", data: Data("application/epub+zip".utf8), compress: false, date: date)
        try zip.add("META-INF/container.xml", data: Data((xmlHeader
            + "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles>"
            + "<rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/>"
            + "</rootfiles></container>").utf8), date: date)

        let lang = esc(book.language.isEmpty ? "en" : book.language)
        let title = esc(book.title.isEmpty ? "Untitled" : book.title)
        let files = book.chapters.indices.map { String(format: "chapter-%03d.xhtml", $0 + 1) }
        let known = Set(book.pictures.map(\.name))

        // Package file.
        var stamp = ISO8601DateFormatter().string(from: date)
        if stamp.count > 20 { stamp = String(stamp.prefix(19)) + "Z" }
        var opf = xmlHeader + "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" unique-identifier=\"bookid\" xml:lang=\"\(lang)\">"
        opf += "<metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">"
        opf += "<dc:identifier id=\"bookid\">\(esc(book.identifier))</dc:identifier><dc:title>\(title)</dc:title><dc:language>\(lang)</dc:language>"
        if let author = book.author, !author.isEmpty { opf += "<dc:creator>\(esc(author))</dc:creator>" }
        opf += "<meta property=\"dcterms:modified\">\(stamp)</meta></metadata><manifest>"
        opf += "<item id=\"nav\" href=\"nav.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/>"
        opf += "<item id=\"ncx\" href=\"toc.ncx\" media-type=\"application/x-dtbncx+xml\"/>"
        opf += "<item id=\"css\" href=\"style.css\" media-type=\"text/css\"/>"
        for (i, f) in files.enumerated() { opf += "<item id=\"c\(i + 1)\" href=\"text/\(f)\" media-type=\"application/xhtml+xml\"/>" }
        for (i, p) in book.pictures.enumerated() {
            opf += "<item id=\"img\(i + 1)\" href=\"images/\(esc(p.name))\" media-type=\"\(esc(p.mediaType))\"/>"
        }
        opf += "</manifest><spine toc=\"ncx\">"
        for i in files.indices { opf += "<itemref idref=\"c\(i + 1)\"/>" }
        opf += "</spine></package>"
        try zip.add("OEBPS/content.opf", data: Data(opf.utf8), date: date)

        // Table of contents.
        var nav = xmlHeader + "<!DOCTYPE html>\n<html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\" lang=\"\(lang)\" xml:lang=\"\(lang)\">"
        nav += "<head><meta charset=\"UTF-8\"/><title>\(title)</title><link rel=\"stylesheet\" type=\"text/css\" href=\"style.css\"/></head><body>"
        nav += "<nav epub:type=\"toc\" id=\"toc\"><h1>Contents</h1><ol>"
        for (i, c) in book.chapters.enumerated() { nav += "<li><a href=\"text/\(files[i])\">\(esc(c.title))</a></li>" }
        nav += "</ol></nav></body></html>"
        try zip.add("OEBPS/nav.xhtml", data: Data(nav.utf8), date: date)

        var ncx = xmlHeader + "<ncx xmlns=\"http://www.daisy.org/z3986/2005/ncx/\" version=\"2005-1\"><head>"
        ncx += "<meta name=\"dtb:uid\" content=\"\(esc(book.identifier))\"/><meta name=\"dtb:depth\" content=\"1\"/>"
        ncx += "<meta name=\"dtb:totalPageCount\" content=\"0\"/><meta name=\"dtb:maxPageNumber\" content=\"0\"/></head>"
        ncx += "<docTitle><text>\(title)</text></docTitle><navMap>"
        for (i, c) in book.chapters.enumerated() {
            ncx += "<navPoint id=\"n\(i + 1)\" playOrder=\"\(i + 1)\"><navLabel><text>\(esc(c.title))</text></navLabel><content src=\"text/\(files[i])\"/></navPoint>"
        }
        ncx += "</navMap></ncx>"
        try zip.add("OEBPS/toc.ncx", data: Data(ncx.utf8), date: date)
        try zip.add("OEBPS/style.css", data: Data(style.utf8), date: date)

        for (i, c) in book.chapters.enumerated() {
            var x = xmlHeader + "<!DOCTYPE html>\n<html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\" lang=\"\(lang)\" xml:lang=\"\(lang)\">"
            x += "<head><meta charset=\"UTF-8\"/><title>\(esc(c.title))</title><link rel=\"stylesheet\" type=\"text/css\" href=\"../style.css\"/></head>"
            x += "<body><section epub:type=\"chapter\">" + xhtml(c.blocks, pictures: known) + "</section></body></html>"
            try zip.add("OEBPS/text/\(files[i])", data: Data(x.utf8), date: date)
        }
        for p in book.pictures {
            try zip.add("OEBPS/images/\(p.name)", data: p.data, compress: false, date: date)
        }
        return zip.finish()
    }

    static let xmlHeader = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
    static let style = """
        body { margin: 0 5%; line-height: 1.45; }
        h1, h2, h3, h4, h5, h6 { line-height: 1.2; margin: 1.2em 0 0.5em; page-break-after: avoid; }
        p { margin: 0 0 0.8em; }
        figure { margin: 1em 0; text-align: center; }
        img { max-width: 100%; height: auto; }
        table { border-collapse: collapse; margin: 1em 0; }
        th, td { border: 1px solid #999; padding: 0.2em 0.4em; text-align: left; vertical-align: top; }
        pre { white-space: pre-wrap; font-size: 0.9em; }
        blockquote { margin: 1em 1.5em; font-style: italic; }

        """

    static func esc(_ s: String) -> String { XLSXWorkbook.xmlEscape(s) }

    /// Blocks as XHTML. Pictures not in `pictures` are left out.
    public static func xhtml(_ blocks: [MarkdownBlock], pictures: Set<String>) -> String {
        var out = ""
        var lists: [Bool] = []
        func closeLists(to depth: Int) {
            while lists.count > depth { out += lists.removeLast() ? "</li></ol>" : "</li></ul>" }
        }
        for block in blocks {
            if case .listItem(let ordered, let rawDepth, _, let runs) = block {
                let depth = min(rawDepth, lists.count)
                closeLists(to: depth + 1)
                if lists.count == depth + 1, lists[depth] != ordered { closeLists(to: depth) }
                if lists.count == depth + 1 {
                    out += "</li><li>"
                } else {
                    out += ordered ? "<ol><li>" : "<ul><li>"
                    lists.append(ordered)
                }
                out += inline(runs)
                continue
            }
            closeLists(to: 0)
            switch block {
            case .heading(let level, let runs):
                let l = min(max(level, 1), 6)
                out += "<h\(l)>\(inline(runs))</h\(l)>"
            case .paragraph(let runs):
                let body = inline(runs)
                if !body.isEmpty { out += "<p>\(body)</p>" }
            case .quote(let runs):
                out += "<blockquote><p>\(inline(runs))</p></blockquote>"
            case .code(let text, _):
                out += "<pre><code>\(esc(text))</code></pre>"
            case .table(let rows):
                out += "<table>"
                for (r, row) in rows.enumerated() {
                    let tag = r == 0 ? "th" : "td"
                    out += "<tr>" + row.map { "<\(tag)>\(inline($0))</\(tag)>" }.joined() + "</tr>"
                }
                out += "</table>"
            case .image(let alt, let source):
                guard pictures.contains(source) else { continue }
                out += "<figure><img src=\"../images/\(esc(source))\" alt=\"\(esc(alt))\"/></figure>"
            case .rule:
                out += "<hr/>"
            case .listItem:
                break
            }
        }
        closeLists(to: 0)
        return out
    }

    static func inline(_ runs: [MarkdownRun]) -> String {
        var out = ""
        for run in runs where !run.text.isEmpty {
            var t = esc(run.text).replacingOccurrences(of: "\n", with: "<br/>")
            if run.code { t = "<code>\(t)</code>" }
            if run.bold { t = "<strong>\(t)</strong>" }
            if run.italic { t = "<em>\(t)</em>" }
            if run.strike { t = "<del>\(t)</del>" }
            if let link = run.link, let scheme = URL(string: link)?.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) {
                t = "<a href=\"\(esc(link))\">\(t)</a>"
            }
            out += t
        }
        return out.trimmingCharacters(in: .whitespaces)
    }
}
