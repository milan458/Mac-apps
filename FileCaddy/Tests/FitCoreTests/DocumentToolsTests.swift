import Foundation
import XCTest
@testable import FitCore

// The plain-Foundation parts of the document tools: ZIP packages, Markdown both ways, Word
// files read from their XML, EPUB reading order, page breaks, iWork scripts and PDF text layout.

final class PackageZipTests: XCTestCase {
    func testChecksumMatchesZlib() {
        XCTAssertEqual(PackageCRC32.checksum(Data("123456789".utf8)), 0xCBF4_3926)
        XCTAssertEqual(PackageCRC32.checksum(Data()), 0)
    }

    func testWritesAndReadsBack() throws {
        var writer = PackageZipWriter()
        let big = Data(String(repeating: "<w:p>Some repeated XML text.</w:p>", count: 200).utf8)
        try writer.add("mimetype", data: Data("application/epub+zip".utf8), compress: false)
        try writer.add("word/document.xml", data: big)
        try writer.add("word/média/ünïcode.txt", data: Data("ok".utf8), compress: false)
        try writer.add("empty/", data: Data(), compress: false)
        XCTAssertThrowsError(try writer.add("mimetype", data: Data()))
        let zip = try PackageZipReader(data: writer.finish())
        XCTAssertEqual(zip.entries.map(\.name), ["mimetype", "word/document.xml", "word/média/ünïcode.txt", "empty/"])
        XCTAssertEqual(zip.entries[0].method, PackageZipEntry.stored)
        XCTAssertEqual(try zip.data(named: "mimetype"), Data("application/epub+zip".utf8))
        XCTAssertEqual(try zip.data(named: "word/document.xml"), big)
        XCTAssertEqual(try zip.data(named: "word/média/ünïcode.txt"), Data("ok".utf8))
        XCTAssertTrue(zip.entries[3].isDirectory)
        XCTAssertNil(try zip.data(named: "missing.xml"))
        if PackageDeflate.isAvailable {
            XCTAssertEqual(zip.entries[1].method, PackageZipEntry.deflated)
            XCTAssertLessThan(zip.entries[1].compressedSize, big.count / 5)
        }

        // Copying entries unchanged gives the same bytes back.
        var copy = PackageZipWriter()
        for e in zip.entries { try copy.copy(e, from: zip) }
        let again = try PackageZipReader(data: copy.finish())
        for e in zip.entries { XCTAssertEqual(try again.data(for: again.entry(named: e.name)!), try zip.data(for: e)) }
    }

    /// Made by Python's zipfile: one stored, one deflated, one with a UTF-8 name.
    func testReadsZipsMadeElsewhere() throws {
        let b64 = "UEsDBBQAAAAAAAAAIQBvYassFAAAABQAAAAIAAAAbWltZXR5cGVhcHBsaWNhdGlvbi9lcHViK3ppcFBLAwQUAAAACAAAACEA017L5xgAAABUAQAADgAAAGRvY3MvaGVsbG8udHh080jNycnXUShITM5OTE8tVlTwGBWgVAAAUEsDBBQAAAgAAAAAIQA+jQQOAgAAAAIAAAAOAAAAZG9jcy9jYWbDqS50eHTDqVBLAQIUAxQAAAAAAAAAIQBvYassFAAAABQAAAAIAAAAAAAAAAAAAACAAQAAAABtaW1ldHlwZVBLAQIUAxQAAAAIAAAAIQDTXsvnGAAAAFQBAAAOAAAAAAAAAAAAAACAAToAAABkb2NzL2hlbGxvLnR4dFBLAQIUAxQAAAgAAAAAIQA+jQQOAgAAAAIAAAAOAAAAAAAAAAAAAACAAX4AAABkb2NzL2NhZsOpLnR4dFBLBQYAAAAAAwADAK4AAACsAAAAAAA="
        let zip = try PackageZipReader(data: try XCTUnwrap(Data(base64Encoded: b64)))
        XCTAssertEqual(zip.entries.map(\.name), ["mimetype", "docs/hello.txt", "docs/café.txt"])
        XCTAssertEqual(try zip.data(named: "mimetype"), Data("application/epub+zip".utf8))
        XCTAssertEqual(try zip.data(named: "docs/café.txt"), Data("é".utf8))
        if PackageDeflate.isAvailable {
            XCTAssertEqual(try zip.data(named: "docs/hello.txt"), Data(String(repeating: "Hello, packages! ", count: 20).utf8))
        }
    }

    func testRefusesNonZipAndDamage() throws {
        XCTAssertThrowsError(try PackageZipReader(data: Data("not a zip at all, just some text".utf8))) {
            XCTAssertEqual($0 as? PackageZipError, .notAZip)
        }
        var writer = PackageZipWriter()
        try writer.add("a.txt", data: Data("hello world".utf8), compress: false)
        var data = writer.finish()
        data[30 + 5] ^= 0xFF // a byte of a.txt's contents
        let zip = try PackageZipReader(data: data)
        XCTAssertThrowsError(try zip.data(named: "a.txt"))
        XCTAssertTrue(PackageZipError.notAZip.failure(for: "x.docx").message.contains("x.docx"))
    }
}

final class OfficePackageTests: XCTestCase {
    func testResolvesRelationshipTargets() {
        XCTAssertEqual(OfficePackage.resolve(target: "../media/image1.png", relationshipsPath: "ppt/slides/_rels/slide1.xml.rels"), "ppt/media/image1.png")
        XCTAssertEqual(OfficePackage.resolve(target: "media/image%201.png", relationshipsPath: "word/_rels/document.xml.rels"), "word/media/image 1.png")
        XCTAssertEqual(OfficePackage.resolve(target: "/xl/media/a.jpeg", relationshipsPath: "xl/drawings/_rels/drawing1.xml.rels"), "xl/media/a.jpeg")
        XCTAssertEqual(OfficePackage.resolve(target: "word/document.xml", relationshipsPath: "_rels/.rels"), "word/document.xml")
        XCTAssertNil(OfficePackage.resolve(target: "https://example.com/a.png", relationshipsPath: "word/_rels/document.xml.rels"))
    }

    func testPointsAtRenamedPictures() {
        let rels = """
        <?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
        <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="../media/image1.png"/>\
        <Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="../media/image2.png"/>\
        <Relationship Id="rId4" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink" Target="https://example.com/image1.png" TargetMode="External"/>\
        </Relationships>
        """
        let out = OfficePackage.rewriteRelationships(rels, path: "ppt/slides/_rels/slide1.xml.rels",
                                                     renames: ["ppt/media/image1.png": "ppt/media/image1.jpeg"])
        XCTAssertTrue(out.contains("Target=\"../media/image1.jpeg\""))
        XCTAssertTrue(out.contains("Target=\"../media/image2.png\""))
        XCTAssertTrue(out.contains("Target=\"https://example.com/image1.png\""))
        XCTAssertNotNil(PackageXML.parse(out))

        let types = """
        <?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">\
        <Default Extension="png" ContentType="image/png"/><Default Extension="xml" ContentType="application/xml"/>\
        <Override PartName="/ppt/media/image1.png" ContentType="image/png"/></Types>
        """
        let fixed = OfficePackage.rewriteContentTypes(types, renames: ["ppt/media/image1.png": "ppt/media/image1.jpeg"])
        XCTAssertTrue(fixed.contains("<Default Extension=\"jpeg\" ContentType=\"image/jpeg\"/>"))
        XCTAssertTrue(fixed.contains("<Override PartName=\"/ppt/media/image1.jpeg\" ContentType=\"image/jpeg\"/>"))
        XCTAssertNotNil(PackageXML.parse(fixed))
    }

    func testFindsPictures() {
        XCTAssertTrue(OfficePackage.isPicture("ppt/media/image3.png", kind: .officeOpenXML))
        XCTAssertTrue(OfficePackage.isPicture("word/media/image1.JPEG", kind: .officeOpenXML))
        XCTAssertFalse(OfficePackage.isPicture("ppt/media/image4.emf", kind: .officeOpenXML))
        XCTAssertFalse(OfficePackage.isPicture("docProps/thumbnail.jpeg", kind: .officeOpenXML))
        XCTAssertTrue(OfficePackage.isPicture("Pictures/1000000.png", kind: .openDocument))
    }
}

final class MarkdownHTMLTests: XCTestCase {
    private func html(_ md: String) -> String { MarkdownHTML().html(md) }

    func testHeadingsAndInlineStyles() {
        let out = html("# Title\n\nHello **bold**, *it*, ~~old~~, `a < b` and ***both***.")
        XCTAssertTrue(out.contains("<h1 id=\"title\">Title</h1>"), out)
        XCTAssertTrue(out.contains("<strong>bold</strong>"), out)
        XCTAssertTrue(out.contains("<em>it</em>"), out)
        XCTAssertTrue(out.contains("<del>old</del>"), out)
        XCTAssertTrue(out.contains("<code>a &lt; b</code>"), out)
        XCTAssertTrue(out.contains("<em><strong>both</strong></em>"), out)
        XCTAssertTrue(html("Title\n=====").contains("<h1 id=\"title\">Title</h1>"))
        XCTAssertTrue(html("Sub\n---").contains("<h2 id=\"sub\">Sub</h2>"))
        XCTAssertEqual(html("snake_case_word and 2 * 3 * 4"), "<p>snake_case_word and 2 * 3 * 4</p>")
    }

    func testListsAndTasks() {
        let out = html("- a\n- b\n  - c\n\n1. one\n2. two")
        XCTAssertTrue(out.hasPrefix("<ul>\n<li>a</li>\n<li>b\n<ul>\n<li>c</li>\n</ul></li>\n</ul>"), out)
        XCTAssertTrue(out.contains("<ol>\n<li>one</li>\n<li>two</li>\n</ol>"), out)
        XCTAssertTrue(html("3. three\n4. four").hasPrefix("<ol start=\"3\">"))
        let tasks = html("- [x] done\n- [ ] todo")
        XCTAssertTrue(tasks.contains("<ul class=\"tasks\">"), tasks)
        XCTAssertTrue(tasks.contains("<input type=\"checkbox\" disabled checked> done"), tasks)
        XCTAssertTrue(tasks.contains("<input type=\"checkbox\" disabled> todo"), tasks)
        // Loose lists keep their paragraphs.
        XCTAssertTrue(html("- a\n\n- b").contains("<li><p>a</p></li>"))
    }

    func testCodeQuotesTablesAndRules() {
        XCTAssertEqual(html("```swift\nlet x = 1 < 2\n```"), "<pre><code class=\"language-swift\">let x = 1 &lt; 2\n</code></pre>")
        XCTAssertEqual(html("    indented\n    code"), "<pre><code>indented\ncode\n</code></pre>")
        XCTAssertEqual(html("> quoted\ntext"), "<blockquote>\n<p>quoted\ntext</p>\n</blockquote>")
        let table = html("| Name | Score |\n|:-----|:-----:|\n| Ann | 10 |\n| Bo |")
        XCTAssertTrue(table.contains("<th style=\"text-align: left\">Name</th><th style=\"text-align: center\">Score</th>"), table)
        XCTAssertTrue(table.contains("<tr><td style=\"text-align: left\">Ann</td><td style=\"text-align: center\">10</td></tr>"), table)
        XCTAssertTrue(table.contains("<tr><td style=\"text-align: left\">Bo</td><td style=\"text-align: center\"></td></tr>"), table)
        XCTAssertTrue(html("a\n\n***\n\nb").contains("<hr>"))
    }

    func testLinksImagesAndEscaping() {
        XCTAssertEqual(html("[site](https://example.com \"T\")"), "<p><a href=\"https://example.com\" title=\"T\">site</a></p>")
        XCTAssertEqual(html("[x][r]\n\n[r]: https://e.com/a"), "<p><a href=\"https://e.com/a\">x</a></p>")
        XCTAssertEqual(html("see https://example.com/a."), "<p>see <a href=\"https://example.com/a\">https://example.com/a</a>.</p>")
        XCTAssertEqual(html("<https://e.com>"), "<p><a href=\"https://e.com\">https://e.com</a></p>")
        XCTAssertEqual(html("a < b & c"), "<p>a &lt; b &amp; c</p>")
        XCTAssertEqual(html("a  \nb"), "<p>a<br>\nb</p>")
        XCTAssertEqual(html("\\*not em\\*"), "<p>*not em*</p>")
        XCTAssertEqual(html("[bad](javascript:alert(1))"), "<p><a href=\"#\">bad</a></p>")
        let pic = MarkdownHTML(imageSource: { $0 == "cat.png" ? "data:image/png;base64,AA" : nil }).html("![A cat](cat.png) ![dog](dog.png)")
        XCTAssertEqual(pic, "<p><img src=\"data:image/png;base64,AA\" alt=\"A cat\"> <img src=\"dog.png\" alt=\"dog\"></p>")
    }

    func testTitles() {
        XCTAssertEqual(MarkdownHTML.title(of: "---\ntitle: \"My Notes\"\ntags: [a]\n---\n# Heading"), "My Notes")
        XCTAssertEqual(MarkdownHTML.title(of: "Intro text\n\n## Real *Title*"), "Real Title")
        XCTAssertEqual(MarkdownHTML.title(of: "Setext\n======\n"), "Setext")
        XCTAssertNil(MarkdownHTML.title(of: "```\n# not a heading\n```"))
        // Front matter isn't shown.
        XCTAssertFalse(MarkdownHTML().html("---\ntitle: x\n---\nBody").contains("title"))
        XCTAssertTrue(MarkdownHTML.document(body: "<p>x</p>", title: "A & B").contains("<title>A &amp; B</title>"))
    }
}

final class MarkdownWriterTests: XCTestCase {
    func testWritesBlocks() {
        let md = MarkdownWriter.markdown([
            .heading(1, [MarkdownRun("Title")]),
            .paragraph([MarkdownRun("Hello "), MarkdownRun("bold", bold: true), MarkdownRun(" and "), MarkdownRun("link", link: "https://e.com")]),
            .listItem(ordered: false, depth: 0, number: nil, [MarkdownRun("a")]),
            .listItem(ordered: false, depth: 1, number: nil, [MarkdownRun("b")]),
            .listItem(ordered: true, depth: 0, number: nil, [MarkdownRun("one")]),
            .listItem(ordered: true, depth: 0, number: nil, [MarkdownRun("two")]),
            .table([[[MarkdownRun("A")], [MarkdownRun("B")]], [[MarkdownRun("1")], [MarkdownRun("2|3")]]]),
            .code("x = 1", language: nil),
            .quote([MarkdownRun("Wise words")]),
        ])
        XCTAssertEqual(md, "# Title\n\nHello **bold** and [link](https://e.com)\n\n- a\n    - b\n\n1. one\n2. two\n\n"
            + "| A | B |\n| --- | --- |\n| 1 | 2\\|3 |\n\n```\nx = 1\n```\n\n> Wise words\n")
    }

    func testInlineEdgesAndEscapes() {
        XCTAssertEqual(MarkdownWriter.inline([MarkdownRun("bold ", bold: true), MarkdownRun("text")]), "**bold** text")
        XCTAssertEqual(MarkdownWriter.inline([MarkdownRun("a*b", italic: true)]), "*a\\*b*")
        XCTAssertEqual(MarkdownWriter.inline([MarkdownRun("x `y`", code: true)]), "`` x `y` ``")
        XCTAssertEqual(MarkdownWriter.inline([MarkdownRun("line"), MarkdownRun("\n"), MarkdownRun("next")]), "line  \nnext")
        XCTAssertEqual(MarkdownWriter.markdown([.paragraph([MarkdownRun("# not a heading")])]), "\\# not a heading\n")
    }
}

final class DOCXMarkdownTests: XCTestCase {
    static let w = "xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\""

    /// A small Word file written by hand: the parts Word itself would write for these blocks.
    static func docx() throws -> PackageZipReader {
        func p(_ style: String?, _ runs: String, num: (id: Int, level: Int)? = nil) -> String {
            var ppr = ""
            if let style { ppr += "<w:pStyle w:val=\"\(style)\"/>" }
            if let num { ppr += "<w:numPr><w:ilvl w:val=\"\(num.level)\"/><w:numId w:val=\"\(num.id)\"/></w:numPr>" }
            return "<w:p>" + (ppr.isEmpty ? "" : "<w:pPr>\(ppr)</w:pPr>") + runs + "</w:p>"
        }
        func r(_ text: String, _ rpr: String = "") -> String {
            "<w:r>" + (rpr.isEmpty ? "" : "<w:rPr>\(rpr)</w:rPr>") + "<w:t xml:space=\"preserve\">\(text)</w:t></w:r>"
        }
        let body = [
            p("Title", r("Quarterly Report")),
            p("Heading2", r("Summary")),
            p(nil, r("Sales were ") + r("strong", "<w:b/>") + r(" and ") + r("not bold", "<w:b w:val=\"0\"/>") + r(", see ")
                + "<w:hyperlink r:id=\"rId9\">" + r("the site") + "</w:hyperlink>" + r(".")),
            p("ListParagraph", r("First point"), num: (1, 0)),
            p("ListParagraph", r("Inner point"), num: (1, 1)),
            p("ListParagraph", r("Step one"), num: (2, 0)),
            p("ListParagraph", r("Step two"), num: (2, 0)),
            p("Quote", r("Less is more.")),
            p("HTMLPreformatted", r("let x = 1")),
            p("HTMLPreformatted", r("print(x)")),
            p(nil, r("old", "<w:strike/>") + "<w:r><w:drawing><a:blip xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" r:embed=\"rId5\"/></w:drawing></w:r>"),
            "<w:tbl><w:tr><w:tc>\(p(nil, r("Name")))</w:tc><w:tc>\(p(nil, r("Age")))</w:tc></w:tr>"
                + "<w:tr><w:tc>\(p(nil, r("Ann")))</w:tc><w:tc>\(p(nil, r("41")))</w:tc></w:tr></w:tbl>",
            p(nil, "<w:del><w:r><w:delText>gone</w:delText></w:r></w:del>" + r("Kept")),
        ].joined()
        let document = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><w:document \(w)><w:body>\(body)<w:sectPr/></w:body></w:document>"
        let styles = """
        <?xml version="1.0"?><w:styles \(w)>\
        <w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/></w:style>\
        <w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/><w:basedOn w:val="Normal"/></w:style>\
        <w:style w:type="paragraph" w:styleId="Normal"><w:name w:val="Normal"/></w:style>\
        <w:style w:type="paragraph" w:styleId="ListParagraph"><w:name w:val="List Paragraph"/></w:style>\
        <w:style w:type="paragraph" w:styleId="Quote"><w:name w:val="Quote"/></w:style>\
        <w:style w:type="paragraph" w:styleId="HTMLPreformatted"><w:name w:val="HTML Preformatted"/></w:style>\
        </w:styles>
        """
        let numbering = """
        <?xml version="1.0"?><w:numbering \(w)>\
        <w:abstractNum w:abstractNumId="0"><w:lvl w:ilvl="0"><w:numFmt w:val="bullet"/></w:lvl><w:lvl w:ilvl="1"><w:numFmt w:val="bullet"/></w:lvl></w:abstractNum>\
        <w:abstractNum w:abstractNumId="1"><w:lvl w:ilvl="0"><w:numFmt w:val="decimal"/></w:lvl></w:abstractNum>\
        <w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num><w:num w:numId="2"><w:abstractNumId w:val="1"/></w:num>\
        </w:numbering>
        """
        let rels = """
        <?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
        <Relationship Id="rId9" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink" Target="https://example.com" TargetMode="External"/>\
        </Relationships>
        """
        let root = """
        <?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>\
        </Relationships>
        """
        var zip = PackageZipWriter()
        try zip.add("[Content_Types].xml", data: Data("<Types/>".utf8), compress: false)
        try zip.add("_rels/.rels", data: Data(root.utf8), compress: false)
        try zip.add("word/document.xml", data: Data(document.utf8), compress: false)
        try zip.add("word/_rels/document.xml.rels", data: Data(rels.utf8), compress: false)
        try zip.add("word/styles.xml", data: Data(styles.utf8), compress: false)
        try zip.add("word/numbering.xml", data: Data(numbering.utf8), compress: false)
        return try PackageZipReader(data: zip.finish())
    }

    func testReadsWordStructure() throws {
        let result = try DOCXMarkdown.read(Self.docx())
        let md = MarkdownWriter.markdown(result.blocks)
        let expected = """
        # Quarterly Report

        ## Summary

        Sales were **strong** and not bold, see [the site](https://example.com).

        - First point
            - Inner point

        1. Step one
        2. Step two

        > Less is more.

        ```
        let x = 1
        print(x)
        ```

        ~~old~~

        | Name | Age |
        | --- | --- |
        | Ann | 41 |

        Kept

        """
        XCTAssertEqual(md, expected)
        XCTAssertEqual(result.pictures, 1)
    }
}

final class EPUBBookTests: XCTestCase {
    static func epub(encryption: String? = nil) throws -> PackageZipReader {
        let container = """
        <?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">\
        <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>
        """
        let opf = """
        <?xml version="1.0" encoding="utf-8"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0">\
        <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>My Book</dc:title><dc:creator>A. Writer</dc:creator></metadata>\
        <manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>\
        <item id="c1" href="Text/ch%201.xhtml" media-type="application/xhtml+xml"/>\
        <item id="c2" href="Text/ch2.xhtml" media-type="application/xhtml+xml"/>\
        <item id="notes" href="Text/notes.xhtml" media-type="application/xhtml+xml"/>\
        <item id="css" href="style.css" media-type="text/css"/></manifest>\
        <spine><itemref idref="c1"/><itemref idref="notes" linear="no"/><itemref idref="c2"/></spine></package>
        """
        let nav = """
        <?xml version="1.0"?><html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>\
        <nav epub:type="toc"><ol><li><a href="Text/ch%201.xhtml">Chapter One</a></li><li><a href="Text/ch2.xhtml#start">Chapter <b>Two</b></a></li></ol></nav>\
        <nav epub:type="landmarks"><ol><li><a href="Text/ch2.xhtml">Wrong name</a></li></ol></nav></body></html>
        """
        var zip = PackageZipWriter()
        try zip.add("mimetype", data: Data("application/epub+zip".utf8), compress: false)
        try zip.add("META-INF/container.xml", data: Data(container.utf8), compress: false)
        if let encryption { try zip.add("META-INF/encryption.xml", data: Data(encryption.utf8), compress: false) }
        try zip.add("OEBPS/content.opf", data: Data(opf.utf8), compress: false)
        try zip.add("OEBPS/nav.xhtml", data: Data(nav.utf8), compress: false)
        return try PackageZipReader(data: zip.finish())
    }

    func testReadsSpineAndChapterNames() throws {
        let book = try EPUBBook.read(Self.epub())
        XCTAssertEqual(book.title, "My Book")
        XCTAssertEqual(book.author, "A. Writer")
        XCTAssertEqual(book.chapters.map(\.path), ["OEBPS/Text/ch 1.xhtml", "OEBPS/Text/ch2.xhtml"])
        XCTAssertEqual(book.chapters.map(\.title), ["Chapter One", "Chapter Two"])
        XCTAssertFalse(book.isFixedLayout)
    }

    func testRefusesDRM() throws {
        let enc = """
        <encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container" xmlns:enc="http://www.w3.org/2001/04/xmlenc#">\
        <enc:EncryptedData><enc:EncryptionMethod Algorithm="http://www.w3.org/2001/04/xmlenc#aes128-cbc"/></enc:EncryptedData></encryption>
        """
        XCTAssertThrowsError(try EPUBBook.read(Self.epub(encryption: enc))) {
            XCTAssertTrue(($0 as? ToolFailure)?.message.contains("DRM") == true)
        }
        let fonts = enc.replacingOccurrences(of: "http://www.w3.org/2001/04/xmlenc#aes128-cbc", with: "http://www.idpf.org/2008/embedding")
        XCTAssertNoThrow(try EPUBBook.read(Self.epub(encryption: fonts)))
    }
}

final class PageBreaksTests: XCTestCase {
    func testCutsBetweenLines() {
        let lines = (0..<120).map { PageBreaks.Span(top: 5 + Double($0) * 20, bottom: 21 + Double($0) * 20) }
        XCTAssertEqual(PageBreaks.cuts(height: 2500, pageHeight: 1000, keep: lines), [0, 985, 1985, 2500])
    }

    func testKeepsPicturesWholeButNotAtAnyCost() {
        XCTAssertEqual(PageBreaks.cuts(height: 2500, pageHeight: 1000, keep: [PageBreaks.Span(top: 900, bottom: 1200)]), [0, 900, 1900, 2500])
        // Moving the cut up to 100 would leave the page nearly empty: cut through instead.
        XCTAssertEqual(PageBreaks.cuts(height: 2500, pageHeight: 1000, keep: [PageBreaks.Span(top: 100, bottom: 1100)]), [0, 1000, 2000, 2500])
        // Taller than a page: split anyway.
        XCTAssertEqual(PageBreaks.cuts(height: 1800, pageHeight: 1000, keep: [PageBreaks.Span(top: 200, bottom: 1700)]), [0, 1000, 1800])
        XCTAssertEqual(PageBreaks.cuts(height: 600, pageHeight: 1000, keep: []), [0, 600])
    }
}

final class IWorkExportTests: XCTestCase {
    func testScriptsForEachApp() {
        XCTAssertEqual(IWorkExport.App(fileExtension: "KEY"), .keynote)
        XCTAssertNil(IWorkExport.App(fileExtension: "docx"))
        XCTAssertEqual(IWorkExport.target(for: .numbers, format: "office")?.ext, "xlsx")
        XCTAssertEqual(IWorkExport.target(for: .keynote, format: "office")?.format, "Microsoft PowerPoint")
        XCTAssertEqual(IWorkExport.target(for: .pages, format: "pdf")?.ext, "pdf")
        XCTAssertNil(IWorkExport.target(for: .pages, format: "rtf"))

        let script = IWorkExport.script(app: .pages, exportFormat: "Microsoft Word")
        XCTAssertTrue(script.hasPrefix("on run argv"))
        XCTAssertTrue(script.contains("tell application id \"com.apple.iWork.Pages\""))
        XCTAssertTrue(script.contains("export theDoc to outFile as Microsoft Word"))
        XCTAssertTrue(script.contains("set inFile to POSIX file (item 1 of argv)"))
        XCTAssertTrue(script.contains("if not wasOpen then close theDoc saving no"))
        XCTAssertTrue(script.contains("with timeout of 600 seconds"))
        XCTAssertFalse(script.contains("/Users/"))
    }

    func testExplainsErrors() {
        let denied = IWorkExport.failure(from: "execution error: Not authorized to send Apple events to Keynote. (-1743)", app: .keynote, file: "Deck.key")
        XCTAssertTrue(denied.message.contains("isn't allowed to control Keynote"))
        XCTAssertTrue(denied.suggestion?.contains("Automation") == true)
        let other = IWorkExport.failure(from: "execution error: Pages got an error: The document can’t be exported. (-1708)", app: .pages, file: "a.pages")
        XCTAssertTrue(other.message.contains("Pages got an error: The document can’t be exported."), other.message)
        XCTAssertEqual(IWorkExport.errorCode(in: "boom (-600)"), -600)
    }
}

final class PDFTextLayoutTests: XCTestCase {
    private func line(_ text: String, page: Int = 0, top: Double, size: Double = 11, x: Double = 72) -> PDFTextLine {
        PDFTextLine(runs: [MarkdownRun(text)], page: page, x: x, top: top, bottom: top + size, pageHeight: 792, fontSize: size)
    }

    func testRebuildsParagraphsHeadingsAndLists() {
        let lines = [
            line("Introduction", top: 60, size: 20),
            line("This is the first line of a paragraph that", top: 92),
            line("continues here.", top: 105),
            line("Second para-", top: 130),
            line("graph text.", top: 143),
            line("• Item one", top: 170),
            line("• Item two.", top: 185),
            line("1", top: 760),
            line("Next page carries on", page: 1, top: 92),
        ]
        let md = MarkdownWriter.markdown(PDFTextLayout.blocks(lines))
        XCTAssertEqual(md, "# Introduction\n\nThis is the first line of a paragraph that continues here.\n\nSecond paragraph text.\n\n"
            + "- Item one\n- Item two.\n\nNext page carries on\n")
    }

    func testDropsRunningHeaders() {
        var lines: [PDFTextLine] = []
        for p in 0..<4 {
            lines.append(line("Company Confidential", page: p, top: 20))
            lines.append(line("Body text on page \(p + 1).", page: p, top: 300))
            lines.append(line("Page \(p + 1) of 4", page: p, top: 760))
        }
        let text = MarkdownWriter.markdown(PDFTextLayout.blocks(lines))
        XCTAssertFalse(text.contains("Confidential"), text)
        XCTAssertFalse(text.contains("of 4"), text)
        XCTAssertTrue(text.contains("Body text on page 3."), text)
    }
}
