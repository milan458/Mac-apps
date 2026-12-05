import AppKit
import CoreGraphics
import Foundation
import FitCore
import PDFKit

/// Web Clipper: saves the article on a web page without its menus, ads and sidebars, as a clean
/// PDF, a Markdown file or a picture (or a picture of the whole page as it looks). Takes the same
/// inputs as Web Page to PDF (.webloc, .url, .html, typed addresses) and loads them with the same
/// WebKit loader; Mozilla Readability, run inside the page, finds the article.
public struct WebClipperTool: FileTool {
    public struct Options: ToolOptions {
        /// "pdf", "markdown", "image" (the clean article as a PNG) or "fullPage" (a PNG of the whole
        /// page as it looks, nothing removed).
        public var format: String = "pdf"
        /// Keep the article's pictures. Markdown links to them where they live online.
        public var keepImages: Bool = true
        /// For PDFs: "a4", "letter" or "single" (one long page).
        public var pageSize: String = "a4"
        /// Give up on a page that hasn't loaded after this many seconds.
        public var timeout: Int = 45

        public init() {}

        public static var presets: [ToolPreset<WebClipperTool.Options>] {
            var markdown = Options(); markdown.format = "markdown"
            var image = Options(); image.format = "image"
            var full = Options(); full.format = "fullPage"
            var text = Options(); text.keepImages = false
            return [
                ToolPreset("Clean PDF", Options()),
                ToolPreset("Markdown", detail: "For Obsidian, Notes or Bear", markdown),
                ToolPreset("Article as image", image),
                ToolPreset("Whole page as image", detail: "Everything, as it looks", full),
                ToolPreset("Text only PDF", detail: "No pictures", text),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "web-clipper",
        name: "Web Clipper",
        summary: "Save a web article as a clean PDF, Markdown or image, without ads and menus.",
        categories: [.pdf],
        accepts: [.other],
        keywords: ["clip", "clipper", "article", "reader", "reader view", "readability", "markdown", "save article",
                   "read later", "web page", "webloc", "obsidian", "screenshot web page", "full page screenshot"],
        pickerRank: 31,
        maxParallel: 2,
        takesWebAddresses: true
    )

    public init() {}

    static let formats: Set<String> = ["pdf", "markdown", "image", "fullpage"]

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let opts = job.options
        let ext = job.input.pathExtension.lowercased()
        guard WebToPDFTool.linkExtensions.contains(ext) || WebToPDFTool.htmlExtensions.contains(ext) else {
            throw ToolSkip("Web Clipper takes web links (.webloc, .url) and saved web pages (.html), not “\(job.input.lastPathComponent)”.")
        }
        let format = opts.format.lowercased()
        guard Self.formats.contains(format) else {
            throw ToolFailure("“\(opts.format)” isn't a format Web Clipper can save.", suggestion: "Use pdf, markdown, image or fullPage.")
        }
        let pageSize: CGSize?
        switch opts.pageSize.lowercased() {
        case "a4": pageSize = PDFImageHelpers.a4
        case "letter": pageSize = PDFImageHelpers.letter
        case "single": pageSize = nil
        default: throw ToolFailure("“\(opts.pageSize)” isn't a page size.", suggestion: "Use a4, letter or single.")
        }
        let timeout = TimeInterval(min(max(5, opts.timeout), 600))

        let source = try WebToPDFTool.source(for: job.input)
        let isRemote = !source.isFileURL
        var notes: [String] = []
        job.progress(0.05)

        let page = await WebPageRenderer(width: 1000)
        try await page.load(source, timeout: timeout)
        job.progress(0.45)

        let fallbackName = job.input.deletingPathExtension().lastPathComponent
        let product: ToolProduct
        if format == "fullpage" {
            let data = try await page.pdf()
            let png = try Self.image(of: data, to: job.scratchFile(ext: "png"))
            let pageTitle = await page.title
            let name = WebClip.fileName(forTitle: pageTitle) ?? fallbackName
            notes.append("A picture of the whole page, \(png.width) × \(png.height) pixels.")
            product = ToolProduct(files: [ProducedFile(url: png.url, preferredName: name + ".png")], notes: notes, detail: "WebKit")
        } else {
            let reading = try await Self.read(page, includePageHTML: format == "markdown")
            let article = WebClip.article(in: reading)
            let title = article?.title.nilIfBlank ?? reading.pageTitle.nilIfBlank ?? fallbackName
            let name = WebClip.fileName(forTitle: title) ?? fallbackName
            if article == nil { notes.append(WebClip.fallbackNote) }
            job.progress(0.6)

            switch format {
            case "markdown":
                let body: String
                if let article {
                    body = HTMLMarkdown(baseURL: source, includeImages: opts.keepImages).markdown(fromHTML: article.content)
                } else {
                    body = HTMLMarkdown(baseURL: source, includeImages: opts.keepImages).markdown(fromHTML: reading.pageHTML ?? "")
                }
                guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw ToolFailure("There's no text on this page to save.", suggestion: "Try Whole page as image instead.")
                }
                let text = WebClip.markdown(title: title, byline: article?.byline ?? "", siteName: article?.siteName ?? "",
                                            source: source, published: article?.publishedTime ?? "", clipped: Date(), body: body)
                let out = job.scratchFile(ext: "md")
                do { try Data(text.utf8).write(to: out) } catch { throw ToolFailure("Couldn't save the Markdown file.") }
                if article != nil { notes.insert("Saved the article “\(title)” as Markdown.", at: 0) }
                product = ToolProduct(files: [ProducedFile(url: out, preferredName: name + ".md")], notes: notes, text: text, detail: "Readability")
            default:
                // PDF or image: render the clean article, or the page itself when there's no article.
                let rendered: WebPageRenderer
                if let article {
                    rendered = await WebPageRenderer(width: 800, javaScript: false)
                    let html = WebClip.readerHTML(article, source: isRemote ? source : nil, keepImages: opts.keepImages)
                    try await rendered.load(html: html, baseURL: source, timeout: timeout)
                } else {
                    rendered = page
                }
                job.progress(0.75)
                let pdfData = try await rendered.pdf()
                if format == "image" {
                    let png = try Self.image(of: pdfData, to: job.scratchFile(ext: "png"))
                    if article != nil { notes.insert("Saved the article “\(title)” as a picture.", at: 0) }
                    product = ToolProduct(files: [ProducedFile(url: png.url, preferredName: name + ".png")], notes: notes,
                                          detail: article == nil ? "WebKit" : "Readability · WebKit")
                } else {
                    let out = job.scratchFile(ext: "pdf")
                    let pages = try Self.writePDF(pdfData, pageSize: pageSize, to: out)
                    notes.insert(article != nil ? "Saved the article “\(title)”: \(pages) page\(pages == 1 ? "" : "s")."
                                                : "\(pages) page\(pages == 1 ? "" : "s").", at: 0)
                    product = ToolProduct(files: [ProducedFile(url: out, preferredName: name + ".pdf")], notes: notes,
                                          detail: article == nil ? "WebKit" : "Readability · WebKit")
                }
            }
        }
        var result = product
        if isRemote { result.notes.append("Loaded \(source.host ?? "the page") to make this; nothing else left your Mac.") }
        job.progress(1)
        return result
    }

    // MARK: Reading the page

    /// Runs Readability on a copy of the loaded page (the page itself is left alone).
    @MainActor
    static func read(_ page: WebPageRenderer, includePageHTML: Bool) async throws -> WebPageReading {
        let value = try await page.evaluate(script(includePageHTML: includePageHTML))
        guard let json = value as? String, let data = json.data(using: .utf8) else {
            throw ToolFailure("Couldn't read this page.", suggestion: "Try Whole page as image instead.")
        }
        do {
            return try JSONDecoder().decode(WebPageReading.self, from: data)
        } catch {
            throw ToolFailure("Couldn't read this page.", suggestion: "Try Whole page as image instead.")
        }
    }

    /// Readability and its quick check, wrapped in a function so nothing leaks into the page, then a
    /// call that returns what it found as JSON.
    static func script(includePageHTML: Bool) -> String {
        let pageHTML = includePageHTML ? "out.pageHTML = document.body ? document.body.innerHTML : '';" : ""
        return """
        (function () {
        \(ReadabilityScript.readability)
        ;
        \(ReadabilityScript.readerable)
        ;
        var out = { pageTitle: document.title || "", readerable: false };
        try { out.readerable = !!isProbablyReaderable(document); } catch (e) {}
        try {
          var parsed = new Readability(document.cloneNode(true)).parse();
          if (parsed && parsed.content) {
            out.article = {
              title: parsed.title || "", byline: parsed.byline || "", siteName: parsed.siteName || "",
              publishedTime: parsed.publishedTime || "", excerpt: parsed.excerpt || "",
              content: parsed.content, textLength: (parsed.textContent || "").trim().length
            };
          }
        } catch (e) {}
        \(pageHTML)
        return JSON.stringify(out);
        })()
        """
    }

    // MARK: Output

    /// Writes the long rendered page as A4 or Letter pages, or as one long page. Returns the page count.
    static func writePDF(_ data: Data, pageSize: CGSize?, to out: URL) throws -> Int {
        guard let long = PDFDocument(data: data), let first = long.page(at: 0) else {
            throw ToolFailure("WebKit didn't produce a PDF for this page.")
        }
        if let pageSize, long.pageCount == 1 {
            let doc = try WebToPDFTool.paginate(first, pageSize: pageSize, margin: 28)
            try PDFSupport.write(doc, to: out, expectedPages: doc.pageCount)
            return doc.pageCount
        }
        try PDFSupport.write(long, to: out, expectedPages: long.pageCount)
        return long.pageCount
    }

    /// Most pixels a page picture may have (about 50 megapixels): a very long page gets a lower scale.
    static let maxPixels: CGFloat = 50_000_000

    /// Renders the long rendered page as a PNG at up to 2× (Retina) scale.
    static func image(of data: Data, to out: URL) throws -> (url: URL, width: Int, height: Int) {
        guard let doc = PDFDocument(data: data), let page = doc.page(at: 0) else {
            throw ToolFailure("WebKit didn't produce a picture of this page.")
        }
        let size = page.bounds(for: .cropBox).size
        guard size.width > 0, size.height > 0 else { throw ToolFailure("The web page came out empty.") }
        let scale = min(2, (maxPixels / (size.width * size.height)).squareRoot())
        let image = try PDFSupport.image(of: page, dpi: 72 * scale)
        try ImageIOSupport.write(image, to: out, format: .png)
        return (out, image.width, image.height)
    }
}

private extension String {
    var nilIfBlank: String? {
        let t = trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}
