import AppKit
import Foundation
import FitCore
import PDFKit
import WebKit

/// EPUB to PDF: unpacks the book, reads its reading order from the package file (`EPUBBook`),
/// lays out each chapter with WebKit (the book's own styles, scripts off, nothing loaded from the
/// internet), cuts it into pages between lines, and joins the chapters into one PDF with running
/// page numbers and a bookmark for each named chapter.
public struct EPUBToPDFTool: FileTool {
    public struct Options: ToolOptions {
        /// "a4" or "letter".
        public var pageSize: String = "a4"
        /// "small", "medium" or "large".
        public var textSize: String = "medium"
        public var pageNumbers: Bool = true

        public init() {}

        public static var presets: [ToolPreset<EPUBToPDFTool.Options>] {
            var letter = Options(); letter.pageSize = "letter"
            var large = Options(); large.textSize = "large"
            var compact = Options(); compact.textSize = "small"
            return [
                ToolPreset("A4", Options()),
                ToolPreset("Letter", letter),
                ToolPreset("Large print", detail: "Bigger text", large),
                ToolPreset("Fewer pages", detail: "Smaller text", compact),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "epub-to-pdf",
        name: "EPUB to PDF",
        summary: "Turn an EPUB ebook into a PDF to print, annotate or read anywhere.",
        categories: [.pdf, .files],
        accepts: [.other],
        keywords: ["epub", "ebook", "e-book", "book", "kindle", "apple books", "print book", "epub to pdf", "novel"],
        pickerRank: 30,
        maxParallel: 1
    )

    public init() {}

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let input = job.input
        let name = input.lastPathComponent
        guard input.pathExtension.lowercased() == "epub" else {
            throw ToolSkip("EPUB to PDF takes .epub ebooks, not “\(name)”.")
        }
        let pageSize = try DocumentSupport.pageSize(job.options.pageSize)
        let fontSize: Int
        switch job.options.textSize.lowercased() {
        case "small": fontSize = 15
        case "medium": fontSize = 17
        case "large": fontSize = 20
        default: throw ToolFailure("“\(job.options.textSize)” isn't a text size.", suggestion: "Use small, medium or large.")
        }

        let zip: PackageZipReader
        let book: EPUBBook
        do {
            zip = try PackageZipReader(url: input)
            book = try EPUBBook.read(zip)
        } catch let e as PackageZipError {
            throw e.failure(for: name)
        }
        guard !book.chapters.isEmpty else {
            throw ToolFailure("“\(name)” has no chapters to print.", suggestion: "It may be damaged. Try downloading it again.")
        }
        job.status("Unpacking the book…")
        let folder = job.workDirectory.appendingPathComponent("book-\(UUID().uuidString)", isDirectory: true)
        try Self.unpack(zip, to: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        job.progress(0.05)

        let fallbackTitle = input.deletingPathExtension().lastPathComponent
        let out = job.output(for: input, suffix: "", ext: "pdf")
        let result = try await Self.render(book: book, folder: folder, pageSize: pageSize, fontSize: fontSize,
                                           pageNumbers: job.options.pageNumbers, title: book.title ?? fallbackTitle,
                                           progress: { job.progress(0.05 + 0.9 * $0) }, status: job.status, to: out)

        var notes = ["\(DocumentSupport.plural(result.pages, "page")) from \(DocumentSupport.plural(book.chapters.count, "section"))."]
        if result.skipped > 0 {
            notes.append("Left out \(DocumentSupport.plural(result.skipped, "section")) that couldn't be read.")
        }
        if result.truncated { notes.append("A very long chapter was cut short.") }
        if book.isFixedLayout {
            notes.append("This is a fixed-layout book (a comic or picture book), so its pages are laid out to fit the paper and may not match the original exactly.")
        }
        return ToolProduct(file: out, notes: notes, detail: "WebKit")
    }

    /// Writes every file in the book into `folder`. Names that would land outside it are refused.
    static func unpack(_ zip: PackageZipReader, to folder: URL) throws {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            for entry in zip.entries where !entry.isDirectory {
                guard let relative = safePath(entry.name) else { continue }
                let target = folder.appendingPathComponent(relative)
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try zip.data(for: entry).write(to: target)
            }
        } catch let e as PackageZipError {
            throw e.failure(for: "the book")
        } catch let f as ToolFailure {
            throw f
        } catch {
            throw ToolFailure("Couldn't unpack the book.", suggestion: "Check there's free space on your Mac, then try again.")
        }
    }

    /// The entry's path with "." pieces removed, or nil if it is absolute or climbs out with "..".
    static func safePath(_ name: String) -> String? {
        let pieces = name.replacingOccurrences(of: "\\", with: "/").split(separator: "/").filter { $0 != "." }
        guard !name.hasPrefix("/"), !pieces.isEmpty, !pieces.contains("..") else { return nil }
        return pieces.joined(separator: "/")
    }

    /// The style added to every chapter: the book's own styles stay, with readable text and
    /// pictures that fit the page.
    static func printStyle(fontSize: Int) -> String {
        """
        html { background: #fff !important; }
        body { margin: 0 !important; padding: 0 !important; max-width: none !important; font-size: \(fontSize)px; line-height: 1.5;
               color: #111; -webkit-text-size-adjust: none; orphans: 2; widows: 2; }
        img, svg, video { max-width: 100% !important; height: auto !important; }
        svg image { max-width: 100%; }
        pre { white-space: pre-wrap !important; }
        table { max-width: 100%; }
        """
    }

    @MainActor
    static func render(book: EPUBBook, folder: URL, pageSize: CGSize, fontSize: Int, pageNumbers: Bool, title: String,
                       progress: @Sendable (Double) -> Void, status: @Sendable (String) -> Void,
                       to out: URL) async throws -> (pages: Int, skipped: Int, truncated: Bool) {
        let width: CGFloat = 680
        let renderer = WebPageRenderer(width: width, javaScript: false)
        try await renderer.blockWebLoads()
        let style = printStyle(fontSize: fontSize)
        let styleJSON = String(data: (try? JSONEncoder().encode(style)) ?? Data("\"\"".utf8), encoding: .utf8) ?? "\"\""
        let inject = """
        (function () {
          var s = document.createElement('style');
          s.textContent = \(styleJSON);
          (document.head || document.documentElement).appendChild(s);
          return true;
        })()
        """

        let doc = PDFDocument()
        var marks: [(label: String, page: Int)] = []
        var skipped = 0
        var truncated = false
        for (i, chapter) in book.chapters.enumerated() {
            try Task.checkCancellation()
            status("Laying out section \(i + 1) of \(book.chapters.count)…")
            progress(Double(i) / Double(book.chapters.count))
            guard let relative = safePath(chapter.path) else { skipped += 1; continue }
            let file = folder.appendingPathComponent(relative)
            guard FileManager.default.fileExists(atPath: file.path) else { skipped += 1; continue }
            renderer.webView.frame = CGRect(x: 0, y: 0, width: width, height: 1000)
            do {
                try await renderer.load(file, timeout: 60, readAccess: folder)
                _ = try? await renderer.evaluate(inject)
                let paged = try await renderer.pagedPDF(pageSize: pageSize, margin: 54,
                                                        firstPageNumber: pageNumbers ? doc.pageCount + 1 : nil)
                if paged.truncated { truncated = true }
                let first = doc.pageCount
                for p in 0..<paged.doc.pageCount {
                    guard let page = paged.doc.page(at: p) else { continue }
                    doc.insert(PDFSupport.copy(page), at: doc.pageCount)
                }
                if let label = chapter.title?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty, doc.pageCount > first {
                    marks.append((label, first))
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                skipped += 1
            }
        }
        guard doc.pageCount > 0 else {
            throw ToolFailure("None of the book's sections could be laid out.", suggestion: "The book may be damaged. Try downloading it again.")
        }
        if !marks.isEmpty {
            let root = PDFOutline()
            doc.outlineRoot = root
            for mark in marks {
                guard let page = doc.page(at: mark.page) else { continue }
                let item = PDFOutline()
                item.label = mark.label
                let bounds = page.bounds(for: .cropBox)
                item.destination = PDFDestination(page: page, at: CGPoint(x: bounds.minX, y: bounds.maxY))
                root.insertChild(item, at: root.numberOfChildren)
            }
        }
        var attributes: [AnyHashable: Any] = [PDFDocumentAttribute.titleAttribute: title]
        if let author = book.author, !author.isEmpty { attributes[PDFDocumentAttribute.authorAttribute] = author }
        doc.documentAttributes = attributes
        try PDFSupport.write(doc, to: out, expectedPages: doc.pageCount)
        return (doc.pageCount, skipped, truncated)
    }
}
