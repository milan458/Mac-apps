import Foundation
import XCTest
@testable import FitCore

/// Merge Word Documents on .docx packages made here: bodies, pictures, links, headers, styles,
/// lists and footnotes, and every relationship still pointing at a real part.
final class WordMergeTests: XCTestCase {
    static let w = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
    static let r = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    static let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships/"
    static let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3])

    struct Doc {
        var paragraphs: [String]
        var styles: [(id: String, name: String)]
        var picture: Data?
        var headerPicture: Data?
        var footnote: String?
        var comment = false
        var landscape = false
        var extraNamespace = false
    }

    static func docx(_ d: Doc) throws -> Data {
        var z = PackageZipWriter()
        var types = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">"
        types += "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/>"
        if d.picture != nil || d.headerPicture != nil { types += "<Default Extension=\"png\" ContentType=\"image/png\"/>" }
        types += "<Override PartName=\"/word/document.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml\"/>"
        types += "<Override PartName=\"/word/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml\"/>"
        types += "<Override PartName=\"/word/numbering.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml\"/>"
        if d.headerPicture != nil { types += "<Override PartName=\"/word/header1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml\"/>" }
        if d.footnote != nil { types += "<Override PartName=\"/word/footnotes.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.footnotes+xml\"/>" }
        types += "</Types>"
        try z.add("[Content_Types].xml", data: Data(types.utf8))
        try z.add("_rels/.rels", data: Data("<?xml version=\"1.0\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"\(rel)officeDocument\" Target=\"word/document.xml\"/></Relationships>".utf8))

        var rels = "<?xml version=\"1.0\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
        rels += "<Relationship Id=\"rId1\" Type=\"\(rel)styles\" Target=\"styles.xml\"/>"
        rels += "<Relationship Id=\"rId2\" Type=\"\(rel)numbering\" Target=\"numbering.xml\"/>"
        rels += "<Relationship Id=\"rId6\" Type=\"\(rel)hyperlink\" Target=\"https://example.com/\" TargetMode=\"External\"/>"
        var body = ""
        for (i, text) in d.paragraphs.enumerated() {
            if i == 0 {
                body += "<w:p><w:pPr><w:pStyle w:val=\"\(d.styles[0].id)\"/><w:numPr><w:ilvl w:val=\"0\"/><w:numId w:val=\"1\"/></w:numPr></w:pPr><w:bookmarkStart w:id=\"0\" w:name=\"top\"/><w:r><w:t>\(text)</w:t></w:r><w:bookmarkEnd w:id=\"0\"/></w:p>"
            } else if i == 1 {
                body += "<w:p><w:hyperlink r:id=\"rId6\"><w:r><w:t>\(text)</w:t></w:r></w:hyperlink>"
                if d.footnote != nil { body += "<w:r><w:footnoteReference w:id=\"1\"/></w:r>" }
                if d.comment { body += "<w:commentRangeStart w:id=\"0\"/><w:r><w:commentReference w:id=\"0\"/></w:r><w:commentRangeEnd w:id=\"0\"/>" }
                body += "</w:p>"
            } else {
                body += "<w:p><w:r><w:t xml:space=\"preserve\">\(text)</w:t></w:r></w:p>"
            }
        }
        if let picture = d.picture {
            rels += "<Relationship Id=\"rId5\" Type=\"\(rel)image\" Target=\"media/image1.png\"/>"
            try z.add("word/media/image1.png", data: picture, compress: false)
            body += "<w:p><w:r><w:drawing><wp:inline><wp:docPr id=\"1\" name=\"Picture 1\"/><a:graphic xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\"><a:graphicData><pic:pic xmlns:pic=\"http://schemas.openxmlformats.org/drawingml/2006/picture\"><pic:blipFill><a:blip r:embed=\"rId5\"/></pic:blipFill></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>"
        }
        var section = "<w:sectPr>"
        if let headerPicture = d.headerPicture {
            rels += "<Relationship Id=\"rId7\" Type=\"\(rel)header\" Target=\"header1.xml\"/>"
            try z.add("word/header1.xml", data: Data("<?xml version=\"1.0\"?><w:hdr xmlns:w=\"\(w)\" xmlns:r=\"\(r)\"><w:p><w:r><w:drawing><a:blip xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" r:embed=\"rId1\"/></w:drawing></w:r></w:p></w:hdr>".utf8))
            try z.add("word/_rels/header1.xml.rels", data: Data("<?xml version=\"1.0\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"\(rel)image\" Target=\"media/image2.png\"/></Relationships>".utf8))
            try z.add("word/media/image2.png", data: headerPicture, compress: false)
            section += "<w:headerReference w:type=\"default\" r:id=\"rId7\"/>"
        }
        section += d.landscape ? "<w:pgSz w:w=\"16838\" w:h=\"11906\" w:orient=\"landscape\"/>" : "<w:pgSz w:w=\"11906\" w:h=\"16838\"/>"
        section += "<w:pgMar w:top=\"1440\" w:right=\"1440\" w:bottom=\"1440\" w:left=\"1440\"/></w:sectPr>"
        if let note = d.footnote {
            rels += "<Relationship Id=\"rId8\" Type=\"\(rel)footnotes\" Target=\"footnotes.xml\"/>"
            try z.add("word/footnotes.xml", data: Data("<?xml version=\"1.0\"?><w:footnotes xmlns:w=\"\(w)\"><w:footnote w:type=\"separator\" w:id=\"-1\"><w:p/></w:footnote><w:footnote w:type=\"continuationSeparator\" w:id=\"0\"><w:p/></w:footnote><w:footnote w:id=\"1\"><w:p><w:r><w:t>\(note)</w:t></w:r></w:p></w:footnote></w:footnotes>".utf8))
        }
        rels += "</Relationships>"
        let extra = d.extraNamespace ? " xmlns:w14=\"http://schemas.microsoft.com/office/word/2010/wordml\"" : ""
        let docXML = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><w:document xmlns:w=\"\(w)\" xmlns:r=\"\(r)\" xmlns:wp=\"http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing\"\(extra)><w:body>\(body)\(section)</w:body></w:document>"
        try z.add("word/document.xml", data: Data(docXML.utf8))
        try z.add("word/_rels/document.xml.rels", data: Data(rels.utf8))
        let styles = d.styles.map { "<w:style w:type=\"paragraph\" w:styleId=\"\($0.id)\"><w:name w:val=\"\($0.name)\"/><w:pPr><w:numPr><w:numId w:val=\"1\"/></w:numPr></w:pPr></w:style>" }.joined()
        try z.add("word/styles.xml", data: Data("<?xml version=\"1.0\"?><w:styles xmlns:w=\"\(w)\"><w:docDefaults/>\(styles)</w:styles>".utf8))
        try z.add("word/numbering.xml", data: Data("<?xml version=\"1.0\"?><w:numbering xmlns:w=\"\(w)\"><w:abstractNum w:abstractNumId=\"0\"><w:nsid w:val=\"1234ABCD\"/><w:lvl w:ilvl=\"0\"><w:numFmt w:val=\"bullet\"/></w:lvl></w:abstractNum><w:num w:numId=\"1\"><w:abstractNumId w:val=\"0\"/></w:num></w:numbering>".utf8))
        return z.finish()
    }

    static let first = Doc(paragraphs: ["Alpha one", "Alpha link", "Alpha three"], styles: [("Normal", "Normal"), ("Heading1", "heading 1")],
                           picture: png + Data([1]), headerPicture: png + Data([2]), footnote: "First note")
    static let second = Doc(paragraphs: ["Beta one", "Beta link"], styles: [("Normal", "Normal changed"), ("Quote", "Quote")],
                            picture: png + Data([3]), headerPicture: nil, footnote: "Second note", comment: true, landscape: true, extraNamespace: true)

    func merged(_ breakType: WordMerge.Break) throws -> (zip: PackageZipReader, result: WordMerge.Result) {
        let result = try WordMerge.merge([("a.docx", try Self.docx(Self.first)), ("b.docx", try Self.docx(Self.second))], breakType: breakType)
        return (try PackageZipReader(data: result.data), result)
    }

    func text(_ zip: PackageZipReader, _ name: String) throws -> String {
        String(decoding: try XCTUnwrap(zip.data(named: name), name), as: UTF8.self)
    }

    /// Every relationship in the package points at a part that exists, and every r: id used in a
    /// part is defined in its relationships.
    func assertRelationshipsResolve(_ zip: PackageZipReader, file: StaticString = #filePath, line: UInt = #line) throws {
        for entry in zip.entries where entry.name.hasSuffix(".rels") {
            let rels = WordMerge.parseRelationships(try XCTUnwrap(zip.data(named: entry.name)))
            for rel in rels where !rel.external {
                let target = try XCTUnwrap(OfficePackage.resolve(target: rel.target, relationshipsPath: entry.name))
                XCTAssertTrue(zip.contains(target), "\(entry.name): \(rel.id) → \(target) is missing", file: file, line: line)
            }
            // The part these relationships belong to.
            let part = entry.name.replacingOccurrences(of: "_rels/", with: "").replacingOccurrences(of: ".rels", with: "")
            guard part != "", zip.contains(part), part.hasSuffix(".xml") else { continue }
            let xml = try text(zip, part)
            let ids = Set(rels.map(\.id))
            for used in WordMerge.relationshipIDs(in: xml) {
                XCTAssertTrue(ids.contains(used), "\(part) uses \(used) but it isn't defined", file: file, line: line)
            }
        }
        // Every XML part is well-formed.
        for entry in zip.entries where entry.name.hasSuffix(".xml") || entry.name.hasSuffix(".rels") {
            XCTAssertNotNil(PackageXML.parse(try XCTUnwrap(zip.data(named: entry.name))), "\(entry.name) isn't valid XML", file: file, line: line)
        }
    }

    func testSectionMergeKeepsEverything() throws {
        let (zip, result) = try merged(.section)
        try assertRelationshipsResolve(zip)
        let doc = try text(zip, "word/document.xml")
        let root = try XCTUnwrap(PackageXML.parse(Data(doc.utf8)))
        let body = try XCTUnwrap(root.first("body"))
        let paragraphs = body.all("p")
        // 3 + a picture, the section break, 2 + a picture.
        XCTAssertEqual(paragraphs.count, 8)
        XCTAssertEqual(result.paragraphs, 8)
        XCTAssertEqual(paragraphs.map(\.text).filter { !$0.isEmpty }, ["Alpha one", "Alpha link", "Alpha three", "Beta one", "Beta link"])
        // The break ends the first document's section on a new page, portrait; the last section is the second's, landscape.
        let breakSection = try XCTUnwrap(paragraphs[4].first("pPr")?.first("sectPr"))
        XCTAssertEqual(breakSection.first("type")?.attribute("w:val"), "nextPage")
        XCTAssertNil(breakSection.first("pgSz")?.attribute("w:orient"))
        XCTAssertNotNil(breakSection.first("headerReference"), "the first document keeps its header")
        XCTAssertEqual(body.first("sectPr")?.first("pgSz")?.attribute("w:orient"), "landscape")
        XCTAssertTrue(doc.contains("xmlns:w14="), "namespaces the second document uses are declared")

        // Pictures: both documents' image1.png and the header's image2.png, all different.
        let media = zip.entries.filter { $0.name.hasPrefix("word/media/") }
        XCTAssertEqual(media.count, 3)
        XCTAssertEqual(Set(try media.map { try XCTUnwrap(zip.data(named: $0.name)) }).count, 3)
        XCTAssertEqual(result.pictures, 3)
        XCTAssertTrue(try text(zip, "[Content_Types].xml").contains("Extension=\"png\""))

        // Styles: the first document's Normal wins; Quote is added; its list points at the renumbered list.
        let styles = try text(zip, "word/styles.xml")
        XCTAssertEqual(styles.components(separatedBy: "w:styleId=\"Normal\"").count - 1, 1)
        XCTAssertTrue(styles.contains("w:val=\"Normal\"/>"))
        XCTAssertFalse(styles.contains("Normal changed"))
        let quote = try XCTUnwrap(WordMerge.blocks("style", in: styles).first { $0.contains("Quote") })
        XCTAssertTrue(quote.contains("<w:numId w:val=\"2\"/>"), quote)

        // Lists: two definitions now, and the second document's list paragraph uses the new one.
        let numbering = try text(zip, "word/numbering.xml")
        XCTAssertEqual(WordMerge.matches("<w:abstractNum\\b", in: numbering).count, 2)
        XCTAssertEqual(WordMerge.matches("<w:num\\b", in: numbering).count, 2)
        XCTAssertTrue(numbering.contains("<w:num w:numId=\"2\"><w:abstractNumId w:val=\"1\"/></w:num>"), numbering)
        XCTAssertTrue(paragraphs[5].first("pPr")?.first("numPr")?.first("numId")?.attribute("w:val") == "2")
        XCTAssertTrue(paragraphs[0].first("pPr")?.first("numPr")?.first("numId")?.attribute("w:val") == "1")

        // Footnotes: the second note is added with a new id, and its reference follows.
        let notes = try text(zip, "word/footnotes.xml")
        XCTAssertTrue(notes.contains("First note") && notes.contains("Second note"))
        XCTAssertTrue(notes.contains("<w:footnote w:id=\"2\"><w:p><w:r><w:t>Second note"), notes)
        XCTAssertTrue(paragraphs[6].descendants("footnoteReference").first?.attribute("w:id") == "2")

        // Comments were taken out, bookmarks and drawing ids made unique.
        XCTAssertFalse(doc.contains("commentReference"))
        XCTAssertTrue(result.notes.contains { $0.contains("Comments") })
        XCTAssertEqual(Set(body.descendants("bookmarkStart").compactMap { $0.attribute("w:id") }).count, 2)
        XCTAssertEqual(Set(body.descendants("docPr").compactMap { $0.attribute("id") }).count, 2)
        // The second document's link kept its address.
        let links = WordMerge.parseRelationships(try XCTUnwrap(zip.data(named: "word/_rels/document.xml.rels"))).filter(\.external)
        XCTAssertEqual(links.count, 2)
        XCTAssertTrue(links.allSatisfy { $0.target == "https://example.com/" })
    }

    func testPageBreakMergeUsesTheFirstLayout() throws {
        let (zip, result) = try merged(.page)
        try assertRelationshipsResolve(zip)
        let root = try XCTUnwrap(PackageXML.parse(try XCTUnwrap(zip.data(named: "word/document.xml"))))
        let body = try XCTUnwrap(root.first("body"))
        XCTAssertEqual(body.all("p").count, 8)
        XCTAssertEqual(body.descendants("br").first?.attribute("w:type"), "page")
        XCTAssertEqual(body.descendants("sectPr").count, 1)
        XCTAssertNil(body.first("sectPr")?.first("pgSz")?.attribute("w:orient"))
        XCTAssertTrue(result.notes.contains { $0.contains("first document") })
    }

    func testThreeDocumentsAndNoBreak() throws {
        let third = Doc(paragraphs: ["Gamma"], styles: [("Normal", "Normal")], picture: nil, headerPicture: nil, footnote: nil)
        let result = try WordMerge.merge([("a.docx", try Self.docx(Self.first)), ("b.docx", try Self.docx(Self.second)), ("c.docx", try Self.docx(third))],
                                         breakType: .none)
        let zip = try PackageZipReader(data: result.data)
        try assertRelationshipsResolve(zip)
        let body = try XCTUnwrap(PackageXML.parse(try XCTUnwrap(zip.data(named: "word/document.xml")))?.first("body"))
        XCTAssertEqual(body.all("p").map(\.text).filter { !$0.isEmpty }, ["Alpha one", "Alpha link", "Alpha three", "Beta one", "Beta link", "Gamma"])
        XCTAssertEqual(WordMerge.matches("<w:num\\b", in: try text(zip, "word/numbering.xml")).count, 3)
    }

    func testRefusesFilesThatArentWord() throws {
        XCTAssertThrowsError(try WordMerge.merge([("a.docx", try Self.docx(Self.first)), ("notes.txt", Data("hello".utf8))], breakType: .page)) {
            XCTAssertEqual($0 as? WordMerge.Failure, .notWord("notes.txt"))
        }
        var z = PackageZipWriter()
        try z.add("[Content_Types].xml", data: Data("<Types/>".utf8))
        try z.add("xl/workbook.xml", data: Data("<workbook/>".utf8))
        XCTAssertThrowsError(try WordMerge.merge([("a.docx", try Self.docx(Self.first)), ("book.xlsx", z.finish())], breakType: .page)) {
            XCTAssertEqual($0 as? WordMerge.Failure, .notWord("book.xlsx"))
        }
        XCTAssertTrue(WordMerge.Failure.notWord("x.doc").failure.message.contains("x.doc"))
    }

    func testRelativePaths() {
        XCTAssertEqual(WordMerge.relativePath(from: "word", to: "word/media/a.png"), "media/a.png")
        XCTAssertEqual(WordMerge.relativePath(from: "word/theme", to: "word/media/a.png"), "../media/a.png")
        XCTAssertEqual(WordMerge.relativePath(from: "", to: "word/a.xml"), "word/a.xml")
    }
}
