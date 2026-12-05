import CryptoKit
import Foundation
import FitCore
import NaturalLanguage
import PDFKit

/// PDF to EPUB: a reflowable ebook from a PDF's text, so it reads well on a phone, Kindle, Kobo or
/// Apple Books. PDFKit's lines go through `PDFTextLayout` (the same reading as Convert to
/// Markdown: headings, paragraphs, lists, running headers and page numbers dropped); headings
/// become chapters and the table of contents; the PDF's pictures come out with Extract Images
/// from PDF's engine and sit after their page's text. Written by `EPUBWriter` in FitCore.
public struct PDFToEPUBTool: FileTool {
    public struct Options: ToolOptions {
        public var includePictures: Bool = true
        /// Pictures narrower or shorter than this (in pixels) are left out: icons, lines, logos.
        public var minPictureSize: Int = 120
        /// Empty: the PDF's own title, else the file name.
        public var title: String = ""
        /// Empty: the PDF's own author, if it has one.
        public var author: String = ""
        public var password: String = ""

        public init() {}

        public static var presets: [ToolPreset<PDFToEPUBTool.Options>] {
            var text = Options(); text.includePictures = false
            var all = Options(); all.minPictureSize = 1
            return [
                ToolPreset("Ebook with pictures", detail: "Text reflows, photos kept", Options()),
                ToolPreset("Text only", detail: "Smallest file", text),
                ToolPreset("Every picture", detail: "Small icons too", all),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "pdf-to-epub",
        name: "PDF to EPUB",
        summary: "Turn a PDF into an EPUB ebook whose text reflows on a phone, Kindle or e-reader.",
        categories: [.pdf],
        accepts: [.pdf],
        keywords: ["pdf to epub", "epub", "ebook", "e-book", "kindle", "kobo", "apple books", "e-reader", "reflow", "epub converter"],
        pickerRank: 55,
        maxParallel: 2
    )

    public init() {}

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        guard (1...4_000).contains(o.minPictureSize) else { throw ToolFailure("The smallest picture size must be between 1 and 4000 pixels.") }
        let input = job.input
        var source = input
        let doc = try PDFSupport.open(input, password: o.password.isEmpty ? nil : o.password)
        if doc.isEncrypted {
            // The text reader opens the file itself, so give it an unlocked copy.
            let copy = job.scratchFile(ext: "pdf")
            guard doc.write(to: copy) else { throw ToolFailure("Couldn't read this password-protected PDF.") }
            source = copy
        }
        job.status("Reading the text…")
        let lines = try ConvertToMarkdownTool.pdfLines(source)
        guard !lines.isEmpty else {
            throw ToolFailure("“\(input.lastPathComponent)” has no text to reflow, only pictures of pages (a scan).",
                              suggestion: "Run Make PDF Searchable on it first, then convert the searchable copy.")
        }
        job.progress(0.4)

        // Pictures, each once, after their page's text.
        var pictures: [EPUBWriter.Picture] = []
        var placed: [(page: Int, name: String)] = []
        var heights: [Int: Double] = [:]
        if o.includePictures {
            job.status("Taking out the pictures…")
            var seenStreams = Set<OpaquePointer>()
            var seenData = Set<Data>()
            try withExtendedLifetime(doc) {
                for index in 0..<doc.pageCount {
                    try Task.checkCancellation()
                    guard let page = doc.page(at: index), let ref = page.pageRef,
                          let resources = ExtractPDFImagesTool.resources(of: ref) else { continue }
                    heights[index] = Double(page.bounds(for: .cropBox).height)
                    var found: [ExtractPDFImagesTool.FoundImage] = []
                    var forms = Set<OpaquePointer>()
                    ExtractPDFImagesTool.collect(resources, page: index + 1, into: &found, seen: &seenStreams, forms: &forms, depth: 0)
                    var k = 0
                    for image in found {
                        guard let dict = CGPDFStreamGetDictionary(image.stream), !ExtractPDFImagesTool.bool(dict, "ImageMask") else { continue }
                        guard ExtractPDFImagesTool.int(dict, "Width") >= o.minPictureSize,
                              ExtractPDFImagesTool.int(dict, "Height") >= o.minPictureSize else { continue }
                        // E-readers show JPEG and PNG; JPEG 2000 is converted to PNG.
                        guard var extracted = ExtractPDFImagesTool.extract(image, dict: dict, keepJPEG: true) else { continue }
                        if extracted.ext == "jp2" {
                            guard let png = ExtractPDFImagesTool.extract(image, dict: dict, keepJPEG: false) else { continue }
                            extracted = png
                        }
                        guard seenData.insert(Data(SHA256.hash(data: extracted.data))).inserted else { continue }
                        k += 1
                        let name = "page-\(index + 1)-\(k).\(extracted.ext)"
                        pictures.append(EPUBWriter.Picture(name: name, data: extracted.data,
                                                           mediaType: extracted.ext == "jpg" ? "image/jpeg" : "image/png"))
                        placed.append((page: index, name: name))
                    }
                    job.progress(0.4 + 0.3 * Double(index + 1) / Double(doc.pageCount))
                }
            }
        }

        let blocks = EPUBWriter.placingPictures(PDFTextLayout.blocks(EPUBWriter.addingPictures(lines, pictures: placed, pageHeights: heights)))
        let attributes = doc.documentAttributes ?? [:]
        let pdfTitle = (attributes[PDFDocumentAttribute.titleAttribute] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let pdfAuthor = (attributes[PDFDocumentAttribute.authorAttribute] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = !o.title.trimmingCharacters(in: .whitespaces).isEmpty ? o.title.trimmingCharacters(in: .whitespaces)
            : (pdfTitle?.isEmpty == false ? pdfTitle! : input.deletingPathExtension().lastPathComponent)
        let author = !o.author.trimmingCharacters(in: .whitespaces).isEmpty ? o.author.trimmingCharacters(in: .whitespaces) : pdfAuthor
        let chapters = EPUBWriter.chapters(from: blocks, title: title)

        // The book's language, from a sample of its text, so e-readers pick the right hyphenation and voice.
        let sample = lines.prefix(400).map(\.text).joined(separator: " ")
        let language = NLLanguageRecognizer.dominantLanguage(for: sample)?.rawValue ?? "en"

        let book = EPUBWriter.Book(title: title, author: author, language: language, chapters: chapters, pictures: pictures)
        let data = try EPUBWriter.write(book)
        let out = job.output(for: input, suffix: "", ext: "epub")
        do { try data.write(to: out) } catch { throw ToolFailure("Couldn't save the ebook.", suggestion: "Check your disk has free space.") }
        // Read it back as a reader would before calling it done.
        do {
            let check = try EPUBBook.read(PackageZipReader(url: out))
            guard check.chapters.count == chapters.count else { throw ToolFailure("The ebook's chapters didn't come out right.") }
        } catch {
            try? FileManager.default.removeItem(at: out)
            throw ToolFailure("The ebook didn't open again after saving, so it wasn't kept.", suggestion: "Please report this PDF to support.")
        }
        job.progress(1)

        var notes = ["\(DocumentSupport.plural(chapters.count, "chapter"))" + (pictures.isEmpty ? "." : " and \(DocumentSupport.plural(pictures.count, "picture")).")]
        if chapters.count == 1 { notes.append("No headings were found, so the book is one chapter.") }
        notes.append("Text is rebuilt from the PDF's layout: tables and columns become plain paragraphs, so check pages with complex layouts.")
        return ToolProduct(file: out, notes: notes, detail: "EPUB 3 · \(language)")
    }
}
