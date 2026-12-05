import AppKit
import CoreGraphics
import Foundation
import FitCore
import PDFKit
import WebKit

/// Web Page to PDF: renders a web link (.webloc from Safari or Finder, .url from Windows) or a
/// saved .html page with WebKit and saves it as a PDF, cut into A4 or Letter pages or kept as one
/// long page. Loading the link is the only network use; nothing else leaves the Mac.
/// The job runner needs files, so a typed or pasted address becomes a .webloc in a private
/// temporary folder (`WebLinks`); results for those go to Downloads instead of next to it.
public struct WebToPDFTool: FileTool {
    public struct Options: ToolOptions {
        /// "a4", "letter" or "single" (one long page, nothing cut).
        public var pageSize: String = "a4"
        /// White space around the content on A4 and Letter pages, in points (72 = 1 inch).
        public var margin: Int = 28
        /// How wide the browser window is when laying out the page, in pixels.
        public var width: Int = 1000
        /// Give up on a page that hasn't loaded after this many seconds.
        public var timeout: Int = 45

        public init() {}

        public static var presets: [ToolPreset<WebToPDFTool.Options>] {
            var letter = Options(); letter.pageSize = "letter"
            var single = Options(); single.pageSize = "single"
            var mobile = Options(); mobile.pageSize = "single"; mobile.width = 430
            return [
                ToolPreset("A4 pages", Options()),
                ToolPreset("Letter pages", letter),
                ToolPreset("One long page", detail: "Nothing cut in half", single),
                ToolPreset("Phone layout", detail: "As on an iPhone", mobile),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "web-to-pdf",
        name: "Web Page to PDF",
        summary: "Save a web link or HTML file as a PDF; it loads only that page, and nothing else leaves your Mac.",
        categories: [.pdf],
        accepts: [.other],
        keywords: ["webpage", "website", "html to pdf", "url to pdf", "webloc", "save page", "print web page"],
        pickerRank: 30,
        maxParallel: 2,
        takesWebAddresses: true
    )

    public init() {}

    static let linkExtensions: Set<String> = ["webloc", "url"]
    static let htmlExtensions: Set<String> = ["html", "htm", "xhtml"]

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let opts = job.options
        let ext = job.input.pathExtension.lowercased()
        guard Self.linkExtensions.contains(ext) || Self.htmlExtensions.contains(ext) else {
            throw ToolSkip("Web Page to PDF takes web links (.webloc, .url) and saved web pages (.html), not “\(job.input.lastPathComponent)”.")
        }
        let pageSize: CGSize?
        switch opts.pageSize.lowercased() {
        case "a4": pageSize = PDFImageHelpers.a4
        case "letter": pageSize = PDFImageHelpers.letter
        case "single": pageSize = nil
        default: throw ToolFailure("“\(opts.pageSize)” isn't a page size.", suggestion: "Use a4, letter or single.")
        }
        guard (320...3840).contains(opts.width) else {
            throw ToolFailure("A width of \(opts.width) pixels is out of range.", suggestion: "Use 430 to 1600.")
        }
        guard opts.margin >= 0 && opts.margin < 200 else { throw ToolFailure("The margin must be 0 to 199 points.") }

        let source = try Self.source(for: job.input)
        let isRemote = !source.isFileURL
        job.progress(0.05)
        let data = try await WebPageRenderer.renderPDF(source, width: CGFloat(opts.width), timeout: TimeInterval(max(5, opts.timeout)))
        job.progress(0.7)
        guard let long = PDFDocument(data: data), let page = long.page(at: 0) else {
            throw ToolFailure("WebKit didn't produce a PDF for this page.")
        }

        let out = job.output(for: job.input, suffix: "", ext: "pdf")
        let pages: Int
        if let pageSize, long.pageCount == 1 {
            let doc = try Self.paginate(page, pageSize: pageSize, margin: CGFloat(opts.margin))
            pages = doc.pageCount
            try PDFSupport.write(doc, to: out, expectedPages: pages)
        } else {
            // One long page, or WebKit already split it into pages itself.
            pages = long.pageCount
            try PDFSupport.write(long, to: out, expectedPages: pages)
        }
        var notes = ["\(pages) page\(pages == 1 ? "" : "s")."]
        if isRemote { notes.append("Loaded \(source.host ?? "the page") to make this; nothing else left your Mac.") }
        return ToolProduct(file: out, notes: notes, detail: "WebKit")
    }

    /// The page to load: the address inside a .webloc or .url, or the .html file itself.
    static func source(for input: URL) throws -> URL {
        let ext = input.pathExtension.lowercased()
        if htmlExtensions.contains(ext) { return input }
        guard let data = try? Data(contentsOf: input) else { throw ToolFailure.unreadable(input) }
        var address: String?
        if ext == "webloc" {
            let plist = try? PropertyListSerialization.propertyList(from: data, format: nil)
            address = (plist as? [String: Any])?["URL"] as? String
        } else {
            let text = String(decoding: data, as: UTF8.self)
            for line in text.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.lowercased().hasPrefix("url=") {
                    address = String(trimmed.dropFirst(4))
                    break
                }
            }
        }
        guard let address = address?.trimmingCharacters(in: .whitespacesAndNewlines), !address.isEmpty,
              let url = URL(string: address), let scheme = url.scheme?.lowercased() else {
            throw ToolFailure("“\(input.lastPathComponent)” doesn't contain a web address.",
                              suggestion: "Drag the address from Safari's address bar to the desktop to make a working link file.")
        }
        guard ["http", "https", "file"].contains(scheme) else {
            throw ToolFailure("“\(address)” isn't a web page address.", suggestion: "Use a link that starts with https://.")
        }
        return url
    }

    /// Cuts one long page into pages of `pageSize`, scaled to fit the width, as vector content.
    static func paginate(_ long: PDFPage, pageSize: CGSize, margin: CGFloat) throws -> PDFDocument {
        guard let cg = long.pageRef else { throw ToolFailure("Couldn't read the rendered page.") }
        let source = cg.getBoxRect(.cropBox)
        guard source.width > 0, source.height > 0 else { throw ToolFailure("The web page came out empty.") }
        let content = CGRect(x: margin, y: margin, width: pageSize.width - 2 * margin, height: pageSize.height - 2 * margin)
        let scale = content.width / source.width
        let sliceHeight = content.height / scale
        let count = max(1, Int((source.height / sliceHeight).rounded(.up)))
        guard count <= 2000 else {
            throw ToolFailure("This page is too long to cut into pages.", suggestion: "Choose One long page instead.")
        }

        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else { throw ToolFailure("Couldn't create the PDF.") }
        var box = CGRect(origin: .zero, size: pageSize)
        guard let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { throw ToolFailure("Couldn't create the PDF.") }
        for k in 0..<count {
            ctx.beginPDFPage(nil)
            ctx.saveGState()
            ctx.clip(to: content)
            // Slice k covers source y from top - (k + 1) * sliceHeight to top - k * sliceHeight.
            let sliceBottom = source.maxY - CGFloat(k + 1) * sliceHeight
            ctx.translateBy(x: content.minX, y: content.minY)
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -source.minX, y: -sliceBottom)
            ctx.drawPDFPage(cg)
            ctx.restoreGState()
            ctx.endPDFPage()
        }
        ctx.closePDF()
        guard let doc = PDFDocument(data: data as Data), doc.pageCount == count else {
            throw ToolFailure("Couldn't cut the web page into pages.")
        }
        return doc
    }
}

/// Loads a page in an off-screen WKWebView, then makes a PDF of it or runs a script in it.
/// Shared by Web Page to PDF and Web Clipper.
@MainActor
final class WebPageRenderer: NSObject, WKNavigationDelegate {
    let webView: WKWebView
    private var continuation: CheckedContinuation<Void, Error>?
    /// Counts loads, so a timer left over from an earlier load can't end a later one.
    private var loadNumber = 0

    /// `javaScript: false` for pages we write ourselves (Web Clipper's clean article): nothing in
    /// them runs. Scripts the app evaluates still work.
    init(width: CGFloat, javaScript: Bool = true) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = javaScript
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: width, height: 1000), configuration: config)
        webView.appearance = NSAppearance(named: .aqua)
        super.init()
        webView.navigationDelegate = self
    }

    /// The loaded page's title, or "" if it has none.
    var title: String { webView.title ?? "" }

    static func renderPDF(_ url: URL, width: CGFloat, timeout: TimeInterval) async throws -> Data {
        let renderer = WebPageRenderer(width: width)
        try await renderer.load(url, timeout: timeout)
        return try await renderer.pdf()
    }

    /// Loads a web address or a local .html file and waits until it has finished loading.
    func load(_ url: URL, timeout: TimeInterval) async throws {
        try await navigate(timeout: timeout) { webView in
            if url.isFileURL {
                webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
            } else {
                webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout))
            }
        }
    }

    /// Shows HTML written by the app; relative addresses in it resolve against `baseURL`.
    func load(html: String, baseURL: URL?, timeout: TimeInterval) async throws {
        try await navigate(timeout: timeout) { webView in
            webView.loadHTMLString(html, baseURL: baseURL)
        }
    }

    private func navigate(timeout: TimeInterval, start: (WKWebView) -> Void) async throws {
        loadNumber += 1
        let number = loadNumber
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            continuation = cont
            start(webView)
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                guard let self, self.loadNumber == number, self.continuation != nil else { return }
                self.webView.stopLoading()
                self.finish(ToolFailure("The page didn't finish loading within \(Int(timeout)) seconds.",
                                        suggestion: "Check your internet connection, or try again later."))
            }
        }
    }

    /// Runs a script in its own world (the page's scripts can't see or change it) and returns its result.
    func evaluate(_ script: String) async throws -> Any? {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Any?, Error>) in
            webView.evaluateJavaScript(script, in: nil, in: .defaultClient) { result in
                switch result {
                case .success(let value): cont.resume(returning: value)
                case .failure(let error):
                    cont.resume(throwing: ToolFailure("Couldn't read this page.", suggestion: error.localizedDescription))
                }
            }
        }
    }

    /// The loaded page as one long PDF page, the full height of its content.
    func pdf() async throws -> Data {
        // Give late layout (web fonts, lazy images) a moment, then size the view to the whole page.
        try await Task.sleep(nanoseconds: 400_000_000)
        let height = await contentHeight()
        let width = webView.frame.width
        webView.frame = CGRect(x: 0, y: 0, width: width, height: min(max(height, 100), 200_000))
        try await Task.sleep(nanoseconds: 100_000_000)

        let config = WKPDFConfiguration()
        config.rect = CGRect(x: 0, y: 0, width: width, height: webView.frame.height)
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
            webView.createPDF(configuration: config) { result in
                switch result {
                case .success(let data): cont.resume(returning: data)
                case .failure(let error):
                    cont.resume(throwing: ToolFailure("WebKit couldn't make a PDF of this page.",
                                                      suggestion: error.localizedDescription))
                }
            }
        }
    }

    private func contentHeight() async -> CGFloat {
        await withCheckedContinuation { (cont: CheckedContinuation<CGFloat, Never>) in
            let script = "Math.max(document.documentElement ? document.documentElement.scrollHeight : 0, document.body ? document.body.scrollHeight : 0)"
            webView.evaluateJavaScript(script) { value, _ in
                cont.resume(returning: CGFloat((value as? NSNumber)?.doubleValue ?? 1000))
            }
        }
    }

    private func finish(_ error: Error?) {
        guard let cont = continuation else { return }
        continuation = nil
        if let error { cont.resume(throwing: error) } else { cont.resume() }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finish(nil)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(Self.loadFailure(error))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finish(Self.loadFailure(error))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        finish(ToolFailure("The page crashed while loading.", suggestion: "Try again, or save the page from Safari as a web page first."))
    }

    private static func loadFailure(_ error: Error) -> ToolFailure {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain {
            return ToolFailure("Couldn't load the page: \(ns.localizedDescription)", suggestion: "Check the address and your internet connection.")
        }
        return ToolFailure("Couldn't load the page.", suggestion: ns.localizedDescription)
    }
}

/// Typed or pasted web addresses, turned into .webloc files so they can go through the job
/// runner like any other file.
public enum WebLinks {
    /// Where the link files live: a temporary folder macOS cleans up on its own.
    public static var folder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("FileCaddy Links", isDirectory: true)
    }

    /// True for link files made here, so the app can save their PDFs somewhere people will find them.
    public static func isTyped(_ url: URL) -> Bool {
        url.standardizedFileURL.path.hasPrefix(folder.standardizedFileURL.path + "/")
    }

    /// "example.com/page" → https://example.com/page. Only http and https; needs a real host.
    public static func address(from text: String) throws -> URL {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { throw ToolFailure("Type or paste a web address.") }
        guard !t.contains(where: { $0.isWhitespace }) else {
            throw ToolFailure("“\(t)” isn't a web address.", suggestion: "Paste one address, like https://example.com/page.")
        }
        if !t.contains("://") { t = "https://" + t }
        guard let url = URL(string: t), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty, host.contains(".") || host == "localhost" else {
            throw ToolFailure("“\(text.trimmingCharacters(in: .whitespacesAndNewlines))” isn't a web address.",
                              suggestion: "Use an address like https://example.com/page.")
        }
        return url
    }

    /// Writes a .webloc for the address and returns it. Named after the page, so the PDF is too.
    public static func makeLinkFile(for text: String) throws -> URL {
        let url = try address(from: text)
        let dir = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent(fileName(for: url)).appendingPathExtension("webloc")
        let data = try PropertyListSerialization.data(fromPropertyList: ["URL": url.absoluteString], format: .xml, options: 0)
        try data.write(to: file)
        return file
    }

    /// "https://www.example.com/blog/post-1?x=1" → "example.com blog post-1".
    static func fileName(for url: URL) -> String {
        var host = url.host ?? "web page"
        if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }
        let parts = url.path.split(separator: "/").map(String.init).filter { !$0.isEmpty }.suffix(2)
        let raw = ([host] + parts).joined(separator: " ")
        let cleaned = raw.map { "/:\\?%*|\"<>".contains($0) ? "-" : $0 }
        let name = String(cleaned).trimmingCharacters(in: .whitespaces)
        return String(name.prefix(80)).isEmpty ? "web page" : String(name.prefix(80))
    }
}
