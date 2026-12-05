import AppKit
import CoreGraphics
import CoreText
import Foundation
import FitCore
import ImageIO
import PDFKit
import WebKit

/// Reading and writing text documents with AppKit's document types (Word, RTF, OpenDocument,
/// HTML, plain text), Markdown through our own converters, and printing text to PDF pages.
/// Shared by Convert Documents, Markdown to PDF and Convert to Markdown.
enum DocumentSupport {
    static let wordExtensions: Set<String> = ["docx", "docm", "dotx"]
    static let htmlExtensions: Set<String> = ["html", "htm", "xhtml"]
    static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd", "mkdn"]
    static let textExtensions: Set<String> = ["txt", "text"]
    /// Everything Convert Documents opens.
    static let readable: Set<String> = wordExtensions.union(htmlExtensions).union(markdownExtensions).union(textExtensions)
        .union(["doc", "rtf", "odt", "webarchive", "wordml"])

    static func type(forExtension ext: String) -> NSAttributedString.DocumentType? {
        switch ext.lowercased() {
        case "docx", "docm", "dotx": return .officeOpenXML
        case "doc": return .docFormat
        case "rtf": return .rtf
        case "odt": return .openDocument
        case "html", "htm", "xhtml": return .html
        case "webarchive": return .webArchive
        case "wordml": return .wordML
        case "txt", "text": return .plain
        default: return nil
        }
    }

    /// A file's text, trying UTF-8, then what Foundation detects, then Windows Latin 1.
    static func string(from url: URL) throws -> String {
        guard let data = try? Data(contentsOf: url) else { throw ToolFailure.unreadable(url) }
        if let s = String(data: data, encoding: .utf8) { return s }
        var used: String.Encoding = .utf8
        if let s = try? String(contentsOf: url, usedEncoding: &used) { return s }
        if let s = String(data: data, encoding: .windowsCP1252) { return s }
        throw ToolFailure("Couldn't read the text in “\(url.lastPathComponent)”.", suggestion: "Save it as UTF-8 text and try again.")
    }

    /// The body font for documents that have none (plain text): a named font Word knows.
    static var bodyFont: NSFont { NSFont(name: "Helvetica", size: 12) ?? NSFont.systemFont(ofSize: 12) }

    /// Opens a document as styled text. HTML import uses WebKit, so this runs on the main thread.
    @MainActor
    static func read(_ url: URL) throws -> NSAttributedString {
        let ext = url.pathExtension.lowercased()
        if markdownExtensions.contains(ext) {
            let markdown = try string(from: url)
            let body = MarkdownHTML(imageSource: { _ in "" }).html(markdown)
            return try attributed(html: MarkdownHTML.document(body: body, title: url.deletingPathExtension().lastPathComponent, style: "office"))
        }
        if textExtensions.contains(ext) {
            return NSAttributedString(string: try string(from: url), attributes: [.font: bodyFont])
        }
        guard let type = type(forExtension: ext) else { throw ToolFailure.unsupported(url, by: "Convert Documents") }
        var options: [NSAttributedString.DocumentReadingOptionKey: Any] = [.documentType: type]
        if type == .html { options[.characterEncoding] = String.Encoding.utf8.rawValue }
        do {
            if type == .html {
                // Honour a page that says it isn't UTF-8.
                let data = try Data(contentsOf: url)
                if String(data: data, encoding: .utf8) == nil { options[.characterEncoding] = nil }
                return try NSAttributedString(data: data, options: options, documentAttributes: nil)
            }
            return try NSAttributedString(url: url, options: options, documentAttributes: nil)
        } catch {
            throw ToolFailure("Couldn't open “\(url.lastPathComponent)”.",
                              suggestion: "It may be damaged or password-protected. Check it opens in TextEdit, Pages or Word.")
        }
    }

    @MainActor
    static func attributed(html: String) throws -> NSAttributedString {
        let options: [NSAttributedString.DocumentReadingOptionKey: Any] = [
            .documentType: NSAttributedString.DocumentType.html,
            .characterEncoding: String.Encoding.utf8.rawValue,
        ]
        do {
            return try NSAttributedString(data: Data(html.utf8), options: options, documentAttributes: nil)
        } catch {
            throw ToolFailure("Couldn't lay out the document.", suggestion: "Try saving as PDF or HTML instead.")
        }
    }

    /// The document saved in `type` (Word, RTF, OpenDocument, HTML, plain text).
    @MainActor
    static func data(_ text: NSAttributedString, type: NSAttributedString.DocumentType, title: String) throws -> Data {
        var attributes: [NSAttributedString.DocumentAttributeKey: Any] = [.documentType: type]
        if type == .plain || type == .html { attributes[.characterEncoding] = String.Encoding.utf8.rawValue }
        if !title.isEmpty { attributes[.title] = title }
        do {
            return try text.data(from: NSRange(location: 0, length: text.length), documentAttributes: attributes)
        } catch {
            throw ToolFailure("Couldn't save the converted document.", suggestion: "Try another format, such as PDF or RTF.")
        }
    }

    /// Prints styled text onto pages, as TextEdit would, and writes the PDF. Returns the page count.
    @MainActor
    static func printPDF(_ text: NSAttributedString, pageSize: CGSize, margin: CGFloat, to url: URL) throws -> Int {
        let info = NSPrintInfo()
        info.paperSize = pageSize
        info.topMargin = margin
        info.bottomMargin = margin
        info.leftMargin = margin
        info.rightMargin = margin
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url

        let width = pageSize.width - 2 * margin
        // TextKit 1: tables in Word and RTF files lay out only there.
        let view = NSTextView(usingTextLayoutManager: false)
        view.frame = NSRect(x: 0, y: 0, width: width, height: 100)
        view.appearance = NSAppearance(named: .aqua)
        view.drawsBackground = false
        view.isEditable = false
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.textContainerInset = .zero
        view.textContainer?.containerSize = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = true
        view.textStorage?.setAttributedString(text)
        if let layout = view.layoutManager, let container = view.textContainer {
            layout.ensureLayout(for: container)
            let used = layout.usedRect(for: container)
            view.frame = NSRect(x: 0, y: 0, width: width, height: max(ceil(used.maxY) + 4, 100))
        }

        let operation = NSPrintOperation(view: view, printInfo: info)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        guard operation.run(), let doc = PDFDocument(url: url), doc.pageCount > 0 else {
            throw ToolFailure("Couldn't make the PDF.", suggestion: "Try saving as Word or RTF, then print to PDF from Pages or Word.")
        }
        return doc.pageCount
    }

    /// The page size for "a4" or "letter".
    static func pageSize(_ name: String) throws -> CGSize {
        switch name.lowercased() {
        case "a4": return PDFImageHelpers.a4
        case "letter": return PDFImageHelpers.letter
        default: throw ToolFailure("“\(name)” isn't a page size.", suggestion: "Use a4 or letter.")
        }
    }

    /// Writes text as UTF-8, or fails plainly.
    static func write(_ text: String, to url: URL) throws {
        do { try Data(text.utf8).write(to: url) } catch { throw ToolFailure("Couldn't save “\(url.lastPathComponent)”.") }
    }

    static func write(_ data: Data, to url: URL) throws {
        do { try data.write(to: url) } catch { throw ToolFailure("Couldn't save “\(url.lastPathComponent)”.") }
    }

    /// How many pictures a Word file holds (to tell whether a conversion kept them).
    static func wordPictureCount(_ url: URL) -> Int {
        guard let zip = try? PackageZipReader(url: url) else { return 0 }
        return zip.entries.filter { $0.name.hasPrefix("word/media/") && !$0.isDirectory }.count
    }

    static func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
}

// MARK: - Pictures in Markdown

/// Turns the pictures a Markdown file points at into data: addresses, so the page renders without
/// reading other files and without going online. Web pictures are left out unless allowed.
final class MarkdownPictures: @unchecked Sendable {
    let folder: URL
    let allowWeb: Bool
    private(set) var embedded = 0
    private(set) var missing = 0
    private(set) var leftOutOnline = 0
    private(set) var loadedOnline = 0
    static let maxBytes = 25 * 1024 * 1024

    init(folder: URL, allowWeb: Bool) {
        self.folder = folder
        self.allowWeb = allowWeb
    }

    func source(_ address: String) -> String? {
        let trimmed = address.trimmingCharacters(in: .whitespaces)
        let lower = trimmed.lowercased()
        if lower.hasPrefix("data:") { return nil }
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("//") {
            if allowWeb {
                loadedOnline += 1
                return nil
            }
            leftOutOnline += 1
            return ""
        }
        let url: URL
        if lower.hasPrefix("file://"), let u = URL(string: trimmed) {
            url = u
        } else {
            let path = (trimmed.removingPercentEncoding ?? trimmed).components(separatedBy: "#")[0].components(separatedBy: "?")[0]
            url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : folder.appendingPathComponent(path)
        }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber, size.intValue <= Self.maxBytes,
              let data = try? Data(contentsOf: url) else {
            missing += 1
            return ""
        }
        embedded += 1
        return "data:\(Self.mimeType(url.pathExtension));base64," + data.base64EncodedString()
    }

    static func mimeType(_ ext: String) -> String {
        switch ext.lowercased() {
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "svg": return "image/svg+xml"
        case "webp": return "image/webp"
        case "heic", "heif": return "image/heic"
        case "tif", "tiff": return "image/tiff"
        case "bmp": return "image/bmp"
        default: return "image/jpeg"
        }
    }

    var notes: [String] {
        var out: [String] = []
        if missing > 0 { out.append("Couldn't find \(DocumentSupport.plural(missing, "picture")), so \(missing == 1 ? "it was" : "they were") left out.") }
        if leftOutOnline > 0 {
            out.append("Left out \(DocumentSupport.plural(leftOutOnline, "picture")) stored online. Turn on Load pictures from the web to include \(leftOutOnline == 1 ? "it" : "them").")
        }
        return out
    }
}

// MARK: - Paged PDFs from web pages

extension WebPageRenderer {
    struct PageLayout: Decodable {
        let height: Double
        let spans: [[Double]]
    }

    /// Lines of text, pictures, table rows and headings (with the start of what follows) as
    /// [top, bottom] pairs, so page breaks can fall between them.
    static let layoutScript = """
    (function () {
      var sy = window.scrollY || 0, out = [], count = 0;
      function add(r, extra) { if (r && r.height > 0.5) { out.push([r.top + sy, r.bottom + sy + (extra || 0)]); count++; } }
      var root = document.body || document.documentElement;
      if (root) {
        var walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, null);
        var range = document.createRange(), n;
        while ((n = walker.nextNode()) && count < 300000) {
          if (!n.nodeValue || !n.nodeValue.trim()) continue;
          range.selectNodeContents(n);
          var rects = range.getClientRects();
          for (var i = 0; i < rects.length; i++) add(rects[i], 0);
        }
        var atoms = root.querySelectorAll('img, svg, video, canvas, tr, hr, math');
        for (var k = 0; k < atoms.length; k++) add(atoms[k].getBoundingClientRect(), 0);
        var heads = root.querySelectorAll('h1, h2, h3, h4, h5, h6');
        for (var h = 0; h < heads.length; h++) add(heads[h].getBoundingClientRect(), 40);
      }
      var height = Math.max(document.documentElement ? document.documentElement.scrollHeight : 0, document.body ? document.body.scrollHeight : 0);
      return JSON.stringify({ height: height, spans: out });
    })()
    """

    /// The loaded page cut into pages of `pageSize`, breaking between lines rather than through
    /// them. Page numbers start at `firstPageNumber` when given. `truncated` is set when the page
    /// was too long to render whole.
    func pagedPDF(pageSize: CGSize, margin: CGFloat, firstPageNumber: Int?) async throws -> (doc: PDFDocument, truncated: Bool) {
        // Size the view to the whole page first, so the measurements match the PDF.
        try await Task.sleep(nanoseconds: 300_000_000)
        var layout = try await measure()
        let width = webView.frame.width
        let maxHeight = 200_000.0
        webView.frame = CGRect(x: 0, y: 0, width: width, height: CGFloat(min(max(layout.height, 100), maxHeight)))
        try await Task.sleep(nanoseconds: 150_000_000)
        layout = try await measure()
        let data = try await pdf()
        guard let long = PDFDocument(data: data), let page = long.page(at: 0), let cg = page.pageRef else {
            throw ToolFailure("WebKit didn't produce a PDF for this page.")
        }
        let source = cg.getBoxRect(.cropBox)
        guard source.width > 0, source.height > 0 else { throw ToolFailure("The page came out empty.") }

        let content = CGRect(x: margin, y: margin, width: pageSize.width - 2 * margin, height: pageSize.height - 2 * margin)
        let scale = content.width / source.width
        let spans = layout.spans.compactMap { pair -> PageBreaks.Span? in
            pair.count == 2 ? PageBreaks.Span(top: pair[0], bottom: pair[1]) : nil
        }
        let cuts = PageBreaks.cuts(height: Double(source.height), pageHeight: Double(content.height / scale), keep: spans)
        let count = cuts.count - 1
        guard count >= 1, count <= 5000 else {
            throw ToolFailure("This document is too long to cut into pages.", suggestion: "Split it into smaller files first.")
        }

        let out = NSMutableData()
        guard let consumer = CGDataConsumer(data: out as CFMutableData) else { throw ToolFailure("Couldn't create the PDF.") }
        var box = CGRect(origin: .zero, size: pageSize)
        guard let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { throw ToolFailure("Couldn't create the PDF.") }
        for k in 0..<count {
            let top = CGFloat(cuts[k]), bottom = CGFloat(cuts[k + 1])
            let height = (bottom - top) * scale
            ctx.beginPDFPage(nil)
            ctx.saveGState()
            ctx.clip(to: CGRect(x: content.minX, y: content.maxY - height, width: content.width, height: height))
            ctx.translateBy(x: content.minX, y: content.maxY - height)
            ctx.scaleBy(x: scale, y: scale)
            // Source y grows upwards from the bottom of the long page; `bottom` is measured from its top.
            ctx.translateBy(x: -source.minX, y: -(source.maxY - bottom))
            ctx.drawPDFPage(cg)
            ctx.restoreGState()
            if let first = firstPageNumber { Self.drawPageNumber(first + k, in: ctx, pageSize: pageSize, margin: margin) }
            ctx.endPDFPage()
        }
        ctx.closePDF()
        guard let doc = PDFDocument(data: out as Data), doc.pageCount == count else {
            throw ToolFailure("Couldn't cut the document into pages.")
        }
        return (doc, layout.height > maxHeight)
    }

    /// Stops the page loading anything from the internet (pictures, fonts, styles), so turning a
    /// local file into a PDF doesn't go online. Local files still load. Returns false if WebKit
    /// wouldn't take the rules; the page still renders then (Markdown has its web pictures removed
    /// beforehand either way).
    @discardableResult
    func blockWebLoads() async -> Bool {
        // Content rule filters take a small regex subset: no groups or alternation, so one rule per scheme.
        let rules = #"[{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}},"#
            + #"{"trigger":{"url-filter":"^wss?://"},"action":{"type":"block"}},"#
            + #"{"trigger":{"url-filter":"^ftp://"},"action":{"type":"block"}}]"#
        let list: WKContentRuleList? = await withCheckedContinuation { cont in
            WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "FileCaddyOffline",
                                                                     encodedContentRuleList: rules) { list, _ in
                cont.resume(returning: list)
            }
        }
        guard let list else { return false }
        webView.configuration.userContentController.add(list)
        return true
    }

    private func measure() async throws -> PageLayout {
        let value = try await evaluate(Self.layoutScript)
        guard let json = value as? String, let data = json.data(using: .utf8),
              let layout = try? JSONDecoder().decode(PageLayout.self, from: data) else {
            throw ToolFailure("Couldn't measure the page for printing.")
        }
        return layout
    }

    static func drawPageNumber(_ number: Int, in ctx: CGContext, pageSize: CGSize, margin: CGFloat) {
        let font = CTFontCreateWithName("Helvetica" as CFString, 9, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0.45, alpha: 1),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "\(number)", attributes: attrs) as CFAttributedString)
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        ctx.textPosition = CGPoint(x: (pageSize.width - CGFloat(width)) / 2, y: max(margin * 0.45, 12))
        CTLineDraw(line, ctx)
    }
}

// MARK: - Styled text to Markdown

/// Reads styled text (from RTF, OpenDocument, old Word files) as Markdown blocks: headings from
/// header levels or bigger type, lists from text lists, tables from text tables, bold, italic,
/// code fonts, strike-through and links.
enum AttributedMarkdown {
    static func blocks(_ text: NSAttributedString, keepLinks: Bool = true) -> (blocks: [MarkdownBlock], pictures: Int) {
        let ns = text.string as NSString
        let full = NSRange(location: 0, length: ns.length)
        guard full.length > 0 else { return ([], 0) }

        // The body text size: the size most of the characters use.
        var sizes: [CGFloat: Int] = [:]
        text.enumerateAttribute(.font, in: full) { value, range, _ in
            let size = ((value as? NSFont)?.pointSize ?? 12).rounded()
            sizes[size, default: 0] += range.length
        }
        let body = sizes.max { $0.value < $1.value }?.key ?? 12

        var paragraphs: [NSRange] = []
        ns.enumerateSubstrings(in: full, options: [.byParagraphs, .substringNotRequired]) { _, range, _, _ in
            paragraphs.append(range)
        }
        func dominantSize(_ range: NSRange) -> CGFloat {
            var best: (CGFloat, Int) = (body, 0)
            var counts: [CGFloat: Int] = [:]
            text.enumerateAttribute(.font, in: range) { value, r, _ in
                let s = ((value as? NSFont)?.pointSize ?? body).rounded()
                counts[s, default: 0] += r.length
                if counts[s]! > best.1 { best = (s, counts[s]!) }
            }
            return best.0
        }
        let headingSizes = Array(Set(paragraphs.filter { $0.length > 0 && $0.length < 200 }.map(dominantSize).filter { $0 >= body * 1.2 }))
            .sorted(by: >)

        var blocks: [MarkdownBlock] = []
        var pictures = 0
        var code: [String] = []
        var table: (id: ObjectIdentifier, cells: [Int: [Int: [MarkdownRun]]])?

        func flushCode() {
            if !code.isEmpty { blocks.append(.code(code.joined(separator: "\n"), language: nil)); code = [] }
        }
        func flushTable() {
            guard let t = table else { return }
            let rows = t.cells.keys.sorted().map { r -> [[MarkdownRun]] in
                let row = t.cells[r] ?? [:]
                let width = (row.keys.max() ?? -1) + 1
                return (0..<width).map { row[$0] ?? [] }
            }
            if !rows.isEmpty { blocks.append(.table(rows)) }
            table = nil
        }

        for range in paragraphs {
            let style = range.length > 0 ? text.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle : nil
            var runs: [MarkdownRun] = []
            var allMono = true
            text.enumerateAttributes(in: range) { attrs, r, _ in
                if attrs[.attachment] != nil { pictures += 1 }
                var piece = ns.substring(with: r).replacingOccurrences(of: "\u{FFFC}", with: "")
                piece = piece.replacingOccurrences(of: "\u{2028}", with: "\n")
                guard !piece.isEmpty else { return }
                let font = attrs[.font] as? NSFont
                let traits = font?.fontDescriptor.symbolicTraits ?? []
                var run = MarkdownRun(piece)
                run.bold = traits.contains(.bold)
                run.italic = traits.contains(.italic)
                run.code = traits.contains(.monoSpace)
                run.strike = ((attrs[.strikethroughStyle] as? NSNumber)?.intValue ?? 0) != 0
                if keepLinks {
                    if let url = attrs[.link] as? URL { run.link = url.absoluteString } else if let s = attrs[.link] as? String { run.link = s }
                }
                if !run.code && !piece.trimmingCharacters(in: .whitespaces).isEmpty { allMono = false }
                runs.append(run)
            }
            let plain = runs.map(\.text).joined()
            let isBlank = plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

            // Table cells.
            if let cell = style?.textBlocks.compactMap({ $0 as? NSTextTableBlock }).last {
                flushCode()
                let id = ObjectIdentifier(cell.table)
                if table?.id != id { flushTable(); table = (id, [:]) }
                var existing = table?.cells[cell.startingRow]?[cell.startingColumn] ?? []
                if !isBlank {
                    if !existing.isEmpty { existing.append(MarkdownRun(" ")) }
                    existing += runs.map { var r = $0; r.text = r.text.replacingOccurrences(of: "\n", with: " "); return r }
                }
                table?.cells[cell.startingRow, default: [:]][cell.startingColumn] = existing
                continue
            }
            flushTable()

            if allMono && !runs.isEmpty && !isBlank {
                code.append(plain)
                continue
            }
            if isBlank {
                // A blank line inside code stays in the code.
                if !code.isEmpty { code.append("") }
                continue
            }
            flushCode()

            if let lists = style?.textLists, let list = lists.last {
                let marker = list.markerFormat
                let bullets: [NSTextList.MarkerFormat] = [.disc, .circle, .square, .hyphen, .box, .check, .diamond]
                blocks.append(.listItem(ordered: !bullets.contains(marker), depth: max(0, lists.count - 1), number: nil,
                                        stripMarker(runs)))
                continue
            }
            let level: Int?
            if let header = style?.headerLevel, header > 0 {
                level = min(header, 6)
            } else if range.length < 200, let k = headingSizes.firstIndex(of: dominantSize(range)) {
                level = min(k + 1, 6)
            } else {
                level = nil
            }
            if let level {
                blocks.append(.heading(level, runs.map { var r = $0; r.bold = false; return r }))
            } else {
                blocks.append(.paragraph(runs))
            }
        }
        flushTable()
        flushCode()
        return (blocks, pictures)
    }

    /// AppKit writes a list item's marker into its text ("\t•\t", "\t1.\t"): take it off.
    static func stripMarker(_ runs: [MarkdownRun]) -> [MarkdownRun] {
        let text = runs.map(\.text).joined()
        guard let match = text.range(of: "^\\t?[^\\t\\n]{0,10}\\t", options: .regularExpression) else { return runs }
        var left = text.distance(from: match.lowerBound, to: match.upperBound)
        var out: [MarkdownRun] = []
        for var r in runs {
            if left > 0 {
                let n = min(left, r.text.count)
                r.text = String(r.text.dropFirst(n))
                left -= n
            }
            if !r.text.isEmpty { out.append(r) }
        }
        return out
    }
}
