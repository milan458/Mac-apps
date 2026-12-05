import Foundation
import XCTest
@testable import FitCore

/// A repeatable random source, so generated UUIDs can be checked exactly.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

final class UUIDMakerTests: XCTestCase {
    func testVersion4IsRandomAndMarked() {
        var g = SeededGenerator(state: 1)
        let ids = UUIDMaker.make(500, version: .v4, using: &g)
        XCTAssertEqual(ids.count, 500)
        XCTAssertEqual(Set(ids).count, 500)
        for id in ids {
            XCTAssertEqual(UUIDMaker.version(of: id), 4)
            XCTAssertTrue(UUIDMaker.isRFCVariant(id))
            XCTAssertNil(UUIDMaker.date(ofV7: id))
        }
    }

    func testVersion7CarriesTheTimeAndSorts() throws {
        var g = SeededGenerator(state: 7)
        let now = Date(timeIntervalSince1970: 1_767_225_600.125)
        let ids = UUIDMaker.make(200, version: .v7, now: now, using: &g)
        XCTAssertEqual(Set(ids).count, 200)
        for id in ids {
            XCTAssertEqual(UUIDMaker.version(of: id), 7)
            XCTAssertTrue(UUIDMaker.isRFCVariant(id))
            let date = try XCTUnwrap(UUIDMaker.date(ofV7: id))
            XCTAssertEqual(date.timeIntervalSince1970, 1_767_225_600.125, accuracy: 0.0005)
        }
        // The batch is in order, as text too (what a database index sees).
        let text = ids.map { UUIDMaker.format($0, uppercase: false, hyphens: true) }
        XCTAssertEqual(text, text.sorted())
        // Later UUIDs sort after earlier ones.
        let later = UUIDMaker.v7(milliseconds: 1_767_225_600_126, using: &g)
        XCTAssertGreaterThan(UUIDMaker.format(later, uppercase: false, hyphens: true), text.last!)
        // The first 12 hex digits are the milliseconds: 1767225600125 = 0x019B76DAA87D.
        XCTAssertTrue(text[0].hasPrefix("019b76da-a87d-7"), text[0])
    }

    func testFormats() throws {
        let id = try XCTUnwrap(UUID(uuidString: "550E8400-E29B-41D4-A716-446655440000"))
        XCTAssertEqual(UUIDMaker.format(id, uppercase: false, hyphens: true), "550e8400-e29b-41d4-a716-446655440000")
        XCTAssertEqual(UUIDMaker.format(id, uppercase: true, hyphens: false), "550E8400E29B41D4A716446655440000")
        XCTAssertEqual(UUIDMaker.format(id, uppercase: true, hyphens: true, braces: true), "{550E8400-E29B-41D4-A716-446655440000}")
        XCTAssertEqual(UUIDMaker.version(of: id), 4)
        XCTAssertTrue(UUIDMaker.make(0, version: .v4).isEmpty)
    }
}

final class BarcodeTests: XCTestCase {
    func modules(_ s: String) -> [Bool] { s.map { $0 == "1" } }

    func testGS1CheckDigits() {
        XCTAssertEqual(Barcode.gs1CheckDigit([4, 0, 0, 6, 3, 8, 1, 3, 3, 3, 9, 3]), 1)
        XCTAssertEqual(Barcode.gs1CheckDigit([0, 3, 6, 0, 0, 0, 2, 9, 1, 4, 5]), 2)
        XCTAssertEqual(Barcode.gs1CheckDigit([7, 3, 5, 1, 3, 5, 3]), 7)
        XCTAssertEqual(Barcode.gs1CheckDigit([9, 7, 8, 0, 3, 0, 6, 4, 0, 6, 1, 5]), 7) // ISBN 978-0-306-40615-7
    }

    func testEAN13KnownEncoding() throws {
        let symbol = try Barcode.ean13("400638133393")
        XCTAssertEqual(symbol.data, "4006381333931")
        // First digit 4 sets the parity of the left half to L G L L G G.
        let expected = "101" + "0001101" + "0100111" + "0101111" + "0111101" + "0001001" + "0110011"
            + "01010" + "1000010" + "1000010" + "1000010" + "1110100" + "1000010" + "1100110" + "101"
        XCTAssertEqual(symbol.modules, modules(expected))
        XCTAssertEqual(symbol.modules.count, 95)
        XCTAssertEqual(try Barcode.ean13("4006381333931"), symbol, "the right check digit is accepted")
        XCTAssertThrowsError(try Barcode.ean13("4006381333932")) { error in
            XCTAssertEqual(error as? Barcode.Error, .invalid("“4006381333932” has the wrong check digit for EAN-13: the last digit should be 1."))
        }
        XCTAssertThrowsError(try Barcode.ean13("40063813"))
        XCTAssertThrowsError(try Barcode.ean13("40063813339A"))
    }

    func testUPCAAndEAN8() throws {
        let upc = try Barcode.upcA("03600029145")
        XCTAssertEqual(upc.data, "036000291452")
        XCTAssertEqual(upc.modules, try Barcode.ean13("0036000291452").modules, "UPC-A is EAN-13 with a leading zero")
        let ean8 = try Barcode.ean8("7351353")
        XCTAssertEqual(ean8.data, "73513537")
        let expected = "101" + "0111011" + "0111101" + "0110001" + "0011001" + "01010"
            + "1000010" + "1001110" + "1000010" + "1000100" + "101"
        XCTAssertEqual(ean8.modules, modules(expected))
        XCTAssertEqual(ean8.modules.count, 67)
    }

    func testCode128TablesAndValues() throws {
        XCTAssertEqual(Barcode.code128Widths.count, 107)
        for (i, w) in Barcode.code128Widths.enumerated() {
            XCTAssertEqual(w.compactMap(\.wholeNumberValue).reduce(0, +), i == 106 ? 13 : 11, "symbol \(i)")
        }
        XCTAssertEqual(Set(Barcode.code128Widths).count, 107)
        // Code set B, check = (104 + 1·48 + 2·42 + 3·42 + 4·17 + 5·18 + 6·19 + 7·35) mod 103 = 55.
        XCTAssertEqual(try Barcode.code128Values("PJJ123C"), [104, 48, 42, 42, 17, 18, 19, 35, 55])
        // All digits: code set C, two per symbol.
        XCTAssertEqual(try Barcode.code128Values("1234567890"), [105, 12, 34, 56, 78, 90, 85])
        // Text then a long number switches to C; an odd run keeps its first digit in B.
        let mixed = try Barcode.code128Values("AB12345")
        XCTAssertEqual(Array(mixed.prefix(6)), [104, 33, 34, 17, 99, 23])
        XCTAssertEqual(mixed[6], 45)
        // A control character switches to code set A.
        XCTAssertEqual(Array(try Barcode.code128Values("A\tB").prefix(5)), [104, 33, 101, 73, 34])
        XCTAssertThrowsError(try Barcode.code128Values("café"))

        let symbol = try Barcode.code128("PJJ123C")
        XCTAssertEqual(symbol.modules.count, 11 * 9 + 13)
        XCTAssertEqual(decode128(symbol.modules), [104, 48, 42, 42, 17, 18, 19, 35, 55, 106], "the bars read back as the same symbols")
    }

    /// Reads Code 128 bars back into symbol values with the table, as a scanner would.
    func decode128(_ modules: [Bool]) -> [Int] {
        var widths: [Int] = []
        var i = 0
        while i < modules.count {
            var j = i
            while j < modules.count, modules[j] == modules[i] { j += 1 }
            widths.append(j - i)
            i = j
        }
        var values: [Int] = []
        var k = 0
        while k + 6 <= widths.count {
            let six = widths[k..<(k + 6)].map(String.init).joined()
            if let v = Barcode.code128Widths.firstIndex(of: six) {
                values.append(v)
                k += 6
            } else if k + 7 <= widths.count, let v = Barcode.code128Widths.firstIndex(of: widths[k..<(k + 7)].map(String.init).joined()) {
                values.append(v)
                k += 7
            } else {
                return values
            }
        }
        if k < widths.count, let v = Barcode.code128Widths.firstIndex(of: widths[k...].map(String.init).joined()) { values.append(v) }
        return values
    }

    func testCode39() throws {
        XCTAssertEqual(Barcode.code39Patterns.count, 44)
        for (c, p) in Barcode.code39Patterns { XCTAssertEqual(p.filter { $0 == "1" }.count, 3, String(c)) }
        let a = try Barcode.code39("a")
        XCTAssertEqual(a.text, "*A*")
        XCTAssertEqual(a.modules.count, 3 * 15 + 2)
        // "*" then a gap then "A": * is n w n n w n w n n.
        XCTAssertEqual(Array(a.modules.prefix(16)), modules("1000101110111010"))
        // Check character: C O D E 3 9 = 12 + 24 + 13 + 14 + 3 + 9 = 75; 75 mod 43 = 32 = "W".
        XCTAssertEqual(try Barcode.code39("CODE39", checkDigit: true).data, "CODE39W")
        XCTAssertThrowsError(try Barcode.code39("é"))
    }

    func testSVGAndMatrix() throws {
        let symbol = try Barcode.ean8("7351353")
        let svg = Barcode.svg(symbol, moduleWidth: 4, height: 200, quietZone: 7, foreground: "#000000", background: "#FFFFFF", showText: true)
        let root = try XCTUnwrap(PackageXML.parse(svg), "SVG is well-formed")
        XCTAssertEqual(root.localName, "svg")
        XCTAssertEqual(root.attribute("width"), "324")
        XCTAssertTrue(svg.contains(">73513537</text>"))
        // 22 bars (runs of dark modules) in an EAN-8.
        XCTAssertEqual(svg.components(separatedBy: "M").count - 1, 22)

        let dark: [Bool] = [false, false, false, false,
                            false, true, false, false,
                            false, true, true, false,
                            false, false, false, false]
        let m = try XCTUnwrap(BarcodeMatrix.trimmed(dark: dark, width: 4, height: 4))
        XCTAssertEqual(m.width, 2)
        XCTAssertEqual(m.height, 2)
        XCTAssertEqual(m.dark, [true, false, true, true])
        XCTAssertNotNil(PackageXML.parse(m.svg(margin: 2, module: 3, foreground: "#000", background: nil)))
        XCTAssertNil(BarcodeMatrix.trimmed(dark: [false, false], width: 2, height: 1))
    }

    func testListsAndNames() throws {
        let csv = "Product,SKU\nTea,4006381333931\nCoffee,73513537\n,\n"
        let entries = try Barcode.entries(in: csv, fileExtension: "csv", onePerLine: true, baseName: "list")
        XCTAssertEqual(entries.map(\.payload), ["4006381333931", "73513537"])
        XCTAssertEqual(entries.map(\.name), ["Tea", "Coffee"])
        let plain = try Barcode.entries(in: "A-1\n\nB-2\n", fileExtension: "txt", onePerLine: true, baseName: "list")
        XCTAssertEqual(plain.map(\.payload), ["A-1", "B-2"])
        let typed = try Barcode.entries(in: "SHIP 42\n", fileExtension: Barcode.typedExtension, onePerLine: true, baseName: "SHIP 42")
        XCTAssertEqual(typed, [QRContent.Entry(payload: "SHIP 42", name: "SHIP 42")])
        XCTAssertEqual(Barcode.Symbology(name: "EAN-13"), .ean13)
        XCTAssertEqual(Barcode.Symbology(name: "upc"), .upca)
        XCTAssertNil(Barcode.Symbology(name: "qr"))
    }
}

final class Base64CodingTests: XCTestCase {
    let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52, 1, 2, 3, 4])

    func testDecodesEveryKindOfBase64() throws {
        let hello = Data("Hello, world!".utf8)
        XCTAssertEqual(Base64Coding.decode("SGVsbG8sIHdvcmxkIQ==")?.data, hello)
        XCTAssertEqual(Base64Coding.decode("SGVsbG8s\r\nIHdvcmxkIQ")?.data, hello, "line breaks and no padding")
        let bytes = Data([0xFB, 0xFF, 0xBF])
        XCTAssertEqual(Base64Coding.decode("-_-_")?.data, bytes, "URL-safe")
        XCTAssertEqual(Base64Coding.decode("+/+/")?.data, bytes)
        let uri = try XCTUnwrap(Base64Coding.decode("data:image/png;base64," + png.base64EncodedString()))
        XCTAssertEqual(uri.data, png)
        XCTAssertEqual(uri.mimeType, "image/png")
        XCTAssertEqual(Base64Coding.decode("data:text/plain,Hi%20there")?.data, Data("Hi there".utf8))
        XCTAssertNil(Base64Coding.decode("not base64!"))
        XCTAssertNil(Base64Coding.decode("AB=C"), "padding only at the end")
        XCTAssertNil(Base64Coding.decode("ABCDE"))
    }

    func testWorksOutTheDirection() {
        XCTAssertEqual(Base64Coding.direction(for: png, fileExtension: "png"), .encode)
        XCTAssertEqual(Base64Coding.direction(for: Data(png.base64EncodedString().utf8), fileExtension: "txt"), .decode)
        XCTAssertEqual(Base64Coding.direction(for: Data("Test".utf8), fileExtension: "txt"), .encode, "a word that happens to be Base64")
        XCTAssertEqual(Base64Coding.direction(for: Data("Test".utf8), fileExtension: "b64"), .decode)
        XCTAssertEqual(Base64Coding.direction(for: Data("Dear Sam, see you soon.".utf8), fileExtension: "txt"), .encode)
        let sentence = Data("The meeting moved to Thursday at ten.".utf8).base64EncodedString()
        XCTAssertEqual(Base64Coding.direction(for: Data(sentence.utf8), fileExtension: "txt"), .decode)
        XCTAssertEqual(Base64Coding.direction(for: Data(("data:image/png;base64," + png.base64EncodedString()).utf8), fileExtension: "txt"), .decode)
    }

    func testEncodes() {
        let data = Data((0..<200).map { UInt8($0) })
        let wrapped = Base64Coding.encode(data, lineLength: 76)
        let lines = wrapped.components(separatedBy: "\r\n")
        XCTAssertEqual(lines.dropLast().map(\.count), Array(repeating: 76, count: lines.count - 1))
        XCTAssertEqual(Base64Coding.decode(wrapped)?.data, data)
        let safe = Base64Coding.encode(data, urlSafe: true)
        XCTAssertFalse(safe.contains("+") || safe.contains("/") || safe.contains("="))
        XCTAssertEqual(Base64Coding.decode(safe)?.data, data)
        XCTAssertEqual(Base64Coding.dataURI(Data("hi".utf8), mimeType: "text/plain"), "data:text/plain;base64,aGk=")
        XCTAssertEqual(Base64Coding.fileType(of: png)?.ext, "png")
        XCTAssertEqual(Base64Coding.fileType(of: Data("%PDF-1.7".utf8))?.mime, "application/pdf")
        XCTAssertEqual(Base64Coding.fileType(of: Data([0xFF, 0xD8, 0xFF, 0xE0]))?.ext, "jpg")
        XCTAssertNil(Base64Coding.fileType(of: Data("plain words".utf8)))
        XCTAssertEqual(Base64Coding.fileExtension(forMIME: "image/svg+xml"), "svg")
        XCTAssertEqual(Base64Coding.mimeType(forExtension: "JPG"), "image/jpeg")
    }
}

final class TextStatsTests: XCTestCase {
    func testCountsAnEssay() {
        let text = "Hello world. This is a test!\n\nSecond paragraph here. Is it?\n"
        let s = TextStats.count(text)
        XCTAssertEqual(s.words, 11)
        XCTAssertEqual(s.sentences, 4)
        XCTAssertEqual(s.paragraphs, 2)
        XCTAssertEqual(s.lines, 2)
        XCTAssertEqual(s.characters, 28 + 29)
        XCTAssertEqual(s.charactersNoSpaces, 28 + 29 - 9)
        // Lines with no blank line between them are paragraphs of their own, as in Word.
        XCTAssertEqual(TextStats.count("One\nTwo\nThree").paragraphs, 3)
        XCTAssertEqual(TextStats.count("").words, 0)
        XCTAssertEqual(TextStats.count("").sentences, 0)
        XCTAssertEqual(TextStats.count("no full stop at the end").sentences, 1)
        XCTAssertEqual(TextStats.count("Dr. Who arrived... then left. OK?").sentences, 4, "the simple counter splits at every full stop")
        XCTAssertEqual(TextStats.count("Tokens from a tokenizer", words: 99, sentences: 7).words, 99)
    }

    func testTimesAndReports() {
        let s = TextStats(words: 2_380, characters: 14_000, charactersNoSpaces: 11_600, sentences: 120, paragraphs: 30, lines: 30)
        XCTAssertEqual(s.readingSeconds(), 600)
        XCTAssertEqual(TextStats.duration(s.readingSeconds()), "10 min")
        XCTAssertEqual(TextStats.duration(45), "45 sec")
        XCTAssertEqual(TextStats.duration(3_900), "1 hr 5 min")
        XCTAssertEqual(TextStats.number(12_345), "12,345")
        let report = s.report(name: "essay.docx")
        XCTAssertTrue(report.hasPrefix("essay.docx\n\nWords: 2,380\n"), report)
        XCTAssertTrue(report.contains("Reading time: 10 min (at 238 words a minute)"))
        XCTAssertEqual(s.csvRow(name: "essay.docx").count, TextStats.csvHeader.count)
        XCTAssertEqual(s.csvRow(name: "essay.docx")[7], "10.0")
        XCTAssertEqual((s + s).words, 4_760)
    }

    func testMarkdownBecomesPlainWords() {
        let md = """
        # Garden **Notes**

        Tomatoes need *full sun*. See [the guide](https://example.com/guide).

        - [x] Water daily
        1. Feed weekly

        ![Chart](chart.png)

        ```
        let x = 1
        ```

        | Plant | Days |
        |---|---|
        | Tomato | 70 |
        """
        let plain = TextStats.plainMarkdown(md)
        XCTAssertTrue(plain.contains("Garden Notes"), plain)
        XCTAssertTrue(plain.contains("Tomatoes need full sun. See the guide."), plain)
        XCTAssertFalse(plain.contains("https://"))
        XCTAssertFalse(plain.contains("#"))
        XCTAssertFalse(plain.contains("```"))
        XCTAssertTrue(plain.contains("Water daily"))
        XCTAssertFalse(plain.contains("[x]"))
        XCTAssertEqual(TextStats.count(plain).words, TextStats.simpleWords("Garden Notes Tomatoes need full sun. See the guide. Water daily Feed weekly Chart let x = 1 Plant Days Tomato 70"))
    }
}

final class DOCXWriterTests: XCTestCase {
    let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0])

    func document() -> DOCXDocument {
        DOCXDocument(blocks: [
            .heading(1, [MarkdownRun("Quarterly Report")]),
            .paragraph([MarkdownRun("Sales were "), MarkdownRun("strong", bold: true), MarkdownRun(", see "),
                        MarkdownRun("the site", link: "https://example.com/?a=1&b=2"), MarkdownRun(".")], .left),
            .paragraph([MarkdownRun("Centred line\u{0001}")], .center),
            .listItem(ordered: false, depth: 0, [MarkdownRun("First point")]),
            .listItem(ordered: false, depth: 1, [MarkdownRun("Inner point")]),
            .listItem(ordered: true, depth: 0, [MarkdownRun("Step one")]),
            .listItem(ordered: true, depth: 0, [MarkdownRun("Step two")]),
            .heading(2, [MarkdownRun("Data")]),
            .table([[[MarkdownRun("Name")], [MarkdownRun("Age")]], [[MarkdownRun("Ann")], [MarkdownRun("41")]]]),
            .picture(0, width: 200, height: 100),
            .pageBreak,
            .code("let x = 1\nprint(x)"),
            .listItem(ordered: true, depth: 0, [MarkdownRun("Again one")]),
        ], pictures: [DOCXPicture(data: png, ext: "PNG")], title: "Report & more", pageWidth: 612, pageHeight: 792, margin: 72, bodySize: 10)
    }

    func testWritesAValidWordPackage() throws {
        let data = try DOCXWriter.package(document(), created: Date(timeIntervalSince1970: 1_800_000_000))
        let zip = try PackageZipReader(data: data)
        for part in ["[Content_Types].xml", "_rels/.rels", "word/document.xml", "word/styles.xml", "word/numbering.xml",
                     "word/_rels/document.xml.rels", "docProps/core.xml", "docProps/app.xml", "word/media/image1.png"] {
            XCTAssertTrue(zip.contains(part), part)
        }
        for entry in zip.entries where entry.name.hasSuffix(".xml") || entry.name.hasSuffix(".rels") {
            XCTAssertNotNil(PackageXML.parse(try zip.data(for: entry)), "\(entry.name) is well-formed")
        }
        XCTAssertEqual(try zip.data(named: "word/media/image1.png"), png)

        let types = String(decoding: try XCTUnwrap(try zip.data(named: "[Content_Types].xml")), as: UTF8.self)
        XCTAssertTrue(types.contains("Extension=\"png\" ContentType=\"image/png\""))
        XCTAssertTrue(types.contains("/word/document.xml"))

        // Every picture and link the document points at has its relationship.
        let body = String(decoding: try XCTUnwrap(try zip.data(named: "word/document.xml")), as: UTF8.self)
        let rels = try XCTUnwrap(PackageXML.parse(try XCTUnwrap(try zip.data(named: "word/_rels/document.xml.rels"))))
        let ids = Set(rels.all("Relationship").compactMap { $0.attribute("Id") })
        for pattern in ["r:embed=\"", "r:id=\""] {
            for piece in body.components(separatedBy: pattern).dropFirst() {
                let id = String(piece.prefix { $0 != "\"" })
                XCTAssertTrue(ids.contains(id), "\(id) has no relationship")
            }
        }
        let image = try XCTUnwrap(rels.all("Relationship").first { $0.attribute("Id") == "rIdImage1" })
        XCTAssertEqual(image.attribute("Target"), "media/image1.png")
        let link = try XCTUnwrap(rels.all("Relationship").first { ($0.attribute("Type") ?? "").hasSuffix("/hyperlink") })
        XCTAssertEqual(link.attribute("Target"), "https://example.com/?a=1&b=2")
        XCTAssertEqual(link.attribute("TargetMode"), "External")

        XCTAssertTrue(body.contains("<w:pgSz w:w=\"12240\" w:h=\"15840\"/>"), "Letter in twentieths of a point")
        XCTAssertTrue(body.contains("<wp:extent cx=\"2540000\" cy=\"1270000\"/>"), "200 × 100 pt in EMU")
        XCTAssertTrue(body.contains("<w:br w:type=\"page\"/>"))
        XCTAssertTrue(body.contains("<w:jc w:val=\"center\"/>"))
        XCTAssertFalse(body.contains("\u{0001}"), "characters XML can't hold are left out")
        // Each numbered list restarts: two lists, two numbering instances.
        XCTAssertTrue(body.contains("<w:numId w:val=\"2\"/>"))
        XCTAssertTrue(body.contains("<w:numId w:val=\"3\"/>"))
        let numbering = String(decoding: try XCTUnwrap(try zip.data(named: "word/numbering.xml")), as: UTF8.self)
        XCTAssertTrue(numbering.contains("<w:num w:numId=\"3\">"))
        let core = String(decoding: try XCTUnwrap(try zip.data(named: "docProps/core.xml")), as: UTF8.self)
        XCTAssertTrue(core.contains("<dc:title>Report &amp; more</dc:title>"))
        XCTAssertTrue(core.contains("2027-01-15T08:00:00Z"))
        let styles = String(decoding: try XCTUnwrap(try zip.data(named: "word/styles.xml")), as: UTF8.self)
        XCTAssertTrue(styles.contains("<w:sz w:val=\"20\"/>"), "10 pt body text")
    }

    func testWordReadsItBack() throws {
        let zip = try PackageZipReader(data: try DOCXWriter.package(document()))
        let result = try DOCXMarkdown.read(zip)
        XCTAssertEqual(result.pictures, 1)
        XCTAssertEqual(result.title, "Report & more")
        let md = MarkdownWriter.markdown(result.blocks)
        XCTAssertTrue(md.contains("# Quarterly Report"), md)
        XCTAssertTrue(md.contains("## Data"), md)
        XCTAssertTrue(md.contains("Sales were **strong**, see [the site]("), md)
        XCTAssertTrue(md.contains("- First point"), md)
        XCTAssertTrue(md.contains("1. Step one"), md)
        XCTAssertTrue(md.contains("| Ann | 41 |"), md)
        XCTAssertTrue(md.contains("let x = 1\nprint(x)"), md)
    }

    func testAnEmptyDocumentIsStillValid() throws {
        let zip = try PackageZipReader(data: try DOCXWriter.package(DOCXDocument(blocks: [])))
        let body = try XCTUnwrap(try zip.data(named: "word/document.xml"))
        XCTAssertNotNil(PackageXML.parse(body))
        XCTAssertFalse(zip.contains("word/media/image1.png"))
        XCTAssertEqual(DOCXWriter.xmlText("a<b>&\u{0008}\tc"), "a&lt;b&gt;&amp;\tc")
    }
}

final class PDFWordLayoutTests: XCTestCase {
    func line(_ text: String, page: Int = 0, top: Double, size: Double = 11, x: Double = 72, right: Double? = nil,
              bold: Bool = false) -> PDFWordLine {
        let r = right ?? x + Double(text.count) * size * 0.5
        return PDFWordLine(cells: [PDFTextCell(x: x, right: r, runs: [MarkdownRun(text, bold: bold)])], page: page, top: top,
                           bottom: top + size, pageWidth: 612, pageHeight: 792, fontSize: size, bold: bold)
    }

    func row(_ cells: [(String, Double)], top: Double, page: Int = 0) -> PDFWordLine {
        PDFWordLine(cells: cells.map { PDFTextCell(x: $0.1, right: $0.1 + Double($0.0.count) * 5, runs: [MarkdownRun($0.0)]) },
                    page: page, top: top, bottom: top + 11, pageWidth: 612, pageHeight: 792, fontSize: 11)
    }

    func testParagraphsHeadingsTablesAndPictures() {
        let lines = [
            line("Invoice 2041", top: 60, size: 22),
            line("Thanks for your order. Everything below was", top: 100),
            line("shipped on Monday.", top: 113),
            row([("Item", 72), ("Qty", 300), ("Price", 450)], top: 150),
            row([("Tea", 72), ("2", 300), ("4.00", 450)], top: 165),
            row([("Coffee beans", 72), ("1", 300), ("12.50", 450)], top: 180),
            line("• Pay within 30 days", top: 220),
            line("• Keep this for your records", top: 235),
            line("Total due", top: 300, x: 270, right: 342),
        ]
        let picture = PDFWordPicture(page: 0, top: 260, left: 72, width: 900, height: 300, index: 0)
        let result = PDFWordLayout.layout(lines, pictures: [picture], textWidth: 468)
        XCTAssertEqual(result.headings, 1)
        XCTAssertEqual(result.tables, 1)
        XCTAssertEqual(result.pictures, 1)
        XCTAssertEqual(result.bodySize, 11)
        guard result.blocks.count == 7 else { return XCTFail("\(result.blocks)") }
        XCTAssertEqual(result.blocks[0], .heading(1, [MarkdownRun("Invoice 2041")]))
        XCTAssertEqual(result.blocks[1], .paragraph([MarkdownRun("Thanks for your order. Everything below was"), MarkdownRun(" "),
                                                    MarkdownRun("shipped on Monday.")], .left))
        XCTAssertEqual(result.blocks[2], .table([
            [[MarkdownRun("Item")], [MarkdownRun("Qty")], [MarkdownRun("Price")]],
            [[MarkdownRun("Tea")], [MarkdownRun("2")], [MarkdownRun("4.00")]],
            [[MarkdownRun("Coffee beans")], [MarkdownRun("1")], [MarkdownRun("12.50")]],
        ]))
        XCTAssertEqual(result.blocks[3], .listItem(ordered: false, depth: 0, [MarkdownRun("Pay within 30 days")]))
        XCTAssertEqual(result.blocks[4], .listItem(ordered: false, depth: 0, [MarkdownRun("Keep this for your records")]))
        // A picture wider than the text is scaled down to fit, keeping its shape.
        XCTAssertEqual(result.blocks[5], .picture(0, width: 468, height: 156))
        XCTAssertEqual(result.blocks[6], .paragraph([MarkdownRun("Total due")], .center))

        let textOnly = PDFWordLayout.layout(lines, pictures: [picture], textWidth: 468, options: .init(pictures: false, tables: false))
        XCTAssertEqual(textOnly.pictures, 0)
        XCTAssertEqual(textOnly.tables, 0)
        XCTAssertTrue(textOnly.blocks.contains(.paragraph([MarkdownRun("Tea"), MarkdownRun(" "), MarkdownRun("2"), MarkdownRun(" "), MarkdownRun("4.00")], .left))
            || textOnly.blocks.contains { if case .paragraph(let runs, _) = $0 { return runs.map(\.text).joined().contains("Tea 2 4.00") } else { return false } })
    }

    func testPageBreaksAndFlowingText() {
        let lines = [
            line("The first page ends in the middle of a", top: 700),
            line("Page 1 of 2", top: 760),
            line("sentence that carries on here.", page: 1, top: 72),
            line("Page 2 of 2", page: 1, top: 760),
        ]
        let flowing = PDFWordLayout.layout(lines, pictures: [], textWidth: 468)
        XCTAssertEqual(flowing.blocks, [.paragraph([MarkdownRun("The first page ends in the middle of a"), MarkdownRun(" "),
                                                   MarkdownRun("sentence that carries on here.")], .left)])
        let paged = PDFWordLayout.layout(lines, pictures: [], textWidth: 468, options: .init(keepPageBreaks: true))
        XCTAssertEqual(paged.blocks.count, 3)
        XCTAssertEqual(paged.blocks[1], .pageBreak)
    }

    func testProseInTwoColumnsIsReadColumnByColumn() {
        let left = "Left column text that runs long enough to be prose number "
        let right = "Right column text that runs long enough to be prose number "
        let lines = (0..<3).map { i in row([(left + "\(i)", 72), (right + "\(i)", 320)], top: 100 + Double(i) * 13) }
        let result = PDFWordLayout.layout(lines, pictures: [], textWidth: 468)
        XCTAssertEqual(result.tables, 0)
        let text = result.blocks.map { block -> String in
            if case .paragraph(let runs, _) = block { return runs.map(\.text).joined() }
            return ""
        }.joined(separator: "|")
        let firstRight = text.range(of: "Right column")!.lowerBound
        XCTAssertLessThan(text.range(of: left + "2")!.lowerBound, firstRight, "the whole left column comes first: \(text)")
    }

    func testCellsAndRows() {
        func chars(_ s: String, from x: Double) -> [(text: String, left: Double, right: Double)] {
            s.enumerated().map { (String($0.element), x + Double($0.offset) * 6, x + Double($0.offset) * 6 + 5) }
        }
        let cells = PDFWordLayout.cells(chars("Tea  2", from: 72) + chars("4.00", from: 400), gap: 20)
        XCTAssertEqual(cells.map(\.text), ["Tea  2", "4.00"])
        XCTAssertEqual(cells[1].x, 400)
        XCTAssertEqual(cells[0].right, 72 + 5 * 6 + 5)
        XCTAssertEqual(PDFWordLayout.cells(chars("one line of text", from: 72), gap: 20).count, 1)

        let pieces = [row([("Qty", 300)], top: 150.5), row([("Item", 72)], top: 150), row([("Tea", 72)], top: 170)]
        let rows = PDFWordLayout.rows(pieces)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].cells.map(\.text), ["Item", "Qty"])
        XCTAssertEqual(rows[1].text, "Tea")

        // Cells PDFKit gave as lines of their own, one after another, join their row; a line
        // further down, or one starting to the left, doesn't.
        let split = [row([("Item", 72)], top: 150), row([("Qty", 300)], top: 150), row([("Price", 450)], top: 150),
                     row([("Tea", 72)], top: 165), row([("Below", 400)], top: 180)]
        XCTAssertEqual(PDFWordLayout.trimmed([MarkdownRun(" "), MarkdownRun(" North", bold: true), MarkdownRun("ern "), MarkdownRun("\t")]),
                       [MarkdownRun("North", bold: true), MarkdownRun("ern")])
        let joined = PDFWordLayout.joinSameRow(split)
        XCTAssertEqual(joined.map { $0.cells.map(\.text) }, [["Item", "Qty", "Price"], ["Tea"], ["Below"]])
    }
}

final class TablePagesTests: XCTestCase {
    func testColumnWidthsShareTheSpace() {
        XCTAssertEqual(TablePages.columnWidths(natural: [50, 80], available: 500), [50, 80])
        XCTAssertEqual(TablePages.columnWidths(natural: [50, 400, 600], available: 500), [50, 225, 225])
        XCTAssertEqual(TablePages.columnWidths(natural: [10], available: 500, minimum: 24), [24])
        XCTAssertTrue(TablePages.columnWidths(natural: [], available: 500).isEmpty)
        XCTAssertTrue(TablePages.prefersLandscape(natural: Array(repeating: 120, count: 6), portraitWidth: 523))
        XCTAssertFalse(TablePages.prefersLandscape(natural: [120, 120], portraitWidth: 523))
    }

    func testRowsSplitIntoPages() {
        XCTAssertEqual(TablePages.pages(rowHeights: Array(repeating: 20, count: 10), headerHeight: 20, available: 100), [0..<4, 4..<8, 8..<10])
        XCTAssertEqual(TablePages.pages(rowHeights: [500, 10], headerHeight: 20, available: 100), [0..<1, 1..<2], "a tall row gets its own page")
        XCTAssertEqual(TablePages.pages(rowHeights: [], headerHeight: 20, available: 100), [0..<0])
    }
}

final class OfficeExportTests: XCTestCase {
    func testOfficeFilesFindTheirApp() {
        XCTAssertEqual(IWorkExport.app(forOfficeExtension: "PPTX"), .keynote)
        XCTAssertEqual(IWorkExport.app(forOfficeExtension: "ppt"), .keynote)
        XCTAssertEqual(IWorkExport.app(forOfficeExtension: "xlsx"), .numbers)
        XCTAssertEqual(IWorkExport.app(forOfficeExtension: "csv"), .numbers)
        XCTAssertNil(IWorkExport.app(forOfficeExtension: "docx"))
    }

    func testExportOptionsGoInTheScript() {
        let script = IWorkExport.script(app: .keynote, exportFormat: "PDF", properties: "{export style:SlideWithNotes}")
        XCTAssertTrue(script.contains("export theDoc to outFile as PDF with properties {export style:SlideWithNotes}"), script)
        XCTAssertTrue(IWorkExport.script(app: .numbers, exportFormat: "PDF").contains("export theDoc to outFile as PDF\n"))
        XCTAssertTrue(IWorkExport.isScriptError("syntax error: Expected end of line but found property. (-2741)"))
        XCTAssertFalse(IWorkExport.isScriptError("execution error: Not authorized to send Apple events to Keynote. (-1743)"))
    }
}
