import Foundation

/// What Web Clipper's page script reports about a loaded page: the article Readability found (if
/// any), whether the page looks like an article at all, and the whole page's HTML when needed.
public struct WebPageReading: Codable, Equatable, Sendable {
    public struct Article: Codable, Equatable, Sendable {
        public var title: String
        public var byline: String
        public var siteName: String
        public var publishedTime: String
        public var excerpt: String
        /// The clean article as HTML (links and images already absolute).
        public var content: String
        /// Characters of text in the article.
        public var textLength: Int

        public init(title: String = "", byline: String = "", siteName: String = "", publishedTime: String = "",
                    excerpt: String = "", content: String, textLength: Int) {
            self.title = title
            self.byline = byline
            self.siteName = siteName
            self.publishedTime = publishedTime
            self.excerpt = excerpt
            self.content = content
            self.textLength = textLength
        }
    }

    public var pageTitle: String
    /// Readability's own quick check (`isProbablyReaderable`).
    public var readerable: Bool
    public var article: Article?
    /// `document.body.innerHTML`, only asked for when making Markdown.
    public var pageHTML: String?

    public init(pageTitle: String = "", readerable: Bool, article: Article?, pageHTML: String? = nil) {
        self.pageTitle = pageTitle
        self.readerable = readerable
        self.article = article
        self.pageHTML = pageHTML
    }
}

/// The parts of Web Clipper that don't need WebKit: deciding whether there's an article, the
/// Markdown file, the clean reading page and the file name.
public enum WebClip {
    /// Below this many characters Readability has found a fragment, not an article.
    public static let minimumArticleLength = 250
    /// A page Readability's quick check doesn't call an article still counts with this much text.
    public static let confidentArticleLength = 1500

    public static let fallbackNote = "This page doesn't look like an article; saved the whole page instead."

    /// The article to keep, or nil when the page should be saved whole instead.
    public static func article(in reading: WebPageReading) -> WebPageReading.Article? {
        guard let article = reading.article,
              !article.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              article.textLength >= minimumArticleLength else { return nil }
        if !reading.readerable && article.textLength < confidentArticleLength { return nil }
        return article
    }

    /// "2026-11-30T09:00:00Z" → "2026-11-30"; anything else as it is.
    public static func shortDate(_ text: String) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let head = t.prefix(10)
        let pattern = head.count == 10 && head.enumerated().allSatisfy { k, c in (k == 4 || k == 7) ? c == "-" : c.isNumber }
        return pattern ? String(head) : t
    }

    static func isoDay(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    /// A Markdown file: title, byline, source and dates on top, then the body.
    public static func markdown(title: String, byline: String = "", siteName: String = "", source: URL?,
                                published: String = "", clipped: Date, body: String) -> String {
        var head: [String] = []
        let byParts = [byline, siteName].map { HTMLMarkdown.singleLine(HTMLMarkdown.escape($0)) }.filter { !$0.isEmpty }
        var seen = Set<String>()
        let uniqueBy = byParts.filter { seen.insert($0.lowercased()).inserted }
        if !uniqueBy.isEmpty {
            let first = uniqueBy[0].lowercased().hasPrefix("by ") ? uniqueBy[0] : "By " + uniqueBy[0]
            head.append(([first] + uniqueBy.dropFirst()).joined(separator: " · "))
        }
        if let source { head.append("Source: <\(HTMLMarkdown.linkTarget(source))>") }
        var dates: [String] = []
        let pub = shortDate(published)
        if !pub.isEmpty { dates.append("Published \(pub)") }
        dates.append("Clipped \(isoDay(clipped))")
        head.append(dates.joined(separator: " · "))

        let cleanTitle = HTMLMarkdown.singleLine(HTMLMarkdown.escape(title))
        var out = "# \(cleanTitle.isEmpty ? "Untitled" : cleanTitle)\n\n"
        out += head.joined(separator: "  \n")
        out += "\n\n---\n\n"
        out += body.trimmingCharacters(in: .whitespacesAndNewlines)
        out += "\n"
        return out
    }

    /// The article as a quiet, readable page to render as a PDF or picture.
    public static func readerHTML(_ article: WebPageReading.Article, source: URL?, keepImages: Bool) -> String {
        var meta: [String] = []
        let by = [article.byline, article.siteName].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if !by.isEmpty { meta.append(escapeHTML(by.joined(separator: " · "))) }
        let pub = shortDate(article.publishedTime)
        if !pub.isEmpty { meta.append(escapeHTML(pub)) }
        if let source, !source.isFileURL {
            let shown = (source.host ?? source.absoluteString).replacingOccurrences(of: "www.", with: "")
            meta.append("<a href=\"\(escapeHTML(source.absoluteString))\">\(escapeHTML(shown))</a>")
        }
        let hideImages = keepImages ? "" : "img, picture, video, svg, iframe, canvas { display: none !important; }"
        return """
        <!doctype html>
        <html><head><meta charset="utf-8"><meta name="color-scheme" content="light">
        <meta name="viewport" content="width=device-width">
        <title>\(escapeHTML(article.title))</title>
        <style>
        html { background: #fff; }
        body { margin: 0; padding: 44px 40px 60px; color: #1d1d1f; -webkit-text-size-adjust: 100%;
               font: 19px/1.62 "New York", "Iowan Old Style", Georgia, serif; overflow-wrap: break-word; }
        main { max-width: 680px; margin: 0 auto; }
        h1.fc-title { font: 700 34px/1.18 -apple-system, "Helvetica Neue", Arial, sans-serif; margin: 0 0 12px; letter-spacing: -0.01em; }
        .fc-meta { font: 14px/1.5 -apple-system, "Helvetica Neue", Arial, sans-serif; color: #6e6e73;
                   margin: 0 0 30px; padding-bottom: 18px; border-bottom: 1px solid #e5e5ea; }
        .fc-meta span + span::before { content: " · "; }
        .fc-meta a { color: inherit; text-decoration: none; }
        h1, h2, h3, h4, h5, h6 { font-family: -apple-system, "Helvetica Neue", Arial, sans-serif; line-height: 1.25; margin: 1.6em 0 0.5em; }
        p, ul, ol, blockquote, pre, table, figure { margin: 0 0 1.1em; }
        img, video, svg, picture, iframe { max-width: 100%; height: auto; }
        figure { margin-left: 0; margin-right: 0; }
        figcaption { font: 14px/1.45 -apple-system, "Helvetica Neue", Arial, sans-serif; color: #6e6e73; margin-top: 6px; }
        pre { white-space: pre-wrap; background: #f5f5f7; padding: 12px 14px; border-radius: 8px; }
        code, pre, kbd { font-family: ui-monospace, Menlo, monospace; font-size: 0.84em; }
        blockquote { padding-left: 18px; border-left: 3px solid #d2d2d7; color: #424245; margin-left: 0; }
        a { color: #0a5fb4; text-decoration: none; }
        table { border-collapse: collapse; font-size: 0.9em; }
        td, th { border: 1px solid #d2d2d7; padding: 6px 8px; vertical-align: top; }
        hr { border: 0; border-top: 1px solid #e5e5ea; margin: 2em 0; }
        \(hideImages)
        </style></head>
        <body><main>
        <h1 class="fc-title">\(escapeHTML(article.title.isEmpty ? "Untitled" : article.title))</h1>
        \(meta.isEmpty ? "" : "<div class=\"fc-meta\">" + meta.map { "<span>\($0)</span>" }.joined() + "</div>")
        <article>\(article.content)</article>
        </main></body></html>
        """
    }

    public static func escapeHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// A file name from the article's title ("How to Bake Bread"), or nil if there's no usable title.
    public static func fileName(forTitle title: String) -> String? {
        let cleaned = title.map { "/:\\?%*|\"<>\n\r\t".contains($0) ? " " : $0 }
        let single = HTMLMarkdown.collapse(String(cleaned)).trimmingCharacters(in: .whitespaces)
        var name = String(single.prefix(80)).trimmingCharacters(in: .whitespaces)
        while name.hasPrefix(".") { name.removeFirst() }
        return name.isEmpty ? nil : name
    }
}
