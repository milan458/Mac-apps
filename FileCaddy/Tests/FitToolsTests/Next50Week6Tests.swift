import AppKit
import CoreGraphics
import CoreText
import Foundation
import FitCore
@testable import FitTools
import ImageIO
import PDFKit
import SQLite3
import XCTest

/// Next 50, week 6: Make PDF Fillable, Blur Background, Translate Documents, Merge Word Documents,
/// Email to PDF, Open Winmail.dat and Open SQLite Database, run through the real job pipeline on
/// files made here.
final class Next50Week6Tests: XCTestCase {
    var dir: URL!
    var out: URL!

    override func setUp() async throws {
        dir = try Fixtures.folder()
        out = dir.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        TranslationHosting.translator = nil
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: Helpers

    /// A small .docx: paragraphs, optionally a picture, made with our own ZIP writer.
    func docx(_ name: String, paragraphs: [String], picture: Bool = false) throws -> URL {
        let w = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
        let r = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        var z = PackageZipWriter()
        try z.add("[Content_Types].xml", data: Data("""
        <?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">\
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>\
        <Default Extension="xml" ContentType="application/xml"/><Default Extension="png" ContentType="image/png"/>\
        <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>\
        <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/></Types>
        """.utf8))
        try z.add("_rels/.rels", data: Data("""
        <?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>
        """.utf8))
        var rels = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
        rels += "<Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/>"
        var body = paragraphs.map { "<w:p><w:r><w:t xml:space=\"preserve\">\($0)</w:t></w:r></w:p>" }.joined()
        if picture {
            let png = try pngData()
            try z.add("word/media/image1.png", data: png, compress: false)
            rels += "<Relationship Id=\"rId5\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/image\" Target=\"media/image1.png\"/>"
            body += """
            <w:p><w:r><w:drawing><wp:inline xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing"><wp:extent cx="914400" cy="914400"/>\
            <wp:docPr id="1" name="Picture 1"/><a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">\
            <a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">\
            <pic:nvPicPr><pic:cNvPr id="1" name="image1.png"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed="rId5"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>\
            <pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="914400" cy="914400"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic>\
            </a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>
            """
        }
        rels += "</Relationships>"
        let doc = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:document xmlns:w=\"\(w)\" xmlns:r=\"\(r)\"><w:body>\(body)<w:sectPr><w:pgSz w:w=\"11906\" w:h=\"16838\"/></w:sectPr></w:body></w:document>"
        try z.add("word/document.xml", data: Data(doc.utf8))
        try z.add("word/_rels/document.xml.rels", data: Data(rels.utf8))
        try z.add("word/styles.xml", data: Data("<?xml version=\"1.0\" encoding=\"UTF-8\"?><w:styles xmlns:w=\"\(w)\"><w:style w:type=\"paragraph\" w:default=\"1\" w:styleId=\"Normal\"><w:name w:val=\"Normal\"/></w:style></w:styles>".utf8))
        let url = dir.appendingPathComponent(name)
        try z.finish().write(to: url)
        return url
    }

    func pngData() throws -> Data {
        let data = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(data as CFMutableData, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, Fixtures.cgImage(width: 40, height: 30), nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return data as Data
    }

    func text(ofWord url: URL) throws -> String {
        try NSAttributedString(url: url, options: [.documentType: NSAttributedString.DocumentType.officeOpenXML], documentAttributes: nil).string
    }

    func pdfText(_ url: URL) throws -> String {
        let doc = try XCTUnwrap(PDFDocument(url: url))
        return (0..<doc.pageCount).compactMap { doc.page(at: $0)?.string }.joined(separator: "\n")
    }

    // MARK: Merge Word Documents

    func testMergeWordDocumentsInOrder() async throws {
        let a = try docx("a.docx", paragraphs: ["First document opening line.", "Its second line."], picture: true)
        let b = try docx("b.docx", paragraphs: ["Second document text."], picture: true)
        let c = try docx("c.docx", paragraphs: ["Third and last."])
        let outcomes = try await runTool("merge-word-documents", [a, b, c], into: out)
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["Merged.docx"])
        // macOS's own Word reader opens it, with all the text in order.
        let merged = try text(ofWord: report.saved[0])
        let first = try XCTUnwrap(merged.range(of: "First document opening line."))
        let second = try XCTUnwrap(merged.range(of: "Second document text."))
        let third = try XCTUnwrap(merged.range(of: "Third and last."))
        XCTAssertTrue(first.lowerBound < second.lowerBound && second.lowerBound < third.lowerBound)
        let zip = try PackageZipReader(url: report.saved[0])
        XCTAssertEqual(zip.entries.filter { $0.name.hasPrefix("word/media/") }.count, 2)
        XCTAssertTrue(report.notes.first?.contains("3 documents") == true, "\(report.notes)")
    }

    func testMergeWordDocumentsRefusesOtherFiles() async throws {
        let a = try docx("a.docx", paragraphs: ["One"])
        let old = dir.appendingPathComponent("old.doc")
        try Data("not really".utf8).write(to: old)
        let outcomes = try await runTool("merge-word-documents", [a, old], into: out)
        let failure = try XCTUnwrap(outcomes.first?.failure, "\(outcomes)")
        XCTAssertTrue(failure.message.contains("old.doc"))
        XCTAssertTrue(failure.suggestion?.contains("Convert Documents") == true)
    }

    // MARK: Open Winmail.dat

    func winmail(_ attachments: [(String, Data)], rtf: String?) -> Data {
        var data = Data()
        func put16(_ v: Int, _ d: inout Data) { d.append(UInt8(v & 0xFF)); d.append(UInt8((v >> 8) & 0xFF)) }
        func put32(_ v: Int, _ d: inout Data) { for s in [0, 8, 16, 24] { d.append(UInt8((v >> s) & 0xFF)) } }
        func attribute(_ level: UInt8, _ id: Int, _ value: Data) {
            data.append(level)
            put32(id, &data)
            put32(value.count, &data)
            data.append(value)
            put16(value.reduce(0) { ($0 + Int($1)) & 0xFFFF }, &data)
        }
        put32(0x223E_9F78, &data)
        put16(1, &data)
        attribute(1, 0x0001_8004, Data("Invoice\0".utf8))
        if let rtf {
            // Compressed RTF in its uncompressed ("MELA") form.
            var packed = Data()
            let raw = Data(rtf.utf8)
            put32(raw.count + 12, &packed)
            put32(raw.count, &packed)
            put32(0x414C_454D, &packed)
            put32(0, &packed)
            packed.append(raw)
            var props = Data()
            put32(1, &props)
            put16(0x0102, &props)
            put16(0x1009, &props)
            put32(1, &props)
            put32(packed.count, &props)
            props.append(packed)
            while props.count % 4 != 0 { props.append(0) }
            attribute(1, 0x0006_9003, props)
        }
        for (name, content) in attachments {
            attribute(2, 0x0006_9002, Data(count: 14))
            attribute(2, 0x0001_8010, Data((name + "\0").utf8))
            attribute(2, 0x0006_800F, content)
        }
        return data
    }

    func testOpenWinmailSavesTheAttachments() async throws {
        let pdf = Data("%PDF-1.4 an attachment".utf8)
        let input = dir.appendingPathComponent("winmail.dat")
        try winmail([("invoice.pdf", pdf), ("notes.txt", Data("hello".utf8))], rtf: "{\\rtf1\\ansi Hello\\par}").write(to: input)
        let outcomes = try await runTool("open-winmail-dat", [input], into: out)
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let folder = try XCTUnwrap(report.saved.first)
        XCTAssertEqual(folder.lastPathComponent, "Invoice attachments")
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        XCTAssertEqual(names, ["invoice.pdf", "message.rtf", "notes.txt"])
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("invoice.pdf")), pdf)
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("message.rtf"), encoding: .utf8), "{\\rtf1\\ansi Hello\\par}")

        let notWinmail = dir.appendingPathComponent("ATT00001.dat")
        try Data("plain data".utf8).write(to: notWinmail)
        let refused = try await runTool("open-winmail-dat", [notWinmail], into: out)
        XCTAssertTrue(refused.first?.failure?.message.contains("isn't a winmail.dat") == true, "\(refused)")
    }

    // MARK: Email to PDF

    func eml() throws -> URL {
        let png = try pngData().base64EncodedString(options: .lineLength76Characters)
        let message = """
        From: Dana Lee <dana@example.com>\r
        To: Sam <sam@example.com>\r
        Subject: =?UTF-8?Q?Caf=C3=A9_contract?=\r
        Date: Tue, 3 Dec 2026 09:12:30 +0000\r
        MIME-Version: 1.0\r
        Content-Type: multipart/mixed; boundary="b1"\r
        \r
        --b1\r
        Content-Type: multipart/related; boundary="b2"\r
        \r
        --b2\r
        Content-Type: text/html; charset=utf-8\r
        \r
        <html><body><p>Please sign the attached contract today.</p><img src="cid:logo"><img src="https://tracker.example.com/open.gif"></body></html>\r
        --b2\r
        Content-Type: image/png\r
        Content-ID: <logo>\r
        Content-Transfer-Encoding: base64\r
        \r
        \(png)\r
        --b2--\r
        --b1\r
        Content-Type: text/plain; name="terms.txt"\r
        Content-Disposition: attachment; filename="terms.txt"\r
        \r
        The terms.\r
        --b1--\r

        """
        let url = dir.appendingPathComponent("contract.eml")
        try Data(message.utf8).write(to: url)
        return url
    }

    func testEmailToPDF() async throws {
        let input = try eml()
        let outcomes = try await runTool("email-to-pdf", [input], into: out)
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["contract.pdf"])
        let text = try pdfText(report.saved[0])
        XCTAssertTrue(text.contains("Café contract"), text)
        XCTAssertTrue(text.contains("Dana Lee"), text)
        XCTAssertTrue(text.contains("Please sign the attached contract today."), text)
        XCTAssertTrue(text.contains("terms.txt"), text)
        XCTAssertTrue(report.notes.contains { $0.contains("stored online") }, "\(report.notes)")

        let withFiles = try await runTool("email-to-pdf", [input], into: out, preset: "Save attachments too")
        let second = try XCTUnwrap(withFiles.first?.report, "\(withFiles)")
        XCTAssertEqual(second.saved.count, 2)
        let folder = try XCTUnwrap(second.saved.first { $0.pathExtension.isEmpty })
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("terms.txt"), encoding: .utf8), "The terms.")
    }

    func testEmailToPDFRefusesOtherFiles() async throws {
        let fake = dir.appendingPathComponent("fake.eml")
        try Data("just some words, no headers at all".utf8).write(to: fake)
        let outcomes = try await runTool("email-to-pdf", [fake], into: out)
        XCTAssertTrue(outcomes.first?.failure?.message.contains("doesn't look like an email") == true, "\(outcomes)")
    }

    // MARK: Open SQLite Database

    func database() throws -> URL {
        let url = dir.appendingPathComponent("shop.db")
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let sql = """
        CREATE TABLE customers (id INTEGER PRIMARY KEY, name TEXT NOT NULL, balance REAL, photo BLOB, note TEXT);
        INSERT INTO customers VALUES (1, 'Zoë', 12.5, x'89504E47', NULL);
        INSERT INTO customers VALUES (2, 'Ann, "the boss"', 0, NULL, 'line one
        line two');
        CREATE TABLE "order items" (customer_id INTEGER REFERENCES customers(id), item TEXT);
        INSERT INTO "order items" VALUES (1, 'Tea');
        CREATE INDEX items_by_customer ON "order items"(customer_id);
        CREATE VIEW rich AS SELECT name FROM customers WHERE balance > 10;
        """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        return url
    }

    func testOpenSQLiteToExcelReadOnly() async throws {
        let input = try database()
        let before = try Data(contentsOf: input)
        let outcomes = try await runTool("open-sqlite", [input], into: out)
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent).sorted(), ["shop tables.txt", "shop.xlsx"])
        let workbook = try XLSXWorkbook.read(Data(contentsOf: try XCTUnwrap(report.saved.first { $0.pathExtension == "xlsx" })))
        XCTAssertEqual(workbook.map(\.name), ["customers", "order items"])
        XCTAssertEqual(workbook[0].rows[0], ["id", "name", "balance", "photo", "note"])
        XCTAssertEqual(Array(workbook[0].rows[1].prefix(4)), ["1", "Zoë", "12.5", "X'89504E47'"])
        XCTAssertEqual(workbook[0].rows[2][1], "Ann, \"the boss\"")
        XCTAssertEqual(workbook[1].rows, [["customer_id", "item"], ["1", "Tea"]])
        let schema = try XCTUnwrap(report.text)
        XCTAssertTrue(schema.contains("Table customers (2 rows)"), schema)
        XCTAssertTrue(schema.contains("→ customer_id refers to customers.id"), schema)
        XCTAssertTrue(schema.contains("items_by_customer"), schema)
        // Read-only: the database is byte for byte the same, with no journal left beside it.
        XCTAssertEqual(try Data(contentsOf: input), before)
        XCTAssertFalse(FileManager.default.fileExists(atPath: input.path + "-journal"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: input.path + "-wal"))
    }

    func testOpenSQLiteToCSVAndJSON() async throws {
        let input = try database()
        let csv = try await runTool("open-sqlite", [input], into: out, set: ["includeViews=true"], preset: "CSV files")
        let folder = try XCTUnwrap(csv.first?.report?.saved.first, "\(csv)")
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        XCTAssertEqual(files, ["customers.csv", "order items.csv", "rich.csv", "tables and columns.txt"])
        let text = try String(contentsOf: folder.appendingPathComponent("customers.csv"), encoding: .utf8)
        let rows = CSV.parse(text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text)
        XCTAssertEqual(rows.header, ["id", "name", "balance", "photo", "note"])
        XCTAssertEqual(rows.rows[1][4], "line one\nline two")

        let json = try await runTool("open-sqlite", [input], into: out, set: ["tables=\"customers\""], preset: "JSON")
        let jsonURL = try XCTUnwrap(json.first?.report?.saved.first { $0.pathExtension == "json" }, "\(json)")
        let parsed = try JSONSerialization.jsonObject(with: Data(contentsOf: jsonURL)) as? [String: Any]
        let customers = try XCTUnwrap(parsed?["customers"] as? [[String: Any]])
        XCTAssertEqual(customers.count, 2)
        XCTAssertEqual(customers[0]["balance"] as? Double, 12.5)
        XCTAssertTrue(customers[0]["note"] is NSNull)
        XCTAssertNil(parsed?["order items"])

        let missing = try await runTool("open-sqlite", [input], into: out, set: ["tables=\"nope\""])
        XCTAssertTrue(missing.first?.failure?.suggestion?.contains("customers") == true, "\(missing)")
    }

    func testOpenSQLiteRefusesOtherFiles() async throws {
        let fake = dir.appendingPathComponent("notes.db")
        try Data("this is not a database".utf8).write(to: fake)
        let outcomes = try await runTool("open-sqlite", [fake], into: out)
        XCTAssertEqual(outcomes.first?.failure?.message, "“notes.db” isn't a SQLite database.")
    }

    // MARK: Make PDF Fillable

    func formPDF(name: String = "form.pdf", blanks: Bool = true) throws -> URL {
        let url = dir.appendingPathComponent(name)
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
        ctx.beginPDFPage(nil)
        Fixtures.drawText("Membership form", in: ctx, at: CGPoint(x: 72, y: 740), size: 20)
        if blanks {
            ctx.setFillColor(gray: 0, alpha: 1)
            Fixtures.drawText("Full name:", in: ctx, at: CGPoint(x: 72, y: 680), size: 12)
            ctx.fill(CGRect(x: 140, y: 678, width: 260, height: 1))
            Fixtures.drawText("Home address", in: ctx, at: CGPoint(x: 72, y: 630), size: 12)
            ctx.setStrokeColor(gray: 0, alpha: 1)
            ctx.setLineWidth(1)
            ctx.stroke(CGRect(x: 72, y: 590, width: 320, height: 26))
            ctx.stroke(CGRect(x: 72, y: 540, width: 12, height: 12))
            Fixtures.drawText("I agree to the rules", in: ctx, at: CGPoint(x: 92, y: 542), size: 12)
        } else {
            Fixtures.drawText("A letter with nothing to fill in.", in: ctx, at: CGPoint(x: 72, y: 680), size: 12)
        }
        ctx.endPDFPage()
        ctx.closePDF()
        return url
    }

    func widgets(_ url: URL) throws -> [PDFAnnotation] {
        let doc = try XCTUnwrap(PDFDocument(url: url))
        return (0..<doc.pageCount).flatMap { (doc.page(at: $0)?.annotations ?? []).filter { $0.type == "Widget" } }
    }

    func testMakePDFFillable() async throws {
        let input = try formPDF()
        let outcomes = try await runTool("make-pdf-fillable", [input], into: out)
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["form-fillable.pdf"])
        let fields = try widgets(report.saved[0])
        let names = Set(fields.compactMap(\.fieldName))
        XCTAssertTrue(names.contains("Full name"), "\(names) · \(report.text ?? "")")
        XCTAssertTrue(names.contains("Home address"), "\(names)")
        XCTAssertTrue(names.contains("I agree to the rules"), "\(names)")
        XCTAssertTrue(fields.contains { $0.widgetFieldType == .button }, "a checkbox")
        XCTAssertTrue(report.text?.contains("Page 1 · Text field · Full name") == true, report.text ?? "")
        XCTAssertFalse(names.contains { $0.contains("Membership") }, "the heading isn't a field")

        let textOnly = try await runTool("make-pdf-fillable", [input], into: out, preset: "Text fields only")
        let second = try XCTUnwrap(textOnly.first?.report, "\(textOnly)")
        XCTAssertFalse(try widgets(second.saved[0]).contains { $0.widgetFieldType == .button })

        let preview = try await runTool("make-pdf-fillable", [input], into: out, preset: "List the blanks only")
        let listed = try XCTUnwrap(preview.first?.report, "\(preview)")
        XCTAssertTrue(listed.saved.isEmpty)
        XCTAssertTrue(listed.text?.contains("Full name") == true)

        // Running it on its own result: already fillable.
        let again = try await runTool("make-pdf-fillable", [report.saved[0]], into: out)
        XCTAssertNotNil(again.first?.skipReason, "\(again)")
    }

    func testMakePDFFillableWithNoBlanks() async throws {
        let input = try formPDF(name: "letter.pdf", blanks: false)
        let outcomes = try await runTool("make-pdf-fillable", [input], into: out)
        XCTAssertNotNil(outcomes.first?.skipReason, "\(outcomes)")
    }

    // MARK: Blur Background

    func testBlurBackgroundSucceedsOrExplains() async throws {
        // A bright disc on a busy background: Vision may or may not call it a subject on CI.
        let size = 600
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = try XCTUnwrap(CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.draw(Fixtures.cgImage(width: size, height: size), in: CGRect(x: 0, y: 0, width: size, height: size))
        ctx.setFillColor(red: 0.95, green: 0.3, blue: 0.2, alpha: 1)
        ctx.fillEllipse(in: CGRect(x: 180, y: 120, width: 240, height: 360))
        let image = try XCTUnwrap(ctx.makeImage())
        let url = dir.appendingPathComponent("subject.png")
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))

        let outcomes = try await runTool("blur-background", [url], into: out, preset: "Portrait")
        switch outcomes.first {
        case .done(let r)?:
            XCTAssertEqual(r.saved.map(\.lastPathComponent), ["subject-blurred-background.png"])
            let result = try ImageIOSupport.load(r.saved[0])
            XCTAssertEqual(result.width, size)
            XCTAssertEqual(result.height, size)
        case .failed(let f)?:
            XCTAssertFalse(f.message.isEmpty) // CI machines may lack the on-device model
        case .skipped(let reason)?:
            XCTAssertTrue(reason.contains("subject") || reason.contains("background"), reason)
        default:
            XCTFail("unexpected outcome \(outcomes)")
        }
        XCTAssertNil(BlurBackgroundTool.radiusFactor("huge"))
    }

    // MARK: Translate Documents

    private struct Shouting: SubtitleTranslating {
        func translate(_ texts: [String], from source: String, to target: String) async throws -> [String] {
            texts.map { $0.uppercased() }
        }
    }

    func testTranslateMarkdownAndText() async throws {
        TranslationHosting.translator = Shouting()
        let md = dir.appendingPathComponent("notes.md")
        try Data("# Trip plan\n\nWe leave on Monday.\n\n- Pack the bags\n\n```\nkeep this code\n```\n".utf8).write(to: md)
        let outcomes = try await runTool("translate-documents", [md], into: out, set: ["source=\"en\"", "target=\"fr\""])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["notes.fr.md"])
        XCTAssertEqual(try String(contentsOf: report.saved[0], encoding: .utf8),
                       "# TRIP PLAN\n\nWE LEAVE ON MONDAY.\n\n- PACK THE BAGS\n\n```\nkeep this code\n```\n")
        XCTAssertEqual(report.notes.first, "English → French · 3 passages.")

        let same = try await runTool("translate-documents", [md], into: out, set: ["source=\"en\"", "target=\"English\""])
        XCTAssertNotNil(same.first?.skipReason, "\(same)")
    }

    func testTranslateWordKeepsParagraphs() async throws {
        TranslationHosting.translator = Shouting()
        let input = try docx("report.docx", paragraphs: ["The first paragraph of the report.", "A second paragraph follows."])
        let outcomes = try await runTool("translate-documents", [input], into: out, set: ["source=\"en\"", "target=\"de\""])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["report.de.docx"])
        let text = try text(ofWord: report.saved[0])
        XCTAssertTrue(text.contains("THE FIRST PARAGRAPH OF THE REPORT."), text)
        XCTAssertTrue(text.contains("A SECOND PARAGRAPH FOLLOWS."), text)
        XCTAssertFalse(text.contains("The first paragraph"), text)
    }

    func testTranslatePDFToWordAndText() async throws {
        TranslationHosting.translator = Shouting()
        let input = try Fixtures.pdf(in: dir, name: "letter.pdf", pages: 2, textPrefix: "Section")
        let outcomes = try await runTool("translate-documents", [input], into: out, set: ["source=\"en\"", "target=\"es\""])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["letter.es.docx"])
        XCTAssertTrue(try text(ofWord: report.saved[0]).contains("THE QUICK BROWN FOX"))

        let plain = try await runTool("translate-documents", [input], into: out, set: ["source=\"en\"", "target=\"es\"", "pdfOutput=\"txt\""])
        let txt = try XCTUnwrap(plain.first?.report?.saved.first, "\(plain)")
        XCTAssertEqual(txt.lastPathComponent, "letter.es.txt")
        let body = try String(contentsOf: txt, encoding: .utf8)
        XCTAssertTrue(body.contains("SECTION 2 OF 2"), body)
    }

    func testTranslateDocumentsExplainsWithoutTranslation() async throws {
        TranslationHosting.translator = nil
        let txt = dir.appendingPathComponent("hello.txt")
        try Data("Good morning, how are you today?".utf8).write(to: txt)
        let outcomes = try await runTool("translate-documents", [txt], into: out, set: ["source=\"en\"", "target=\"fr\""])
        switch outcomes.first {
        case .done?: break // macOS 26 translates directly when the languages are installed
        case .failed(let f)?: XCTAssertTrue(f.message.contains("macOS") || f.message.contains("translat"), f.message)
        default: XCTFail("unexpected outcome \(outcomes)")
        }
    }
}
