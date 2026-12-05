import CoreGraphics
import Foundation
import FitCore
import FitTools
import ImageIO
import PDFKit
import XCTest

/// Web Clipper end to end on local pages (no network): every format, the whole-page fallback, and
/// the inputs it refuses.
final class WebClipperTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = try Fixtures.folder()
    }

    override func tearDownWithError() throws {
        if let dir { try? FileManager.default.removeItem(at: dir) }
    }

    static let paragraph = "Bread rises because yeast eats the sugars in the flour and breathes out carbon dioxide. "
        + "The gluten in the dough traps those bubbles, so the loaf swells slowly while it rests on the counter. "
        + "A cool kitchen and a long night give the yeast time to make flavour as well as gas, which is why "
        + "overnight dough tastes better than dough that was rushed through in an hour."

    /// A news-style page: menus, an ad column and a footer around a real article.
    private func articlePage() throws -> URL {
        try ImageIOSupport.write(Fixtures.cgImage(width: 64, height: 48, seed: 3), to: dir.appendingPathComponent("loaf.png"), format: .png)
        var html = """
        <!doctype html><html lang="en"><head><meta charset="utf-8">
        <title>How Bread Rises Slowly Overnight | The Baking Times</title>
        <meta name="author" content="Jane Baker">
        <meta property="article:published_time" content="2026-11-30T09:00:00Z">
        </head><body>
        <nav class="menu"><a href="/">Home</a> <a href="/shop">Shop our mixers</a> <a href="/login">Log in</a></nav>
        <div class="layout">
        <aside class="sidebar ad"><p>Sponsored: buy the Turbo Mixer 3000 today and save.</p></aside>
        <article class="post"><h1>How Bread Rises Slowly Overnight</h1>
        <p class="byline">By Jane Baker</p>
        <figure><img src="loaf.png" alt="A risen loaf"><figcaption>A loaf after a night on the counter.</figcaption></figure>
        """
        for i in 1...6 {
            html += "<p>\(Self.paragraph) Paragraph number \(i).</p>\n"
            if i == 3 { html += "<h2>Why time matters</h2><ul><li>More flavour</li><li>Better crumb</li></ul>\n" }
        }
        html += """
        <pre><code class="language-text">flour 500 g
        water 350 g</code></pre>
        </article></div>
        <footer class="footer"><p>Copyright The Baking Times. Subscribe to our newsletter.</p></footer>
        </body></html>
        """
        let url = dir.appendingPathComponent("bread.html")
        try Data(html.utf8).write(to: url)
        return url
    }

    /// A sign-in page: no article to find.
    private func signInPage() throws -> URL {
        let html = """
        <!doctype html><html><head><meta charset="utf-8"><title>Sign in</title></head><body>
        <nav><a href="/">Home</a> <a href="/help">Help</a></nav>
        <h1>Sign in to your account</h1>
        <form><input name="user" placeholder="Email"><input type="password"><button>Sign in</button></form>
        <p>Forgot your password? Reset it here.</p>
        </body></html>
        """
        let url = dir.appendingPathComponent("signin.html")
        try Data(html.utf8).write(to: url)
        return url
    }

    private func saved(_ outcome: ItemOutcome) throws -> URL {
        let report = try XCTUnwrap(outcome.report, "expected Done, got \(outcome)")
        return try XCTUnwrap(report.saved.first)
    }

    private func pixelWidth(_ url: URL) -> Int? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else { return nil }
        return props[kCGImagePropertyPixelWidth] as? Int
    }

    func testArticleToCleanPDF() async throws {
        let out = try await runTool("web-clipper", [try articlePage()], into: dir)
        let pdf = try saved(out[0])
        XCTAssertEqual(pdf.pathExtension, "pdf")
        XCTAssertTrue(pdf.lastPathComponent.contains("Bread"), pdf.lastPathComponent)
        let doc = try XCTUnwrap(PDFDocument(url: pdf))
        let size = try XCTUnwrap(doc.page(at: 0)).bounds(for: .mediaBox).size
        XCTAssertEqual(size.width, 595.28, accuracy: 1, "A4 by default")
        let text = doc.string ?? ""
        XCTAssertTrue(text.contains("Paragraph number 6"), text)
        XCTAssertFalse(text.contains("Turbo Mixer"), "the ad column is gone")
        XCTAssertFalse(text.contains("Shop our mixers"), "the menu is gone")
        XCTAssertFalse(out[0].report?.notes.contains(WebClip.fallbackNote) ?? true)
    }

    func testArticleToMarkdown() async throws {
        let out = try await runTool("web-clipper", [try articlePage()], into: dir, set: ["format=markdown"])
        let file = try saved(out[0])
        XCTAssertEqual(file.pathExtension, "md")
        let md = try String(contentsOf: file, encoding: .utf8)
        XCTAssertEqual(out[0].report?.text, md, "the Markdown is also offered to copy")
        XCTAssertTrue(md.hasPrefix("# How Bread Rises Slowly Overnight\n"), md)
        XCTAssertTrue(md.contains("Jane Baker"), md)
        XCTAssertTrue(md.contains("Source: <file://"), md)
        XCTAssertTrue(md.contains("Published 2026-11-30"), md)
        XCTAssertTrue(md.contains("Clipped "), md)
        XCTAssertTrue(md.contains("## Why time matters"), md)
        XCTAssertTrue(md.contains("- More flavour"), md)
        // Readability drops class names, so the code block keeps its lines but not its language.
        XCTAssertTrue(md.contains("```\nflour 500 g\nwater 350 g\n```") || md.contains("```text\nflour 500 g\nwater 350 g\n```"), md)
        XCTAssertTrue(md.contains("loaf.png)"), md)
        XCTAssertTrue(md.contains("Paragraph number 6."), md)
        XCTAssertFalse(md.contains("Turbo Mixer"), md)
        XCTAssertFalse(md.contains("Shop our mixers"), md)

        let noPictures = try await runTool("web-clipper", [try articlePage()], into: dir, set: ["format=markdown", "keepImages=false"])
        let plain = try String(contentsOf: try saved(noPictures[0]), encoding: .utf8)
        XCTAssertFalse(plain.contains("loaf.png"), plain)
    }

    func testArticleAndWholePageAsImages() async throws {
        let page = try articlePage()
        let clean = try await runTool("web-clipper", [page], into: dir, set: ["format=image"])
        let cleanPNG = try saved(clean[0])
        XCTAssertEqual(cleanPNG.pathExtension, "png")
        XCTAssertEqual(pixelWidth(cleanPNG), 1600, "800 px reading page at 2x")

        let full = try await runTool("web-clipper", [page], into: dir, set: ["format=fullPage"])
        let fullPNG = try saved(full[0])
        XCTAssertEqual(fullPNG.pathExtension, "png")
        XCTAssertEqual(pixelWidth(fullPNG), 2000, "1000 px browser window at 2x")
        XCTAssertNotEqual(cleanPNG, fullPNG)
    }

    func testNotAnArticleSavesTheWholePage() async throws {
        let page = try signInPage()
        let pdf = try await runTool("web-clipper", [page], into: dir)
        XCTAssertTrue(pdf[0].report?.notes.contains(WebClip.fallbackNote) ?? false, "\(pdf[0])")
        let doc = try XCTUnwrap(PDFDocument(url: try saved(pdf[0])))
        XCTAssertTrue(doc.string?.contains("Sign in to your account") ?? false)

        let md = try await runTool("web-clipper", [page], into: dir, set: ["format=markdown"])
        XCTAssertTrue(md[0].report?.notes.contains(WebClip.fallbackNote) ?? false, "\(md[0])")
        let text = try String(contentsOf: try saved(md[0]), encoding: .utf8)
        XCTAssertTrue(text.contains("Sign in to your account"), text)
        XCTAssertTrue(text.contains("Forgot your password?"), text)
    }

    func testWeblocInputAndRefusals() async throws {
        let page = try articlePage()
        let webloc = dir.appendingPathComponent("Saved Link.webloc")
        let plist = try PropertyListSerialization.data(fromPropertyList: ["URL": page.absoluteString], format: .xml, options: 0)
        try plist.write(to: webloc)
        let out = try await runTool("web-clipper", [webloc], into: dir, set: ["pageSize=single"])
        let doc = try XCTUnwrap(PDFDocument(url: try saved(out[0])))
        XCTAssertEqual(doc.pageCount, 1)

        let txt = dir.appendingPathComponent("notes.txt")
        try Data("hello".utf8).write(to: txt)
        let skipped = try await runTool("web-clipper", [txt], into: dir)
        XCTAssertTrue(skipped[0].isSkipped, "\(skipped[0])")

        let bad = try await runTool("web-clipper", [page], into: dir, set: ["format=docx"])
        XCTAssertTrue(bad[0].isFailed, "\(bad[0])")
    }

    func testWebClipperTakesTypedAddresses() {
        XCTAssertTrue(ToolRegistry.tool(id: "web-clipper")?.descriptor.takesWebAddresses ?? false)
        XCTAssertTrue(ToolRegistry.tool(id: "web-to-pdf")?.descriptor.takesWebAddresses ?? false)
        XCTAssertFalse(ToolRegistry.tool(id: "compress-pdf")?.descriptor.takesWebAddresses ?? true)
    }
}
