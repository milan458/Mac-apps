import AppKit
import CoreGraphics
import Foundation
import FitCore
@testable import FitTools
import ImageIO
import PDFKit
import XCTest

/// Next 50, week 1, end to end on files made here: PDF to Word (text, tables, pictures, scans),
/// Barcode Maker (read back by Scan QR & Barcodes), Word & Character Counter, Base64, UUID
/// Generator, Excel to PDF's own table, the Word to PDF shortcut and .doc in Convert Documents.
/// PowerPoint to PDF and the Numbers path need Keynote and Numbers, so only their skips run here.
final class Next50Week1Tests: XCTestCase {
    var dir: URL!
    var outDir: URL!

    override func setUpWithError() throws {
        dir = try Fixtures.folder()
        outDir = try Fixtures.folder()
    }

    override func tearDownWithError() throws {
        if let dir { try? FileManager.default.removeItem(at: dir) }
        if let outDir { try? FileManager.default.removeItem(at: outDir) }
    }

    private func report(_ outcomes: [ItemOutcome], file: StaticString = #filePath, line: UInt = #line) throws -> ItemReport {
        XCTAssertEqual(outcomes.count, 1, file: file, line: line)
        let first = try XCTUnwrap(outcomes.first, file: file, line: line)
        return try XCTUnwrap(first.report, "\(first)", file: file, line: line)
    }

    private func write(_ text: String, _ name: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    // MARK: PDF to Word

    /// A one-page report: a title, a paragraph over two lines, a three-column table, a photo and
    /// a closing line.
    private func reportPDF() throws -> URL {
        let url = dir.appendingPathComponent("report.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
        ctx.beginPDFPage(nil)
        Fixtures.drawText("Quarterly Report", in: ctx, at: CGPoint(x: 72, y: 700), size: 24)
        Fixtures.drawText("Sales grew in every region this quarter, led by", in: ctx, at: CGPoint(x: 72, y: 660), size: 12)
        Fixtures.drawText("strong demand for our garden tools.", in: ctx, at: CGPoint(x: 72, y: 645), size: 12)
        for (i, row) in [["Region", "Units", "Revenue"], ["North", "1200", "34,000"], ["South", "950", "27,500"]].enumerated() {
            let y = CGFloat(600 - i * 16)
            for (text, x) in zip(row, [72, 300, 450] as [CGFloat]) { Fixtures.drawText(text, in: ctx, at: CGPoint(x: x, y: y), size: 12) }
        }
        ctx.draw(Fixtures.cgImage(width: 400, height: 300, seed: 3), in: CGRect(x: 72, y: 250, width: 300, height: 225))
        Fixtures.drawText("Thanks to everyone who helped.", in: ctx, at: CGPoint(x: 72, y: 200), size: 12)
        ctx.endPDFPage()
        ctx.closePDF()
        return url
    }

    private func docx(_ url: URL) throws -> (zip: PackageZipReader, body: String, markdown: String, pictures: Int) {
        XCTAssertEqual(url.pathExtension, "docx")
        let zip = try PackageZipReader(url: url)
        let xml = try XCTUnwrap(try zip.data(named: "word/document.xml"))
        XCTAssertNotNil(PackageXML.parse(xml), "document.xml is well-formed")
        let read = try DOCXMarkdown.read(zip)
        return (zip, String(decoding: xml, as: UTF8.self), MarkdownWriter.markdown(read.blocks), read.pictures)
    }

    func testPDFToWordRebuildsHeadingsParagraphsTablesAndPictures() async throws {
        let pdf = try reportPDF()
        let page = try XCTUnwrap(PDFDocument(url: pdf)?.page(at: 0))
        let lines = PDFToWordTool.lines(on: page, index: 0)
        let read = lines.map { line in
            "\(line.top)-\(line.bottom) size \(line.fontSize) w \(line.pageWidth) " + line.cells.map { "\($0.x)-\($0.right):\($0.text)" }.joined(separator: " | ")
        }
        XCTAssertTrue(read.contains { $0.contains("300") && $0.contains(":Units") && $0.contains(":Revenue") }, "\(read)")
        let direct = PDFWordLayout.layout(lines, pictures: [], textWidth: 468)
        XCTAssertEqual(direct.tables, 1, "\(read)\n\(direct.blocks)")
        // The same, the way the tool reads it: the document kept open, pictures found too.
        let doc = try PDFSupport.open(pdf)
        try withExtendedLifetime(doc) {
            let page = try XCTUnwrap(doc.page(at: 0))
            let alive = PDFToWordTool.lines(on: page, index: 0)
            let found = PictureFinder.pictures(on: page)
            let pictures = found.enumerated().map { i, p in
                PDFWordPicture(page: 0, top: Double(792 - p.rect.maxY), left: Double(p.rect.minX), width: Double(p.rect.width),
                               height: Double(p.rect.height), index: i)
            }
            let dump = alive.map { "\($0.top)-\($0.bottom) " + $0.cells.map { "\($0.x):\($0.text)" }.joined(separator: " | ") }
            XCTAssertEqual(PDFWordLayout.layout(alive, pictures: [], textWidth: 468).tables, 1, "open document: \(dump)")
            let withPictures = PDFWordLayout.layout(alive, pictures: pictures, textWidth: 468)
            XCTAssertEqual(withPictures.tables, 1, "with \(found.map(\.rect)): \(withPictures.blocks)")
        }
        let r = try report(try await runTool("pdf-to-word", [pdf], into: outDir))
        let out = try XCTUnwrap(r.saved.first)
        XCTAssertEqual(out.lastPathComponent, "report.docx")
        let word = try docx(out)
        XCTAssertTrue(word.markdown.contains("# Quarterly Report"), word.markdown)
        XCTAssertTrue(word.markdown.contains("Sales grew in every region this quarter, led by strong demand for our garden tools."), word.markdown)
        XCTAssertTrue(word.markdown.contains("| North | 1200 | 34,000 |"), word.markdown)
        XCTAssertTrue(word.markdown.contains("| South | 950 | 27,500 |"), word.markdown)
        XCTAssertTrue(word.markdown.contains("Thanks to everyone who helped."), word.markdown)
        XCTAssertEqual(word.pictures, 1)
        XCTAssertEqual(word.zip.entries.filter { $0.name.hasPrefix("word/media/") }.count, 1)
        // The photo sits where the page drew it: after the table, before the last line.
        let drawing = try XCTUnwrap(word.body.range(of: "<w:drawing>"))
        XCTAssertLessThan(try XCTUnwrap(word.body.range(of: "27,500")).lowerBound, drawing.lowerBound)
        XCTAssertLessThan(drawing.lowerBound, try XCTUnwrap(word.body.range(of: "Thanks to everyone")).lowerBound)
        XCTAssertTrue(r.notes.contains { $0.contains("rebuilt, not copied") }, "\(r.notes)")
        XCTAssertTrue(r.notes.first?.contains("1 table") == true, "\(r.notes)")
    }

    func testPDFToWordPresets() async throws {
        let textOnly = try report(try await runTool("pdf-to-word", [try reportPDF()], into: outDir, preset: "Text only (no pictures)"))
        let word = try docx(try XCTUnwrap(textOnly.saved.first))
        XCTAssertEqual(word.pictures, 0)
        XCTAssertFalse(word.zip.entries.contains { $0.name.hasPrefix("word/media/") })

        let pages = try Fixtures.pdf(in: dir, name: "three.pdf", pages: 3)
        let paged = try report(try await runTool("pdf-to-word", [pages], into: outDir, preset: "Keep page breaks"))
        let body = try docx(try XCTUnwrap(paged.saved.first)).body
        XCTAssertEqual(body.components(separatedBy: "w:type=\"page\"").count - 1, 2, body)
        XCTAssertTrue(body.contains("The quick brown fox"))
    }

    func testPDFToWordReadsScannedPages() async throws {
        let scan = try Fixtures.scannedPDF(in: dir)
        let r = try report(try await runTool("pdf-to-word", [scan], into: outDir))
        let word = try docx(try XCTUnwrap(r.saved.first))
        XCTAssertTrue(word.markdown.uppercased().contains("INVOICE NUMBER 4521"), word.markdown)
        XCTAssertEqual(word.pictures, 0, "the page picture of a scan is the text just read, not a photo")
        XCTAssertTrue(r.notes.contains { $0.contains("Live Text") }, "\(r.notes)")

        let skipped = try await runTool("pdf-to-word", [scan], into: outDir, preset: "Skip scanned pages")
        XCTAssertTrue(skipped.first?.isFailed == true, "\(skipped)")
        XCTAssertTrue(skipped.first?.failure?.suggestion?.contains("Read scanned pages") == true, "\(skipped)")
    }

    func testPDFToWordRefusesABrokenFile() async throws {
        let outcomes = try await runTool("pdf-to-word", [try Fixtures.broken(in: dir, name: "bad.pdf")], into: outDir)
        XCTAssertTrue(outcomes.first?.isFailed == true, "\(outcomes)")
    }

    // MARK: Barcode Maker

    /// What Scan QR & Barcodes reads in a file, one code per line.
    private func scanned(_ file: URL) async throws -> String {
        let scanDir = try Fixtures.folder()
        defer { try? FileManager.default.removeItem(at: scanDir) }
        let r = try report(try await runTool("scan-codes", [file], into: scanDir, set: ["saveAs=txt"]))
        return try String(contentsOf: try XCTUnwrap(r.saved.first), encoding: .utf8)
    }

    func testBarcodesScanBackToWhatWasTyped() async throws {
        let label = try write("SHIP-0042", "SHIP-0042.\(Barcode.typedExtension)")
        let r = try report(try await runTool("barcode-maker", [label], into: outDir))
        let png = try XCTUnwrap(r.saved.first)
        XCTAssertEqual(png.lastPathComponent, "SHIP-0042 Code 128.png")
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(png as CFURL, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let modules = try Barcode.code128("SHIP-0042").modules.count
        XCTAssertEqual(image.width, (modules + 20) * 4)
        let read = try await scanned(png)
        XCTAssertEqual(read, "SHIP-0042\n")

        let product = try write("400638133393", "tea.\(Barcode.typedExtension)")
        let ean = try report(try await runTool("barcode-maker", [product], into: outDir, set: ["symbology=ean13"]))
        let eanRead = try await scanned(try XCTUnwrap(ean.saved.first))
        XCTAssertEqual(eanRead, "4006381333931\n", "the check digit was added")

        let ticket = try write("PASSENGER SMITH J / FLIGHT FC123 / SEAT 14C", "ticket.\(Barcode.typedExtension)")
        let pdf417 = try report(try await runTool("barcode-maker", [ticket], into: outDir, preset: "Ticket or boarding pass"))
        let ticketRead = try await scanned(try XCTUnwrap(pdf417.saved.first))
        XCTAssertEqual(ticketRead, "PASSENGER SMITH J / FLIGHT FC123 / SEAT 14C\n")
    }

    func testBarcodeListsSVGAndPDF() async throws {
        let list = try write("Product,SKU\nTea,4006381333931\nCoffee,9780306406157\n", "products.csv")
        let svg = try report(try await runTool("barcode-maker", [list], into: outDir, set: ["symbology=ean13", "format=svg"]))
        XCTAssertEqual(svg.saved.map(\.lastPathComponent).sorted(), ["Coffee EAN-13.svg", "Tea EAN-13.svg"])
        for file in svg.saved {
            let root = try XCTUnwrap(PackageXML.parse(try Data(contentsOf: file)))
            XCTAssertEqual(root.localName, "svg")
        }
        XCTAssertTrue(try String(contentsOf: svg.saved.first { $0.lastPathComponent.hasPrefix("Tea") }!, encoding: .utf8).contains(">4006381333931<"))

        let printable = try report(try await runTool("barcode-maker", [try write("4006381333931", "box.\(Barcode.typedExtension)")], into: outDir,
                                                     preset: "Packaging PDF (EAN-13)"))
        let doc = try XCTUnwrap(PDFDocument(url: try XCTUnwrap(printable.saved.first)))
        XCTAssertEqual(doc.pageCount, 1)
        let width = try XCTUnwrap(doc.page(at: 0)).bounds(for: .mediaBox).width
        XCTAssertEqual(width, CGFloat(95 + 22) * 0.96, accuracy: 0.01, "EAN-13 at 0.96 pt a bar, with its quiet zones")
    }

    func testBarcodeMistakesAreExplained() async throws {
        let wrong = try write("4006381333932", "wrong.\(Barcode.typedExtension)")
        let outcomes = try await runTool("barcode-maker", [wrong], into: outDir, set: ["symbology=ean13"])
        let failure = try XCTUnwrap(outcomes.first?.failure, "\(outcomes)")
        XCTAssertTrue(failure.message.contains("check digit"), failure.message)

        let lower = try write("ok-1\nbox 7\n", "lower.txt")
        let r = try report(try await runTool("barcode-maker", [lower], into: outDir, set: ["symbology=code39"]))
        XCTAssertEqual(r.saved.count, 2, "Code 39 takes lower case as capitals")
        let both = try write("OK-1\nnaïve\n", "accent.txt")
        let partial = try report(try await runTool("barcode-maker", [both], into: outDir))
        XCTAssertEqual(partial.saved.count, 1)
        XCTAssertTrue(partial.notes.contains { $0.contains("naïve") }, "\(partial.notes)")

        let image = try Fixtures.image(in: dir, name: "photo.png", width: 64, height: 64)
        let skipped = try await runTool("barcode-maker", [image], into: outDir)
        XCTAssertTrue(skipped.first?.isSkipped == true, "\(skipped)")
    }

    // MARK: Word & Character Counter

    func testCountsWordsInManyKindsOfFile() async throws {
        let essay = try write("Hello world. This is a test!\n\nSecond paragraph here. Is it?\n", "essay.txt")
        let markdown = try write("# Title here\n\nSome **bold** words and [a link](https://example.com).\n", "notes.md")
        let word = dir.appendingPathComponent("letter.docx")
        try DOCXWriter.package(DOCXDocument(blocks: [.paragraph([MarkdownRun("One two three four five.")], .left)])).write(to: word)
        let pdf = try Fixtures.pdf(in: dir, name: "fox.pdf", pages: 3)

        let shown = try report(try await runTool("word-counter", [essay], into: outDir))
        XCTAssertTrue(shown.saved.isEmpty, "Just show it saves nothing")
        let text = try XCTUnwrap(shown.text)
        XCTAssertTrue(text.contains("Words: 11\n"), text)
        XCTAssertTrue(text.contains("Characters (with spaces): 57\n"), text)
        XCTAssertTrue(text.contains("Sentences: 4\n"), text)
        XCTAssertTrue(text.contains("Paragraphs: 2\n"), text)

        let sheet = try report(try await runTool("word-counter", [essay, markdown, word, pdf], into: outDir, preset: "Spreadsheet of many files"))
        let csv = try XCTUnwrap(sheet.saved.first)
        XCTAssertEqual(csv.lastPathComponent, "Word Count.csv")
        let table = CSV.parse(try XCTUnwrap(CSV.decode(try Data(contentsOf: csv))).text)
        XCTAssertEqual(table.header, TextStats.csvHeader)
        func words(_ file: String) -> String? { table.rows.first { $0.first == file }?[1] }
        XCTAssertEqual(words("essay.txt"), "11")
        XCTAssertEqual(words("notes.md"), "8", "Title here Some bold words and a link")
        XCTAssertEqual(words("letter.docx"), "5")
        XCTAssertEqual(words("fox.pdf"), "39")
        XCTAssertEqual(words("Total"), "63")
        // The files themselves are untouched.
        XCTAssertEqual(try String(contentsOf: essay, encoding: .utf8), "Hello world. This is a test!\n\nSecond paragraph here. Is it?\n")
    }

    func testCountsOtherLanguagesAndExplainsScans() async throws {
        let japanese = try write("今日は良い天気です。明日も晴れるでしょう。", "weather.txt")
        let r = try report(try await runTool("word-counter", [japanese], into: outDir))
        let text = try XCTUnwrap(r.text)
        XCTAssertTrue(text.contains("Sentences: 2\n"), text)
        XCTAssertFalse(text.contains("Words: 1\n"), "the tokenizer splits words without spaces: \(text)")

        let scan = try Fixtures.scannedPDF(in: dir)
        let outcomes = try await runTool("word-counter", [scan], into: outDir)
        XCTAssertTrue(outcomes.first?.failure?.message.contains("Make PDF Searchable") == true, "\(outcomes)")
    }

    // MARK: Base64

    func testBase64RoundTrip() async throws {
        let png = try Fixtures.image(in: dir, name: "logo.png", width: 40, height: 30)
        let encoded = try report(try await runTool("base64", [png], into: outDir))
        let b64 = try XCTUnwrap(encoded.saved.first)
        XCTAssertEqual(b64.lastPathComponent, "logo.png.b64")
        XCTAssertEqual(try String(contentsOf: b64, encoding: .utf8), try Data(contentsOf: png).base64EncodedString())

        let back = try Fixtures.folder()
        defer { try? FileManager.default.removeItem(at: back) }
        let decoded = try report(try await runTool("base64", [b64], into: back))
        let restored = try XCTUnwrap(decoded.saved.first)
        XCTAssertEqual(restored.lastPathComponent, "logo.png")
        XCTAssertEqual(try Data(contentsOf: restored), try Data(contentsOf: png))

        let uri = try report(try await runTool("base64", [png], into: outDir, preset: "Data URI for HTML or CSS"))
        XCTAssertTrue(try String(contentsOf: try XCTUnwrap(uri.saved.first), encoding: .utf8).hasPrefix("data:image/png;base64,iVBORw0KGgo"))

        let pasted = try write("SGVsbG8sIHdvcmxkIQ==", "hello.\(Base64Coding.typedExtension)")
        let text = try report(try await runTool("base64", [pasted], into: outDir))
        let file = try XCTUnwrap(text.saved.first)
        XCTAssertEqual(file.lastPathComponent, "hello.txt")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "Hello, world!")

        let notBase64 = try await runTool("base64", [png], into: outDir, preset: "Decode Base64")
        XCTAssertTrue(notBase64.first?.isFailed == true, "\(notBase64)")
    }

    // MARK: UUID Generator

    func testMakesUUIDs() async throws {
        let request = try write("", "UUIDs.\(UUIDMaker.typedExtension)")
        let r = try report(try await runTool("uuid-generator", [request], into: outDir, set: ["count=5"]))
        let out = try XCTUnwrap(r.saved.first)
        XCTAssertEqual(out.lastPathComponent, "5 UUIDs.txt")
        let lines = try String(contentsOf: out, encoding: .utf8).split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.count, 5)
        XCTAssertEqual(Set(lines).count, 5)
        for line in lines {
            let id = try XCTUnwrap(UUID(uuidString: line), line)
            XCTAssertEqual(line, line.lowercased())
            XCTAssertEqual(UUIDMaker.version(of: id), 4)
        }

        let sortable = try report(try await runTool("uuid-generator", [request], into: outDir, preset: "Sortable for databases"))
        let v7 = try String(contentsOf: try XCTUnwrap(sortable.saved.first), encoding: .utf8).split(separator: "\n").map(String.init)
        XCTAssertEqual(v7, v7.sorted())
        XCTAssertEqual(UUIDMaker.version(of: try XCTUnwrap(UUID(uuidString: v7[0]))), 7)

        let guid = try report(try await runTool("uuid-generator", [request], into: outDir, preset: "Windows GUIDs"))
        let first = try XCTUnwrap(try String(contentsOf: try XCTUnwrap(guid.saved.first), encoding: .utf8).split(separator: "\n").first)
        XCTAssertTrue(first.hasPrefix("{") && first.hasSuffix("}") && first == first.uppercased(), String(first))

        let people = try write("name\nAnn\nBob\n", "people.csv")
        let list = try report(try await runTool("uuid-generator", [people], into: outDir))
        let table = CSV.parse(try String(contentsOf: try XCTUnwrap(list.saved.first), encoding: .utf8))
        XCTAssertEqual(table.header, ["UUID", "name"])
        XCTAssertEqual(table.rows.map { $0[1] }, ["Ann", "Bob"])
        XCTAssertNotNil(UUID(uuidString: table.rows[0][0]))

        let image = try Fixtures.image(in: dir, name: "photo.png", width: 64, height: 64)
        let skipped = try await runTool("uuid-generator", [image], into: outDir)
        XCTAssertTrue(skipped.first?.isSkipped == true, "\(skipped)")
    }

    // MARK: Excel and PowerPoint to PDF

    func testSpreadsheetsBecomeTablesWithoutNumbers() async throws {
        var rows = ["Region,Units,Revenue,Notes"]
        for i in 1...120 { rows.append("Area \(i),\(i * 7),\"\(i * 1_000).50\",Checked on site visit \(i)") }
        let csv = try write(rows.joined(separator: "\n"), "sales.csv")
        let r = try report(try await runTool("excel-to-pdf", [csv], into: outDir, preset: "Plain table"))
        let doc = try XCTUnwrap(PDFDocument(url: try XCTUnwrap(r.saved.first)))
        XCTAssertGreaterThan(doc.pageCount, 1)
        for i in 0..<doc.pageCount {
            XCTAssertTrue(doc.page(at: i)?.string?.contains("Revenue") == true, "the header is on page \(i + 1)")
        }
        let all = doc.string ?? ""
        XCTAssertTrue(all.contains("Area 120"), all)
        XCTAssertTrue(all.contains("Page 1 of \(doc.pageCount)"))
        let size = try XCTUnwrap(doc.page(at: 0)).bounds(for: .mediaBox).size
        XCTAssertLessThan(size.width, size.height, "four columns fit upright")

        let wide = try write((0..<4).map { r in (0..<9).map { "Column \($0) row \(r) with words" }.joined(separator: ",") }.joined(separator: "\n"), "wide.csv")
        let landscape = try report(try await runTool("excel-to-pdf", [wide], into: outDir, set: ["engine=table"]))
        let wideDoc = try XCTUnwrap(PDFDocument(url: try XCTUnwrap(landscape.saved.first)))
        let wideSize = try XCTUnwrap(wideDoc.page(at: 0)).bounds(for: .mediaBox).size
        XCTAssertGreaterThan(wideSize.width, wideSize.height, "nine wide columns turn the page")

        let book = dir.appendingPathComponent("budget.xlsx")
        try XLSXWorkbook.write([XLSXWorkbook.Sheet(name: "Budget", rows: [["Item", "Cost"], ["Rent", "1200"], ["Food", "400"]])]).write(to: book)
        let xlsx = try report(try await runTool("excel-to-pdf", [book], into: outDir, set: ["engine=table"]))
        let xlsxText = PDFDocument(url: try XCTUnwrap(xlsx.saved.first))?.string ?? ""
        XCTAssertTrue(xlsxText.contains("Rent") && xlsxText.contains("1200"), xlsxText)
        XCTAssertTrue(xlsx.notes.contains { $0.contains("Values only") }, "\(xlsx.notes)")

        let other = try await runTool("excel-to-pdf", [try write("hi", "note.txt")], into: outDir)
        XCTAssertTrue(other.first?.isSkipped == true, "\(other)")
    }

    func testPowerPointNeedsKeynote() async throws {
        let other = try await runTool("powerpoint-to-pdf", [try write("hi", "note.txt")], into: outDir)
        XCTAssertTrue(other.first?.isSkipped == true, "\(other)")
        if !AppExport.isInstalled(.keynote) {
            let deck = try write("not really a deck", "deck.pptx")
            let outcomes = try await runTool("powerpoint-to-pdf", [deck], into: outDir)
            XCTAssertTrue(outcomes.first?.failure?.message.contains("Keynote isn't installed") == true, "\(outcomes)")
            XCTAssertTrue(outcomes.first?.failure?.suggestion?.contains("App Store") == true)
        }
    }

    // MARK: Word to PDF and .doc

    @MainActor
    private func rtfFile() throws -> URL {
        let text = NSMutableAttributedString(string: "Planting Plan\n", attributes: [.font: NSFont.boldSystemFont(ofSize: 20)])
        text.append(NSAttributedString(string: "Sow the beans after the last frost.\n", attributes: [.font: NSFont.systemFont(ofSize: 12)]))
        let data = try text.data(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        let url = dir.appendingPathComponent("plan.rtf")
        try data.write(to: url)
        return url
    }

    func testOldWordFilesAndTheWordToPDFShortcut() async throws {
        let rtf = try await rtfFile()
        let doc = try report(try await runTool("convert-documents", [rtf], into: outDir, preset: ".doc (Word 97–2004)"))
        let docURL = try XCTUnwrap(doc.saved.first)
        XCTAssertEqual(docURL.pathExtension, "doc")
        let reread = try NSAttributedString(url: docURL, options: [.documentType: NSAttributedString.DocumentType.docFormat], documentAttributes: nil)
        XCTAssertTrue(reread.string.contains("Sow the beans after the last frost."), reread.string)

        let shortcut = try XCTUnwrap(ToolRegistry.shortcuts.first { $0.id == "word-to-pdf" })
        XCTAssertEqual(shortcut.toolID, "convert-documents")
        XCTAssertEqual(ToolRegistry.tool(id: "word-to-pdf")?.id, "convert-documents")
        XCTAssertEqual(AgentCatalog.tool(named: "word-to-pdf")?.preset, "PDF")
        let pdf = try report(try await runTool("word-to-pdf", [docURL], into: outDir, preset: shortcut.presetName))
        let text = PDFDocument(url: try XCTUnwrap(pdf.saved.first))?.string ?? ""
        XCTAssertTrue(text.contains("Sow the beans"), text)

        let same = try await runTool("convert-documents", [docURL], into: outDir, set: ["format=doc"])
        XCTAssertTrue(same.first?.isSkipped == true, "\(same)")
    }

    func testNewToolsAreRegistered() {
        for id in ["pdf-to-word", "barcode-maker", "word-counter", "base64", "powerpoint-to-pdf", "excel-to-pdf", "uuid-generator"] {
            let tool = ToolRegistry.tool(id: id)
            XCTAssertNotNil(tool, id)
            XCTAssertFalse(ToolForms.fields(for: id).isEmpty, id)
            XCTAssertGreaterThanOrEqual(tool?.presets.count ?? 0, 3, id)
        }
    }
}
