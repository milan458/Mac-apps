import AppKit
import Foundation
import FitCore
import PDFKit

/// Convert Documents: Word (.docx, .doc), RTF, OpenDocument text, HTML, plain text and Markdown to
/// each other and to PDF. AppKit's document readers and writers (the ones TextEdit uses) do the
/// styled formats; PDFs are printed from the styled text, or laid out by WebKit for web pages and
/// Markdown; Markdown is written by Convert to Markdown's engine.
public struct ConvertDocumentsTool: FileTool {
    public struct Options: ToolOptions {
        /// "pdf", "docx", "doc", "rtf", "odt", "html", "txt" or "md".
        public var format: String = "pdf"
        /// For PDFs: "a4" or "letter".
        public var pageSize: String = "a4"

        public init() {}

        public static var presets: [ToolPreset<ConvertDocumentsTool.Options>] {
            func to(_ f: String) -> Options { var o = Options(); o.format = f; return o }
            return [
                ToolPreset("PDF", Options()),
                ToolPreset("Word (.docx)", to("docx")),
                ToolPreset("RTF", detail: "Opens in TextEdit", to("rtf")),
                ToolPreset("OpenDocument (.odt)", detail: "For LibreOffice", to("odt")),
                ToolPreset("Web page (.html)", to("html")),
                ToolPreset("Plain text", to("txt")),
                ToolPreset("Markdown", to("md")),
                ToolPreset(".doc (Word 97–2004)", detail: "For older Word and office systems", to("doc")),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "convert-documents",
        name: "Convert Documents",
        summary: "Change Word, RTF, OpenDocument, HTML, text and Markdown files into each other or into PDF.",
        categories: [.files, .pdf],
        accepts: [.other],
        keywords: ["docx", "word", "doc", "rtf", "odt", "opendocument", "libreoffice", "html", "txt", "text", "markdown",
                   "word to pdf", "docx to pdf", "doc to pdf", "docx to doc", "doc to docx", "rtf to docx", "document converter", "textedit"],
        pickerRank: 38,
        maxParallel: 2
    )

    public init() {}

    static let formats: [String: (ext: String, name: String)] = [
        "pdf": ("pdf", "PDF"), "docx": ("docx", "Word"), "doc": ("doc", "Word 97–2004"), "rtf": ("rtf", "RTF"), "odt": ("odt", "OpenDocument"),
        "html": ("html", "HTML"), "txt": ("txt", "plain text"), "md": ("md", "Markdown"),
    ]

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let input = job.input
        let ext = input.pathExtension.lowercased()
        guard DocumentSupport.readable.contains(ext) else {
            throw ToolSkip("Convert Documents takes Word, RTF, OpenDocument, HTML, text and Markdown files, not “\(input.lastPathComponent)”.")
        }
        let format = job.options.format.lowercased()
        guard let target = Self.formats[format] else {
            throw ToolFailure("“\(job.options.format)” isn't a format Convert Documents can save.",
                              suggestion: "Use pdf, docx, doc, rtf, odt, html, txt or md.")
        }
        if Self.sameFormat(ext, format) { throw ToolSkip("Already a \(target.name) file.") }
        let pageSize = try DocumentSupport.pageSize(job.options.pageSize)
        let title = input.deletingPathExtension().lastPathComponent
        let out = job.output(for: input, suffix: "", ext: target.ext)
        job.progress(0.1)
        var notes: [String] = []

        switch format {
        case "md":
            let result = try await ConvertToMarkdownTool.markdown(from: input, keepLinks: true, keepImages: true)
            try DocumentSupport.write(result.text, to: out)
            notes = result.notes
            return ToolProduct(files: [ProducedFile(url: out)], notes: notes, text: result.text, detail: result.engine)

        case "pdf" where DocumentSupport.markdownExtensions.contains(ext) || DocumentSupport.htmlExtensions.contains(ext):
            // Pages laid out by WebKit look like the web page or Markdown preview.
            let result: (pages: Int, truncated: Bool)
            if DocumentSupport.markdownExtensions.contains(ext) {
                let markdown = try DocumentSupport.string(from: input)
                let pictures = MarkdownPictures(folder: input.deletingLastPathComponent(), allowWeb: false)
                let html = MarkdownHTML.document(body: MarkdownHTML(imageSource: { pictures.source($0) }).html(markdown),
                                                 title: MarkdownHTML.title(of: markdown) ?? title)
                notes += pictures.notes
                result = try await MarkdownToPDFTool.renderPDF(html: html, title: title, baseURL: nil,
                                                               pageSize: pageSize, pageNumbers: true, to: out)
            } else {
                result = try await Self.renderWebPage(input, title: title, pageSize: pageSize, to: out)
            }
            notes.insert("\(DocumentSupport.plural(result.pages, "page")).", at: 0)
            if result.truncated { notes.append("The document is very long, so only its first part fitted.") }
            return ToolProduct(file: out, notes: notes, detail: "WebKit")

        default:
            let converted = try await Self.convertStyled(input, format: format, title: title, pageSize: pageSize, to: out)
            notes += converted
            job.progress(0.95)
            return ToolProduct(file: out, notes: notes, detail: "AppKit")
        }
    }

    static func sameFormat(_ ext: String, _ format: String) -> Bool {
        switch format {
        case "docx": return DocumentSupport.wordExtensions.contains(ext)
        case "html": return DocumentSupport.htmlExtensions.contains(ext)
        case "txt": return DocumentSupport.textExtensions.contains(ext)
        case "md": return DocumentSupport.markdownExtensions.contains(ext)
        default: return ext == format
        }
    }

    /// Lays out a saved web page with WebKit (its scripts off, nothing loaded from the internet)
    /// and saves it as a paged PDF.
    @MainActor
    static func renderWebPage(_ url: URL, title: String, pageSize: CGSize, to out: URL) async throws -> (pages: Int, truncated: Bool) {
        let renderer = WebPageRenderer(width: 720, javaScript: false)
        await renderer.blockWebLoads()
        try await renderer.load(url, timeout: 60)
        let paged = try await renderer.pagedPDF(pageSize: pageSize, margin: 54, firstPageNumber: 1)
        let pageTitle = renderer.title.trimmingCharacters(in: .whitespacesAndNewlines)
        paged.doc.documentAttributes = [PDFDocumentAttribute.titleAttribute: pageTitle.isEmpty ? title : pageTitle]
        try PDFSupport.write(paged.doc, to: out, expectedPages: paged.doc.pageCount)
        return (paged.doc.pageCount, paged.truncated)
    }

    /// Opens the document as styled text and saves it in the new format. Returns notes.
    @MainActor
    static func convertStyled(_ input: URL, format: String, title: String, pageSize: CGSize, to out: URL) throws -> [String] {
        let text = try DocumentSupport.read(input)
        guard text.length > 0 else {
            throw ToolFailure("“\(input.lastPathComponent)” has no text to convert.", suggestion: "Check it opens in TextEdit, Pages or Word.")
        }
        var notes: [String] = []
        var pictures = 0
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            if value != nil { pictures += 1 }
        }
        switch format {
        case "pdf":
            let pages = try DocumentSupport.printPDF(text, pageSize: pageSize, margin: 54, to: out)
            notes.append("\(DocumentSupport.plural(pages, "page")).")
        case "txt":
            try DocumentSupport.write(text.string, to: out)
            if pictures > 0 { notes.append("Left out \(DocumentSupport.plural(pictures, "picture")): plain text has none.") }
        default:
            let type: NSAttributedString.DocumentType
            switch format {
            case "docx": type = .officeOpenXML
            case "doc": type = .docFormat
            case "rtf": type = .rtf
            case "odt": type = .openDocument
            default: type = .html
            }
            let data = try DocumentSupport.data(text, type: type, title: title)
            try DocumentSupport.write(data, to: out)
            if pictures > 0 && type != .officeOpenXML {
                notes.append("Pictures may not come through in \(format.uppercased()). Save as PDF to keep them.")
            } else if pictures > 0 && DocumentSupport.wordPictureCount(out) == 0 {
                notes.append("The pictures didn't come through in the Word file. Save as PDF to keep them.")
            }
        }
        return notes
    }
}
