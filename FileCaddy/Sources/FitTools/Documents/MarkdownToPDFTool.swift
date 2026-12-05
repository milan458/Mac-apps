import AppKit
import Foundation
import FitCore
import PDFKit

/// Markdown to PDF: renders Markdown (headings, lists, code, tables, quotes, task lists, pictures)
/// with a clean print style and saves it as a PDF cut into pages between lines, as a Word file, or
/// as a web page. Our own Markdown reader (`MarkdownHTML` in FitCore) makes the HTML; WebKit lays
/// it out with scripts off. Local pictures are embedded; pictures stored online are left out unless
/// the user allows loading them, so nothing goes online by default.
public struct MarkdownToPDFTool: FileTool {
    public struct Options: ToolOptions {
        /// "pdf", "docx" or "html".
        public var format: String = "pdf"
        /// "a4" or "letter".
        public var pageSize: String = "a4"
        /// "sans" or "serif".
        public var style: String = "sans"
        public var pageNumbers: Bool = true
        /// Fetch pictures that the Markdown links to on the web.
        public var loadWebImages: Bool = false

        public init() {}

        public static var presets: [ToolPreset<MarkdownToPDFTool.Options>] {
            var letter = Options(); letter.pageSize = "letter"
            var serif = Options(); serif.style = "serif"
            var word = Options(); word.format = "docx"
            var web = Options(); web.format = "html"
            return [
                ToolPreset("A4 PDF", Options()),
                ToolPreset("Letter PDF", letter),
                ToolPreset("Book style PDF", detail: "Serif type", serif),
                ToolPreset("Word document", word),
                ToolPreset("Web page", detail: "One HTML file, pictures included", web),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "markdown-to-pdf",
        name: "Markdown to PDF",
        summary: "Turn Markdown notes and READMEs into a clean PDF, Word file or web page.",
        categories: [.pdf, .files],
        accepts: [.other],
        keywords: ["markdown", "md", "readme", "notes", "obsidian", "md to pdf", "markdown to word", "markdown to html", "docx"],
        pickerRank: 40,
        maxParallel: 2
    )

    public init() {}

    static let inputExtensions = DocumentSupport.markdownExtensions.union(["txt"])

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let opts = job.options
        let input = job.input
        guard Self.inputExtensions.contains(input.pathExtension.lowercased()) else {
            throw ToolSkip("Markdown to PDF takes Markdown files (.md), not “\(input.lastPathComponent)”.")
        }
        let format = opts.format.lowercased()
        guard ["pdf", "docx", "html"].contains(format) else {
            throw ToolFailure("“\(opts.format)” isn't a format Markdown to PDF can save.", suggestion: "Use pdf, docx or html.")
        }
        let pageSize = try DocumentSupport.pageSize(opts.pageSize)
        let markdown = try DocumentSupport.string(from: input)
        guard !markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ToolFailure("“\(input.lastPathComponent)” is empty.", suggestion: "Add some text to it first.")
        }
        job.progress(0.1)

        let title = MarkdownHTML.title(of: markdown) ?? input.deletingPathExtension().lastPathComponent
        let pictures = MarkdownPictures(folder: input.deletingLastPathComponent(), allowWeb: opts.loadWebImages)
        let body = MarkdownHTML(imageSource: { pictures.source($0) }).html(markdown)
        let style = format == "docx" ? "office" : (opts.style.lowercased() == "serif" ? "serif" : "sans")
        let html = MarkdownHTML.document(body: body, title: title, style: style)
        var notes: [String] = []
        job.progress(0.3)

        switch format {
        case "html":
            let out = job.output(for: input, suffix: "", ext: "html")
            try DocumentSupport.write(html, to: out)
            notes.append("A web page that opens in any browser.")
            notes += pictures.notes
            return ToolProduct(file: out, notes: notes, detail: "Markdown")
        case "docx":
            let out = job.output(for: input, suffix: "", ext: "docx")
            try await Self.writeWord(html: html, title: title, to: out)
            if pictures.embedded > 0 && DocumentSupport.wordPictureCount(out) == 0 {
                notes.append("Word files made this way keep the text and its formatting but not the pictures. Save as PDF to keep them.")
            }
            notes += pictures.notes
            return ToolProduct(file: out, notes: notes, detail: "Markdown · AppKit")
        default:
            let out = job.output(for: input, suffix: "", ext: "pdf")
            let result = try await Self.renderPDF(html: html, title: title, baseURL: input.deletingLastPathComponent(),
                                                  pageSize: pageSize, pageNumbers: opts.pageNumbers,
                                                  offline: !opts.loadWebImages, to: out)
            job.progress(0.95)
            notes.append("\(DocumentSupport.plural(result.pages, "page")).")
            if result.truncated { notes.append("The document is very long, so only its first part fitted. Split it into smaller files to get it all.") }
            notes += pictures.notes
            if pictures.loadedOnline > 0 { notes.append("Loaded \(DocumentSupport.plural(pictures.loadedOnline, "picture")) from the web to make this.") }
            return ToolProduct(file: out, notes: notes, detail: "Markdown · WebKit")
        }
    }

    @MainActor
    static func writeWord(html: String, title: String, to out: URL) async throws {
        let text = try DocumentSupport.attributed(html: html)
        let data = try DocumentSupport.data(text, type: .officeOpenXML, title: title)
        try DocumentSupport.write(data, to: out)
    }

    /// Lays out an HTML page with WebKit (scripts off) and saves it as a paged PDF. `offline`
    /// blocks anything the page would load from the internet (raw HTML in Markdown can ask for it).
    @MainActor
    static func renderPDF(html: String, title: String, baseURL: URL?, pageSize: CGSize, pageNumbers: Bool,
                          offline: Bool = true, to out: URL) async throws -> (pages: Int, truncated: Bool) {
        let renderer = WebPageRenderer(width: 720, javaScript: false)
        if offline { try await renderer.blockWebLoads() }
        try await renderer.load(html: html, baseURL: baseURL, timeout: 60)
        let paged = try await renderer.pagedPDF(pageSize: pageSize, margin: 54, firstPageNumber: pageNumbers ? 1 : nil)
        paged.doc.documentAttributes = [PDFDocumentAttribute.titleAttribute: title]
        try PDFSupport.write(paged.doc, to: out, expectedPages: paged.doc.pageCount)
        return (paged.doc.pageCount, paged.truncated)
    }
}
