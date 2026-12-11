import AppKit
import CoreGraphics
import Foundation
import FitCore
@testable import FitTools
import ImageIO
import PDFKit
import XCTest

/// The document tools end to end on files made here (no network): Markdown to PDF, Word and web
/// page; Word, web pages and PDFs to Markdown; RTF to Word and PDF; shrinking the pictures in a
/// PowerPoint file; and an EPUB to PDF. Convert Pages, Numbers & Keynote needs the iWork apps, so
/// only its skips are run here (its script is tested in FitCore).
final class DocumentToolsRunTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = try Fixtures.folder()
    }

    override func tearDownWithError() throws {
        if let dir { try? FileManager.default.removeItem(at: dir) }
    }

    private func saved(_ outcome: ItemOutcome) throws -> URL {
        let report = try XCTUnwrap(outcome.report, "expected Done, got \(outcome)")
        return try XCTUnwrap(report.saved.first)
    }

    private func write(_ text: String, _ name: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func markdownFile(paragraphs: Int = 3) throws -> URL {
        try ImageIOSupport.write(Fixtures.cgImage(width: 120, height: 80, seed: 4), to: dir.appendingPathComponent("chart.png"), format: .png)
        var md = """
        # Garden Notes

        Tomatoes need **full sun** and *steady* water. See [the guide](https://example.com/guide).

        - Water in the morning
        - Feed every two weeks
            - Liquid feed works best

        | Plant | Days |
        |---|--:|
        | Tomato | 70 |
        | Bean | 55 |

        ```swift
        let rows = 4
        ```

        ![A chart](chart.png)

        ![Online picture](https://example.com/photo.jpg)

        """
        for i in 1...paragraphs {
            md += "Paragraph \(i) talks about compost, mulch and the slow work of worms turning leaves into soil over a winter.\n\n"
        }
        return try write(md, "garden.md")
    }

    // MARK: Markdown to PDF

    func testMarkdownToPDF() async throws {
        let out = try await runTool("markdown-to-pdf", [try markdownFile()], into: dir)
        let pdf = try saved(out[0])
        XCTAssertEqual(pdf.pathExtension, "pdf")
        let doc = try XCTUnwrap(PDFDocument(url: pdf))
        let size = try XCTUnwrap(doc.page(at: 0)).bounds(for: .mediaBox).size
        XCTAssertEqual(size.width, 595.28, accuracy: 1, "A4 by default")
        let text = doc.string ?? ""
        XCTAssertTrue(text.contains("Garden Notes"), text)
        XCTAssertTrue(text.contains("Water in the morning"), text)
        XCTAssertTrue(text.contains("Tomato"), text)
        XCTAssertFalse(text.contains("**"), "Markdown marks are rendered, not shown")
        let notes = out[0].report?.notes ?? []
        XCTAssertTrue(notes.contains { $0.contains("stored online") }, "\(notes)")
    }

    func testLongMarkdownBreaksIntoNumberedPages() async throws {
        let out = try await runTool("markdown-to-pdf", [try markdownFile(paragraphs: 120)], into: dir, set: ["pageSize=letter"])
        let doc = try XCTUnwrap(PDFDocument(url: try saved(out[0])))
        XCTAssertGreaterThan(doc.pageCount, 2)
        XCTAssertEqual(try XCTUnwrap(doc.page(at: 0)).bounds(for: .mediaBox).width, 612, accuracy: 1)
        XCTAssertTrue(doc.string?.contains("Paragraph 120") ?? false)
        // The page number sits at the foot of the second page.
        XCTAssertTrue(doc.page(at: 1)?.string?.contains("2") ?? false)
    }

    func testMarkdownToWordAndWebPage() async throws {
        let md = try markdownFile()
        let word = try saved(try await runTool("markdown-to-pdf", [md], into: dir, set: ["format=docx"])[0])
        XCTAssertEqual(word.pathExtension, "docx")
        let zip = try PackageZipReader(url: word)
        let body = String(decoding: try XCTUnwrap(try zip.data(named: "word/document.xml")), as: UTF8.self)
        XCTAssertTrue(body.contains("Garden Notes"))
        XCTAssertTrue(body.contains("Water in the morning"))

        let html = try saved(try await runTool("markdown-to-pdf", [md], into: dir, set: ["format=html"])[0])
        let page = try String(contentsOf: html, encoding: .utf8)
        XCTAssertTrue(page.contains("<h1"), page)
        XCTAssertTrue(page.contains("data:image/png;base64,"), "the local picture is embedded")
        XCTAssertFalse(page.contains("https://example.com/photo.jpg"), "the online picture is left out")
    }

    // MARK: Convert to Markdown

    func testWordToMarkdown() async throws {
        let w = "xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\""
        let body = "<w:p><w:pPr><w:pStyle w:val=\"Heading1\"/></w:pPr><w:r><w:t>Plan</w:t></w:r></w:p>"
            + "<w:p><w:r><w:t xml:space=\"preserve\">Ship it </w:t></w:r><w:r><w:rPr><w:b/></w:rPr><w:t>soon</w:t></w:r></w:p>"
        let document = "<?xml version=\"1.0\"?><w:document \(w)><w:body>\(body)</w:body></w:document>"
        let styles = "<?xml version=\"1.0\"?><w:styles \(w)><w:style w:type=\"paragraph\" w:styleId=\"Heading1\"><w:name w:val=\"heading 1\"/></w:style></w:styles>"
        let rels = "<?xml version=\"1.0\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
            + "<Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"word/document.xml\"/></Relationships>"
        var zip = PackageZipWriter()
        try zip.add("[Content_Types].xml", data: Data("<Types/>".utf8))
        try zip.add("_rels/.rels", data: Data(rels.utf8))
        try zip.add("word/document.xml", data: Data(document.utf8))
        try zip.add("word/styles.xml", data: Data(styles.utf8))
        let docx = dir.appendingPathComponent("plan.docx")
        try zip.finish().write(to: docx)

        let out = try await runTool("convert-to-markdown", [docx], into: dir)
        let md = try String(contentsOf: try saved(out[0]), encoding: .utf8)
        XCTAssertEqual(md, "# Plan\n\nShip it **soon**\n")
        XCTAssertEqual(out[0].report?.text, md)
    }

    func testWebPageToMarkdown() async throws {
        let page = try write("""
        <!doctype html><html><head><title>Ignored title</title><style>p { color: red }</style></head><body>
        <h2>Shopping</h2><ul><li>Eggs</li><li><a href="https://example.com/milk">Milk</a></li></ul>
        </body></html>
        """, "list.html")
        let md = try String(contentsOf: try saved(try await runTool("convert-to-markdown", [page], into: dir)[0]), encoding: .utf8)
        XCTAssertTrue(md.contains("## Shopping"), md)
        XCTAssertTrue(md.contains("[Milk](https://example.com/milk)"), md)
        XCTAssertFalse(md.contains("color: red"), md)

        let plain = try await runTool("convert-to-markdown", [page], into: dir, preset: "Text for AI chats")
        let text = try String(contentsOf: try saved(plain[0]), encoding: .utf8)
        XCTAssertTrue(text.contains("Milk"), text)
        XCTAssertFalse(text.contains("example.com"), text)
    }

    func testPDFToMarkdown() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "notes.pdf", pages: 2, textPrefix: "Section")
        let md = try String(contentsOf: try saved(try await runTool("convert-to-markdown", [pdf], into: dir)[0]), encoding: .utf8)
        XCTAssertTrue(md.contains("Section 1 of 2. The quick brown fox jumps over the lazy dog."), md)
        XCTAssertTrue(md.contains("Section 2 of 2."), md)

        let scan = try Fixtures.scannedPDF(in: dir)
        let failed = try await runTool("convert-to-markdown", [scan], into: dir)
        XCTAssertTrue(failed[0].failure?.suggestion?.contains("Make PDF Searchable") == true, "\(failed[0])")
    }

    // MARK: Convert Documents

    @MainActor
    private func rtfFile() throws -> URL {
        let text = NSMutableAttributedString(string: "Meeting Notes\n", attributes: [.font: NSFont.boldSystemFont(ofSize: 22)])
        text.append(NSAttributedString(string: "We agreed to paint the shed green before spring.\n",
                                       attributes: [.font: NSFont.systemFont(ofSize: 12)]))
        let data = try text.data(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        let url = dir.appendingPathComponent("notes.rtf")
        try data.write(to: url)
        return url
    }

    func testRTFToWordPDFTextAndMarkdown() async throws {
        let rtf = try await rtfFile()
        let word = try saved(try await runTool("convert-documents", [rtf], into: dir, set: ["format=docx"])[0])
        XCTAssertEqual(word.pathExtension, "docx")
        let xml = String(decoding: try XCTUnwrap(try PackageZipReader(url: word).data(named: "word/document.xml")), as: UTF8.self)
        XCTAssertTrue(xml.contains("paint the shed green"), xml)

        let pdf = try saved(try await runTool("convert-documents", [rtf], into: dir)[0])
        let doc = try XCTUnwrap(PDFDocument(url: pdf))
        XCTAssertEqual(doc.pageCount, 1)
        XCTAssertTrue(doc.string?.contains("paint the shed green") ?? false)

        let txt = try saved(try await runTool("convert-documents", [rtf], into: dir, set: ["format=txt"])[0])
        let plain = try String(contentsOf: txt, encoding: .utf8)
        XCTAssertTrue(plain.hasPrefix("Meeting Notes\nWe agreed to paint the shed green before spring."), plain)

        let md = try saved(try await runTool("convert-documents", [rtf], into: dir, set: ["format=md"])[0])
        XCTAssertTrue(try String(contentsOf: md, encoding: .utf8).hasPrefix("# Meeting Notes\n"))

        let same = try await runTool("convert-documents", [rtf], into: dir, set: ["format=rtf"])
        XCTAssertTrue(same[0].isSkipped, "\(same[0])")
    }

    func testMarkdownAndWebPageToPDF() async throws {
        let pdf = try saved(try await runTool("convert-documents", [try markdownFile()], into: dir)[0])
        XCTAssertTrue(PDFDocument(url: pdf)?.string?.contains("Garden Notes") ?? false)
        let page = try write("<html><body><h1>Hello page</h1><img src=\"https://example.com/x.png\"><p>Body text.</p></body></html>", "hello.html")
        let web = try saved(try await runTool("convert-documents", [page], into: dir)[0])
        XCTAssertTrue(PDFDocument(url: web)?.string?.contains("Hello page") ?? false)
    }

    // MARK: Compress PowerPoint & Word

    private func jpeg(width: Int, height: Int, quality: Double = 0.98) throws -> Data {
        let out = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(out as CFMutableData, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, Fixtures.cgImage(width: width, height: height, seed: 7),
                                   [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return out as Data
    }

    private func png(width: Int, height: Int, alpha: Bool) throws -> Data {
        let out = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(out as CFMutableData, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, Fixtures.cgImage(width: width, height: height, alpha: alpha, seed: 9), nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return out as Data
    }

    private func deck() throws -> URL {
        let types = """
        <?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">\
        <Default Extension="xml" ContentType="application/xml"/><Default Extension="jpeg" ContentType="image/jpeg"/>\
        <Default Extension="png" ContentType="image/png"/>\
        <Override PartName="/ppt/slides/slide1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/></Types>
        """
        let slideRels = """
        <?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
        <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="../media/image1.jpeg"/>\
        <Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="../media/image2.png"/>\
        <Relationship Id="rId4" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="../media/logo.png"/>\
        </Relationships>
        """
        var zip = PackageZipWriter()
        try zip.add("[Content_Types].xml", data: Data(types.utf8))
        try zip.add("ppt/slides/slide1.xml", data: Data("<p:sld xmlns:p=\"x\"><p:cSld>Slide text</p:cSld></p:sld>".utf8))
        try zip.add("ppt/slides/_rels/slide1.xml.rels", data: Data(slideRels.utf8))
        try zip.add("ppt/media/image1.jpeg", data: try jpeg(width: 4000, height: 3000), compress: false)
        try zip.add("ppt/media/image2.png", data: try png(width: 2400, height: 1600, alpha: false), compress: false)
        try zip.add("ppt/media/logo.png", data: try png(width: 1200, height: 1200, alpha: true), compress: false)
        let url = dir.appendingPathComponent("deck.pptx")
        try zip.finish().write(to: url)
        return url
    }

    func testCompressOfficeShrinksPicturesAndKeepsThePackageValid() async throws {
        let input = try deck()
        let out = try await runTool("compress-office", [input], into: dir)
        let result = try saved(out[0])
        XCTAssertTrue(result.lastPathComponent.hasSuffix("-compressed.pptx"), result.lastPathComponent)
        XCTAssertLessThan(ByteSize.of(result), ByteSize.of(input) / 2)

        let zip = try PackageZipReader(url: result)
        XCTAssertEqual(zip.entries.first?.name, "[Content_Types].xml", "entries keep their order")
        XCTAssertEqual(String(decoding: try XCTUnwrap(try zip.data(named: "ppt/slides/slide1.xml")), as: UTF8.self),
                       "<p:sld xmlns:p=\"x\"><p:cSld>Slide text</p:cSld></p:sld>")
        for entry in zip.entries { XCTAssertNoThrow(try zip.data(for: entry), entry.name) }

        // The big photo is now at most 1920 px wide.
        let photo = try XCTUnwrap(try zip.data(named: "ppt/media/image1.jpeg"))
        let src = try XCTUnwrap(CGImageSourceCreateWithData(photo as CFData, nil))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
        XCTAssertEqual((props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue, 1920)

        // The see-through logo stays a PNG; the opaque one may become a JPEG, and the slide points at whichever exists.
        XCTAssertTrue(zip.contains("ppt/media/logo.png"))
        let rels = String(decoding: try XCTUnwrap(try zip.data(named: "ppt/slides/_rels/slide1.xml.rels")), as: UTF8.self)
        if zip.contains("ppt/media/image2.jpeg") {
            XCTAssertFalse(zip.contains("ppt/media/image2.png"))
            XCTAssertTrue(rels.contains("Target=\"../media/image2.jpeg\""), rels)
        } else {
            XCTAssertTrue(rels.contains("Target=\"../media/image2.png\""), rels)
        }
        XCTAssertTrue(out[0].report?.notes.first?.contains("smaller") ?? false)
    }

    func testCompressOfficeSkipsFilesWithoutPicturesAndExplainsPasswords() async throws {
        var zip = PackageZipWriter()
        try zip.add("[Content_Types].xml", data: Data("<Types/>".utf8))
        try zip.add("word/document.xml", data: Data("<w:document/>".utf8))
        let plain = dir.appendingPathComponent("plain.docx")
        try zip.finish().write(to: plain)
        let skipped = try await runTool("compress-office", [plain], into: dir)
        XCTAssertTrue(skipped[0].isSkipped, "\(skipped[0])")

        let locked = dir.appendingPathComponent("locked.docx")
        try Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1] + [UInt8](repeating: 0, count: 504)).write(to: locked)
        let failed = try await runTool("compress-office", [locked], into: dir)
        XCTAssertTrue(failed[0].failure?.message.contains("password") == true, "\(failed[0])")
    }

    // MARK: EPUB to PDF

    func testEPUBToPDF() async throws {
        let container = """
        <?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">\
        <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>
        """
        let opf = """
        <?xml version="1.0" encoding="utf-8"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0">\
        <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>Small Tales</dc:title><dc:creator>A. Writer</dc:creator></metadata>\
        <manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>\
        <item id="c1" href="one.xhtml" media-type="application/xhtml+xml"/><item id="c2" href="two.xhtml" media-type="application/xhtml+xml"/>\
        <item id="css" href="book.css" media-type="text/css"/></manifest>\
        <spine><itemref idref="c1"/><itemref idref="c2"/></spine></package>
        """
        let nav = """
        <?xml version="1.0"?><html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>\
        <nav epub:type="toc"><ol><li><a href="one.xhtml">The Fox</a></li><li><a href="two.xhtml">The Crow</a></li></ol></nav></body></html>
        """
        func chapter(_ title: String, _ paragraphs: Int) -> String {
            var body = "<h1>\(title)</h1>"
            for i in 1...paragraphs { body += "<p>\(title) paragraph \(i): the animals met by the river and talked until the light went.</p>" }
            return """
            <?xml version="1.0" encoding="utf-8"?><html xmlns="http://www.w3.org/1999/xhtml"><head><title>\(title)</title>\
            <link rel="stylesheet" href="book.css"/></head><body>\(body)</body></html>
            """
        }
        var zip = PackageZipWriter()
        try zip.add("mimetype", data: Data("application/epub+zip".utf8), compress: false)
        try zip.add("META-INF/container.xml", data: Data(container.utf8))
        try zip.add("OEBPS/content.opf", data: Data(opf.utf8))
        try zip.add("OEBPS/nav.xhtml", data: Data(nav.utf8))
        try zip.add("OEBPS/book.css", data: Data("p { text-indent: 1em; }".utf8))
        try zip.add("OEBPS/one.xhtml", data: Data(chapter("The Fox", 60).utf8))
        try zip.add("OEBPS/two.xhtml", data: Data(chapter("The Crow", 5).utf8))
        let epub = dir.appendingPathComponent("tales.epub")
        try zip.finish().write(to: epub)

        let out = try await runTool("epub-to-pdf", [epub], into: dir)
        let doc = try XCTUnwrap(PDFDocument(url: try saved(out[0])))
        XCTAssertGreaterThanOrEqual(doc.pageCount, 3, "a long chapter over two pages, then the next chapter on a new page")
        let text = doc.string ?? ""
        XCTAssertTrue(text.contains("The Fox paragraph 60"), text)
        XCTAssertTrue(text.contains("The Crow paragraph 5"), text)
        XCTAssertEqual(doc.outlineRoot?.numberOfChildren, 2)
        XCTAssertEqual(doc.outlineRoot?.child(at: 1)?.label, "The Crow")
        XCTAssertEqual(doc.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String, "Small Tales")
    }

    // MARK: Offline rendering

    @MainActor
    func testWebLoadsAreBlocked() async throws {
        let renderer = WebPageRenderer(width: 400, javaScript: false)
        let blocked = await renderer.blockWebLoads()
        XCTAssertTrue(blocked, "WebKit took the offline rules")
    }

    // MARK: Convert Pages, Numbers & Keynote

    func testIWorkToolSkipsOtherFiles() async throws {
        let text = try write("hello", "note.txt")
        let out = try await runTool("convert-iwork", [text], into: dir)
        XCTAssertTrue(out[0].isSkipped, "\(out[0])")
    }
}
