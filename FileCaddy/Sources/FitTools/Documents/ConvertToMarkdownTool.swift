import AppKit
import Foundation
import FitCore
import PDFKit

/// Convert to Markdown: Word files are read straight from their XML (`DOCXMarkdown`), web pages
/// with Web Clipper's `HTMLMarkdown`, PDFs from PDFKit's lines of text (`PDFTextLayout` rebuilds
/// headings, paragraphs and lists), and RTF, OpenDocument and old Word files through AppKit's
/// styled text (`AttributedMarkdown`). One .md file per document, with the text also copyable.
public struct ConvertToMarkdownTool: FileTool {
    public struct Options: ToolOptions {
        public var keepLinks: Bool = true
        /// Web pages only: keep picture links (Markdown can't hold the pictures themselves).
        public var keepImages: Bool = true

        public init() {}

        public static var presets: [ToolPreset<ConvertToMarkdownTool.Options>] {
            var plain = Options(); plain.keepLinks = false; plain.keepImages = false
            return [
                ToolPreset("Markdown", Options()),
                ToolPreset("Text for AI chats", detail: "No links or pictures", plain),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "convert-to-markdown",
        name: "Convert to Markdown",
        summary: "Turn Word files, PDFs and web pages into Markdown for notes or AI chats.",
        categories: [.files, .pdf],
        accepts: [.pdf, .other],
        keywords: ["markdown", "md", "docx to markdown", "pdf to markdown", "html to markdown", "obsidian", "notes", "chatgpt",
                   "ai", "text", "word"],
        pickerRank: 45,
        maxParallel: 2
    )

    public init() {}

    static let inputExtensions: Set<String> = DocumentSupport.wordExtensions.union(DocumentSupport.htmlExtensions)
        .union(["pdf", "doc", "rtf", "odt", "webarchive", "txt"])

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let input = job.input
        let ext = input.pathExtension.lowercased()
        guard Self.inputExtensions.contains(ext) else {
            throw ToolSkip("Convert to Markdown takes Word, PDF, RTF, OpenDocument and web page files, not “\(input.lastPathComponent)”.")
        }
        job.progress(0.1)
        let result = try await Self.markdown(from: input, keepLinks: job.options.keepLinks, keepImages: job.options.keepImages)
        job.progress(0.9)
        let out = job.output(for: input, suffix: "", ext: "md")
        try DocumentSupport.write(result.text, to: out)
        let words = result.text.split(whereSeparator: { $0.isWhitespace }).count
        var notes = ["\(words) word\(words == 1 ? "" : "s") of Markdown."]
        notes += result.notes
        return ToolProduct(files: [ProducedFile(url: out)], notes: notes, text: result.text, detail: result.engine)
    }

    /// A document as Markdown, with notes about anything left out and the engine used.
    static func markdown(from url: URL, keepLinks: Bool, keepImages: Bool) async throws -> (text: String, notes: [String], engine: String) {
        let ext = url.pathExtension.lowercased()
        var notes: [String] = []
        let text: String
        let engine: String
        if DocumentSupport.wordExtensions.contains(ext) {
            let zip: PackageZipReader
            do { zip = try PackageZipReader(url: url) } catch let e as PackageZipError { throw e.failure(for: url.lastPathComponent) }
            let doc: DOCXMarkdown.Result
            do { doc = try DOCXMarkdown.read(zip) } catch let e as PackageZipError { throw e.failure(for: url.lastPathComponent) }
            var blocks = doc.blocks
            if !keepLinks { blocks = blocks.map(Self.withoutLinks) }
            if let title = doc.title, !title.isEmpty, !blocks.contains(where: { if case .heading = $0 { return true } else { return false } }) {
                blocks.insert(.heading(1, [MarkdownRun(title)]), at: 0)
            }
            text = MarkdownWriter.markdown(blocks)
            if doc.pictures > 0 { notes.append("Left out \(DocumentSupport.plural(doc.pictures, "picture")): Markdown is text only.") }
            engine = "Word XML"
        } else if DocumentSupport.htmlExtensions.contains(ext) {
            var html = try DocumentSupport.string(from: url)
            if !keepLinks {
                html = html.replacingOccurrences(of: "<a\\b[^>]*>", with: "", options: [.regularExpression, .caseInsensitive])
                    .replacingOccurrences(of: "</a>", with: "", options: .caseInsensitive)
            }
            // Only the page's body, not its head (title, styles, scripts).
            if let open = html.range(of: "<body", options: .caseInsensitive),
               let start = html[open.upperBound...].firstIndex(of: ">") {
                let end = html.range(of: "</body>", options: [.caseInsensitive, .backwards])?.lowerBound ?? html.endIndex
                if start < end { html = String(html[html.index(after: start)..<end]) }
            }
            text = HTMLMarkdown(baseURL: url, includeImages: keepImages).markdown(fromHTML: html)
                .trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
            engine = "HTML"
        } else if ext == "pdf" {
            let lines = try Self.pdfLines(url)
            guard !lines.isEmpty else {
                throw ToolFailure("“\(url.lastPathComponent)” has no text to convert, only pictures of pages.",
                                  suggestion: "Run Make PDF Searchable on it first, then convert the searchable copy.")
            }
            var blocks = PDFTextLayout.blocks(lines)
            if !keepLinks { blocks = blocks.map(Self.withoutLinks) }
            text = MarkdownWriter.markdown(blocks)
            engine = "PDFKit"
        } else if ext == "txt" {
            text = try DocumentSupport.string(from: url)
            engine = "Text"
        } else {
            let converted = try await Self.styledMarkdown(url, keepLinks: keepLinks)
            text = converted.text
            if converted.pictures > 0 { notes.append("Left out \(DocumentSupport.plural(converted.pictures, "picture")): Markdown is text only.") }
            engine = "AppKit"
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ToolFailure("There's no text in “\(url.lastPathComponent)” to convert.", suggestion: "Check it opens and shows text.")
        }
        return (text, notes, engine)
    }

    @MainActor
    static func styledMarkdown(_ url: URL, keepLinks: Bool) throws -> (text: String, pictures: Int) {
        let styled = try DocumentSupport.read(url)
        let result = AttributedMarkdown.blocks(styled, keepLinks: keepLinks)
        return (MarkdownWriter.markdown(result.blocks), result.pictures)
    }

    static func withoutLinks(_ block: MarkdownBlock) -> MarkdownBlock {
        func strip(_ runs: [MarkdownRun]) -> [MarkdownRun] { runs.map { var r = $0; r.link = nil; return r } }
        switch block {
        case .heading(let l, let runs): return .heading(l, strip(runs))
        case .paragraph(let runs): return .paragraph(strip(runs))
        case .listItem(let o, let d, let n, let runs): return .listItem(ordered: o, depth: d, number: n, strip(runs))
        case .quote(let runs): return .quote(strip(runs))
        case .table(let rows): return .table(rows.map { $0.map(strip) })
        default: return block
        }
    }

    /// Every line of text in a PDF with its position, size and style.
    static func pdfLines(_ url: URL) throws -> [PDFTextLine] {
        let doc = try PDFSupport.open(url)
        var lines: [PDFTextLine] = []
        for index in 0..<doc.pageCount {
            guard let page = doc.page(at: index) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            guard let all = page.selection(for: bounds) else { continue }
            for selection in all.selectionsByLine() {
                guard let string = selection.string, !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                let box = selection.bounds(for: page)
                var runs: [MarkdownRun] = []
                var size: CGFloat = 0
                var sizeChars = 0
                var boldChars = 0, monoChars = 0, total = 0
                if let styled = selection.attributedString, styled.length > 0 {
                    styled.enumerateAttributes(in: NSRange(location: 0, length: styled.length)) { attrs, range, _ in
                        let piece = (styled.string as NSString).substring(with: range).replacingOccurrences(of: "\n", with: " ")
                        guard !piece.isEmpty else { return }
                        let font = attrs[.font] as? NSFont
                        let traits = font?.fontDescriptor.symbolicTraits ?? []
                        var run = MarkdownRun(piece)
                        run.bold = traits.contains(.bold) || (font?.fontName.lowercased().contains("bold") ?? false)
                        run.italic = traits.contains(.italic) || (font?.fontName.lowercased().contains("italic") ?? false)
                        let mono = traits.contains(.monoSpace) || ["courier", "menlo", "consolas", "monaco", "mono"].contains { font?.fontName.lowercased().contains($0) ?? false }
                        if let link = attrs[.link] as? URL { run.link = link.absoluteString }
                        runs.append(run)
                        let n = piece.trimmingCharacters(in: .whitespaces).count
                        total += n
                        if run.bold { boldChars += n }
                        if mono { monoChars += n }
                        if let f = font, n > sizeChars { size = f.pointSize; sizeChars = n }
                    }
                }
                if runs.isEmpty { runs = [MarkdownRun(string.replacingOccurrences(of: "\n", with: " "))] }
                let height = Double(box.height)
                lines.append(PDFTextLine(runs: runs, page: index, x: Double(box.minX - bounds.minX),
                                         top: Double(bounds.maxY - box.maxY), bottom: Double(bounds.maxY - box.minY),
                                         pageHeight: Double(bounds.height), fontSize: size > 0 ? Double(size) : height * 0.8,
                                         bold: total > 0 && boldChars * 10 >= total * 9, monospace: total > 0 && monoChars == total))
            }
        }
        return lines
    }
}
