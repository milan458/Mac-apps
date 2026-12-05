import Foundation
import XCTest
@testable import FitCore

// Web Clipper's plain-Foundation parts: HTML → Markdown, and deciding article vs whole page.

final class HTMLMarkdownTests: XCTestCase {
    private let base = URL(string: "https://example.com/blog/post")!

    private func md(_ html: String, images: Bool = true) -> String {
        HTMLMarkdown(baseURL: base, includeImages: images).markdown(fromHTML: html)
    }

    func testHeadingsParagraphsEmphasisAndLinks() {
        let html = "<h2>Hello &amp; welcome</h2><p>Some <strong>bold</strong> and <em>italic</em> text with a <a href=\"/about\">link</a>.</p>"
        XCTAssertEqual(md(html), "## Hello & welcome\n\nSome **bold** and *italic* text with a [link](https://example.com/about).")
    }

    func testNestedAndOrderedLists() {
        let html = "<ul><li>One</li><li>Two<ul><li>Two A</li></ul></li></ul><ol start=\"3\"><li>Three</li><li>Four</li></ol>"
        XCTAssertEqual(md(html), "- One\n- Two\n  - Two A\n\n3. Three\n4. Four")
    }

    func testCodeBlocksKeepTheirLinesAndLanguage() {
        let html = "<pre><code class=\"language-swift\">let x = 1 &lt; 2\nprint(x)\n</code></pre><p>Use <code>a*b</code> here</p>"
        XCTAssertEqual(md(html), "```swift\nlet x = 1 < 2\nprint(x)\n```\n\nUse `a*b` here")
    }

    func testBlockquoteAndRule() {
        let html = "<blockquote><p>Quoted line</p><p>Second</p></blockquote><hr><p>After</p>"
        XCTAssertEqual(md(html), "> Quoted line\n>\n> Second\n\n---\n\nAfter")
    }

    func testImagesBecomeRemoteLinksOrAreLeftOut() {
        let html = "<figure><img src=\"pic.jpg\" alt=\"A cat\"><figcaption>The cat</figcaption></figure>"
        XCTAssertEqual(md(html), "![A cat](https://example.com/blog/pic.jpg)\n\n*The cat*")
        XCTAssertEqual(md(html, images: false), "*The cat*")
        // Inline data: pictures are dropped rather than pasted into the text.
        XCTAssertEqual(md("<p><img src=\"data:image/png;base64,AAAA\" alt=\"x\">Text</p>"), "Text")
    }

    func testEscapesWhatWouldBecomeFormatting() {
        XCTAssertEqual(md("<p>2. Not a list *really* [x]</p>"), "2\\. Not a list \\*really\\* \\[x\\]")
        XCTAssertEqual(md("<p># not a heading</p>"), "\\# not a heading")
        XCTAssertEqual(md("<p>snake_case and a &lt;tag&gt;</p>"), "snake\\_case and a \\<tag>")
    }

    func testLineBreaksAndWhitespace() {
        XCTAssertEqual(md("<p>Line one<br>Line two</p>"), "Line one  \nLine two")
        XCTAssertEqual(md("<p>\n   lots   of\n\n spaces  </p>"), "lots of spaces")
    }

    func testDropsScriptsStylesHiddenPartsAndUselessLinks() {
        let html = "<p>Keep</p><script>var a = '<p>no</p>';</script><style>p { color: red }</style><p hidden>secret</p>"
            + "<nav><a href=\"/\">Home</a></nav><p><a href=\"javascript:void(0)\">Click</a> and <a href=\"#top\">top</a></p>"
        XCTAssertEqual(md(html), "Keep\n\nClick and top")
    }

    func testForgivesUnclosedTags() {
        XCTAssertEqual(md("<p>First<p>Second<ul><li>a<li>b</ul>"), "First\n\nSecond\n\n- a\n- b")
        XCTAssertEqual(md("<div>Text <b>bold</div> after"), "Text **bold**\n\nafter")
    }

    func testSimpleTable() {
        let html = "<table><tr><th>Name</th><th>Size</th></tr><tr><td>A | B</td><td>1</td></tr></table>"
        XCTAssertEqual(md(html), "| Name | Size |\n| --- | --- |\n| A \\| B | 1 |")
    }

    func testEntities() {
        XCTAssertEqual(HTMLParser.decodeEntities("Tom &amp; Jerry &#8212; &#x41; &unknown; & alone"), "Tom & Jerry — A &unknown; & alone")
        XCTAssertEqual(HTMLParser.parse("<p title=\"a &quot;b&quot;\">x</p>"),
                       [.element("p", ["title": "a \"b\""], [.text("x")])])
    }
}

final class WebClipTests: XCTestCase {
    private typealias Article = WebPageReading.Article

    func testArticleOrWholePage() {
        let long = Article(title: "T", content: "<p>text</p>", textLength: 2000)
        let medium = Article(title: "T", content: "<p>text</p>", textLength: 600)
        let short = Article(title: "T", content: "<p>text</p>", textLength: 80)
        let empty = Article(title: "T", content: "  ", textLength: 2000)

        XCTAssertNil(WebClip.article(in: WebPageReading(readerable: true, article: nil)), "Readability found nothing")
        XCTAssertNil(WebClip.article(in: WebPageReading(readerable: true, article: short)), "too short to be an article")
        XCTAssertNil(WebClip.article(in: WebPageReading(readerable: true, article: empty)), "no content")
        XCTAssertNil(WebClip.article(in: WebPageReading(readerable: false, article: medium)), "not an article and not much text")
        XCTAssertEqual(WebClip.article(in: WebPageReading(readerable: true, article: medium)), medium)
        XCTAssertEqual(WebClip.article(in: WebPageReading(readerable: false, article: long)), long, "lots of text counts anyway")
    }

    func testReadingDecodesFromThePageScriptsJSON() throws {
        let json = #"{"pageTitle":"Page","readerable":true,"article":{"title":"T","byline":"B","siteName":"S","publishedTime":"","excerpt":"E","content":"<p>x</p>","textLength":5}}"#
        let reading = try JSONDecoder().decode(WebPageReading.self, from: Data(json.utf8))
        XCTAssertEqual(reading.article?.byline, "B")
        XCTAssertNil(reading.pageHTML)
        let none = try JSONDecoder().decode(WebPageReading.self, from: Data(#"{"pageTitle":"","readerable":false}"#.utf8))
        XCTAssertNil(none.article)
    }

    func testMarkdownFileHasTitleBylineSourceAndDates() {
        let clipped = Date(timeIntervalSince1970: 1_796_472_000) // 5 Dec 2026, 12:00 UTC
        let text = WebClip.markdown(title: "Hello *World*", byline: "Jane Doe", siteName: "Example News",
                                    source: URL(string: "https://example.com/a")!, published: "2026-11-30T09:00:00Z",
                                    clipped: clipped, body: "Body text\n")
        XCTAssertEqual(text, "# Hello \\*World\\*\n\nBy Jane Doe · Example News  \nSource: <https://example.com/a>  \n"
                       + "Published 2026-11-30 · Clipped 2026-12-05\n\n---\n\nBody text\n")
        let bare = WebClip.markdown(title: "", source: nil, clipped: clipped, body: "x")
        XCTAssertEqual(bare, "# Untitled\n\nClipped 2026-12-05\n\n---\n\nx\n")
    }

    func testDatesAndFileNames() {
        XCTAssertEqual(WebClip.shortDate("2026-11-30T09:00:00Z"), "2026-11-30")
        XCTAssertEqual(WebClip.shortDate(" Nov 30 "), "Nov 30")
        XCTAssertEqual(WebClip.fileName(forTitle: "How to: bake/bread?"), "How to bake bread")
        XCTAssertEqual(WebClip.fileName(forTitle: " .hidden "), "hidden")
        XCTAssertNil(WebClip.fileName(forTitle: "  /  "))
        XCTAssertEqual(WebClip.fileName(forTitle: String(repeating: "a", count: 200))?.count, 80)
    }

    func testReaderPageEscapesTheTitleAndCanHidePictures() {
        let a = Article(title: "<Breaking> & news", byline: "Jane", content: "<p>Body</p>", textLength: 500)
        let html = WebClip.readerHTML(a, source: URL(string: "https://www.example.com/x"), keepImages: true)
        XCTAssertTrue(html.contains("&lt;Breaking&gt; &amp; news"))
        XCTAssertTrue(html.contains("<article><p>Body</p></article>"))
        XCTAssertTrue(html.contains(">example.com</a>"))
        XCTAssertFalse(html.contains("display: none"))
        XCTAssertTrue(WebClip.readerHTML(a, source: nil, keepImages: false).contains("img, picture, video, svg, iframe, canvas { display: none !important; }"))
    }
}
