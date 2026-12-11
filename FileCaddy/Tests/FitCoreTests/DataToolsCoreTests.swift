import Foundation
import XCTest
@testable import FitCore

/// The engines behind the data tools: ZIP and inflate, Excel workbooks, JSON, YAML, XML, property
/// lists, CSV split and clean-up, the large-CSV index and vCards. Plain Foundation, so these run on
/// Linux too.
final class DataToolsCoreTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("data-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func file(_ name: String, _ text: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    func hex(_ s: String) -> [UInt8] {
        var out: [UInt8] = []
        var i = s.startIndex
        while i < s.endIndex {
            let j = s.index(i, offsetBy: 2)
            out.append(UInt8(s[i..<j], radix: 16)!)
            i = j
        }
        return out
    }

    // MARK: ZIP and inflate

    func testInflateStoredFixedAndDynamicBlocks() throws {
        // Made with Python's zlib (raw deflate, wbits -15).
        XCTAssertEqual(try XLSXInflate.inflate([1, 3, 0, 252, 255, 97, 98, 99]), Array("abc".utf8))
        XCTAssertEqual(try XLSXInflate.inflate([203, 72, 205, 201, 201, 87, 200, 64, 39, 1]), Array("hello hello hello hello".utf8))
        let expected = (0..<60).map { i in "Row \(i), name \(i * 7 % 13), value \(i * i % 97)\n" }.joined()
        let dynamic = hex("75d4bb7103310c04d0dc55a80007871f49b4a10e1c38f327b2ddbee5c3f282c53892662912c02347f7cf9fdbf17cfb78797ffdfbfc7e79fb7a7c79ba3f62413c772c67ac8865c77ec68678ed38cfd811eb75c838f3409e3bd738f381dc766ef5fbb9ab5e4d7a155858f09d8fea27f786abcf55fdcb1e37ae1295ef79e5ea55eb28d9238fabf6ac0563b9a9b5e06c873c18cfd0d460be811d9301b3a064b1a0618e64c259f7a94733942aa2c2885167a936c5acfb5063452f2cf5c6987838d11851653063e2acc98c8151163baecab33196961dcca8758526ccb8ea2853660c3c746b8c5a8ce6ccb8ea8d5a34c6512636da6344c3b3310ab62c665c752596cc386ac10f66f49ad1a53dc79ac4951d053b8c1d51c29931eb6e3d9871d5803e1ae3c45fc664c6892dab314e544966c4421c8d1187853023ca8732233a0e6346cc18ce8cf88f8b7f1463b022dc6332236e2a1633e26e231be3e339fc02")
        XCTAssertEqual(String(decoding: try XLSXInflate.inflate(dynamic, expectedSize: expected.utf8.count), as: UTF8.self), expected)
        XCTAssertEqual(String(decoding: try XLSXInflate.inflateSwift(dynamic), as: UTF8.self), expected, "the pure Swift decoder")
        XCTAssertThrowsError(try XLSXInflate.inflateSwift([0xFF, 0xFF, 0xFF]))
    }

    func testZipRoundTrip() throws {
        var writer = XLSXZip.Writer(date: Date(timeIntervalSince1970: 1_700_000_000))
        let big = String(repeating: "Lots of repeated text. ", count: 400)
        writer.add("a.txt", Data("hello".utf8))
        writer.add("folder/big.txt", Data(big.utf8))
        writer.add("café.txt", Data("ü".utf8))
        let zip = writer.finish()
        let reader = try XLSXZip.Reader(zip)
        XCTAssertEqual(reader.entries.map(\.name), ["a.txt", "folder/big.txt", "café.txt"])
        XCTAssertEqual(String(decoding: try reader.read("a.txt"), as: UTF8.self), "hello")
        XCTAssertEqual(String(decoding: try reader.read("folder/big.txt"), as: UTF8.self), big)
        XCTAssertEqual(String(decoding: try reader.read("café.txt"), as: UTF8.self), "ü")
        XCTAssertFalse(reader.contains("missing.txt"))
        XCTAssertThrowsError(try XLSXZip.Reader(Data("not a zip at all".utf8)))
        XCTAssertEqual(XLSXZip.crc32(Array("123456789".utf8)), 0xCBF4_3926)
    }

    // MARK: Excel

    func testWorkbookWriteThenRead() throws {
        let rows = [["Name", "Code", "Price", "Note"],
                    ["Café", "007", "12.5", "a, \"quoted\" <tag> & more"],
                    ["Ann", "1234567890123456789", "-3", "x"],
                    ["", "", "", "last"]]
        let data = try XLSXWorkbook.write([XLSXWorkbook.Sheet(name: "Prices", rows: rows),
                                           XLSXWorkbook.Sheet(name: "Prices", rows: [["x"]])])
        XCTAssertTrue(XLSXWorkbook.isWorkbook(data))
        let sheets = try XLSXWorkbook.read(data)
        XCTAssertEqual(sheets.count, 2)
        XCTAssertEqual(sheets[0].name, "Prices")
        XCTAssertNotEqual(sheets[1].name, "Prices", "sheet names are made unique")
        XCTAssertEqual(sheets[0].rows, rows)
        XCTAssertEqual(sheets[1].rows, [["x"]])

        let zip = try XLSXZip.Reader(data)
        let sheetXML = String(decoding: try zip.read("xl/worksheets/sheet1.xml"), as: UTF8.self)
        XCTAssertTrue(sheetXML.contains("<v>12.5</v>"), "numbers stored as numbers")
        XCTAssertFalse(sheetXML.contains("<v>007</v>"), "leading zeros stay text")
        XCTAssertTrue(XLSXWorkbook.looksLikeNumber("12.5"))
        XCTAssertFalse(XLSXWorkbook.looksLikeNumber("007"))
        XCTAssertFalse(XLSXWorkbook.looksLikeNumber("1234567890123456789"))
    }

    func testWorkbookReadsDatesSharedAndInlineStrings() throws {
        var w = XLSXZip.Writer()
        w.add("[Content_Types].xml", Data("<Types/>".utf8))
        w.add("_rels/.rels", Data("""
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>\
        </Relationships>
        """.utf8))
        w.add("xl/workbook.xml", Data("""
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">\
        <sheets><sheet name="Data" sheetId="1" r:id="rId1"/></sheets></workbook>
        """.utf8))
        w.add("xl/_rels/workbook.xml.rels", Data("""
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/data.xml"/>\
        <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" Target="sharedStrings.xml"/>\
        <Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>\
        </Relationships>
        """.utf8))
        w.add("xl/sharedStrings.xml", Data("""
        <sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><si><t>When</t></si>\
        <si><r><t>Rich </t></r><r><t>text</t></r><rPh><t>ignored</t></rPh></si></sst>
        """.utf8))
        w.add("xl/styles.xml", Data("""
        <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">\
        <numFmts count="1"><numFmt numFmtId="164" formatCode="dd/mm/yyyy hh:mm"/></numFmts>\
        <cellXfs count="3"><xf numFmtId="0"/><xf numFmtId="14"/><xf numFmtId="164"/></cellXfs></styleSheet>
        """.utf8))
        w.add("xl/worksheets/data.xml", Data("""
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>\
        <row r="1"><c r="A1" t="s"><v>0</v></c><c r="C1" t="s"><v>1</v></c></row>\
        <row r="2"><c r="A2" s="1"><v>45383</v></c><c r="B2" s="2"><v>45383.5</v></c><c r="C2" t="inlineStr"><is><t>inline</t></is></c></row>\
        <row r="3"><c r="A3" t="b"><v>1</v></c><c r="B3"><f>1+1</f><v>2</v></c><c r="C3"><v>0.10000000000000001</v></c></row>\
        </sheetData></worksheet>
        """.utf8))
        let sheets = try XLSXWorkbook.read(w.finish())
        XCTAssertEqual(sheets.map(\.name), ["Data"])
        XCTAssertEqual(sheets[0].rows, [["When", "", "Rich text"],
                                         ["2024-04-01", "2024-04-01 12:00:00", "inline"],
                                         ["TRUE", "2", "0.1"]])
    }

    func testWorkbookHelpers() {
        XCTAssertEqual(XLSXWorkbook.columnIndex("B12"), 1)
        XCTAssertEqual(XLSXWorkbook.columnIndex("AA1"), 26)
        XCTAssertEqual(XLSXWorkbook.columnName(0), "A")
        XCTAssertEqual(XLSXWorkbook.columnName(27), "AB")
        XCTAssertEqual(XLSXWorkbook.dateText(serial: 1, date1904: false), "1900-01-01")
        XCTAssertEqual(XLSXWorkbook.dateText(serial: 61, date1904: false), "1900-03-01")
        XCTAssertEqual(XLSXWorkbook.dateText(serial: 0.75, date1904: false), "18:00:00")
        XCTAssertEqual(XLSXWorkbook.dateText(serial: 0, date1904: true), "00:00:00")
        XCTAssertTrue(XLSXWorkbook.isDateFormat("yyyy-mm-dd"))
        XCTAssertTrue(XLSXWorkbook.isDateFormat("[h]:mm"))
        XCTAssertFalse(XLSXWorkbook.isDateFormat("0.00"))
        XCTAssertFalse(XLSXWorkbook.isDateFormat("#,##0 \"days\""))
        XCTAssertThrowsError(try XLSXWorkbook.read(Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1, 0, 0])))
    }

    // MARK: JSON

    func testJSONKeepsOrderAndNumbers() throws {
        let node = try JSONText.parse(#"{"b": 1.50, "a": [true, null, "x\né"], "c": {}}"#)
        XCTAssertEqual(JSONText.format(node, indent: nil), #"{"b":1.50,"a":[true,null,"x\né"],"c":{}}"#)
        XCTAssertEqual(JSONText.format(node, indent: nil, sortKeys: true), #"{"a":[true,null,"x\né"],"b":1.50,"c":{}}"#)
        XCTAssertEqual(JSONText.format(node), """
        {
          "b": 1.50,
          "a": [
            true,
            null,
            "x\\né"
          ],
          "c": {}
        }

        """)
        let report = try JSONText.parseReport(Data(#"{"a":1,"a":2}"#.utf8))
        XCTAssertEqual(report.duplicateKeys, ["a"])
        // A byte order mark is fine.
        XCTAssertEqual(try JSONText.parse(Data([0xEF, 0xBB, 0xBF]) + Data("[1]".utf8)), .array([.number("1")]))
    }

    func testJSONErrorsSayWhere() {
        func error(_ text: String) -> DataFormatError? {
            do { _ = try JSONText.parse(text); return nil } catch { return error as? DataFormatError }
        }
        let comma = error("{\n  \"a\": 1,\n  \"b\": 2,\n}")
        XCTAssertEqual(comma?.line, 4)
        XCTAssertEqual(comma?.column, 1)
        let quote = error("{'a': 1}")
        XCTAssertEqual(quote?.line, 1)
        XCTAssertEqual(quote?.column, 2)
        XCTAssertNotNil(error("[1, 2"))
        XCTAssertNotNil(error("[01]"))
        XCTAssertNotNil(error("{} extra"))
        XCTAssertNotNil(error(""))
        XCTAssertTrue(comma?.description.hasPrefix("Line 4, column 1") ?? false, comma?.description ?? "")
    }

    // MARK: YAML

    func testYAMLRoundTrip() throws {
        let json = """
        {"name": "FileCaddy", "version": 1.1, "ok": true, "none": null, "empty": "", "flags": ["yes", "no", "07", "1.0", "2024-01-02"],
         "nested": {"list": [{"a": 1, "b": "two\\nlines"}, [1, 2]], "colon": "a: b", "hash": "x #y", "lead": " space"},
         "emptyList": [], "emptyMap": {}}
        """
        let node = try JSONText.parse(json)
        let yaml = YAMLText.format(node)
        XCTAssertEqual(try YAMLText.parse(yaml), node, yaml)
        XCTAssertTrue(yaml.contains("name: FileCaddy"), yaml)
        XCTAssertTrue(yaml.contains("\"yes\""), "strings YAML would read as booleans are quoted: \(yaml)")
    }

    func testYAMLParsesCommonFiles() throws {
        let text = """
        # A config file
        name: My app   # trailing comment
        version: 2
        enabled: true
        ratio: .5
        tags: [a, "b c", 3]
        owner: {name: Ann, email: "ann@x.com"}
        servers:
          - host: one.example.com
            port: 8080
          - host: two.example.com
            port: 8081
        notes: |
          Line one
          Line two
        folded: >
          one
          two
        quoted: 'it''s'
        empty:
        """
        let node = try YAMLText.parse(text)
        XCTAssertEqual(JSONText.format(node, indent: nil), #"{"name":"My app","version":2,"enabled":true,"ratio":0.5,"tags":["a","b c",3],"owner":{"name":"Ann","email":"ann@x.com"},"servers":[{"host":"one.example.com","port":8080},{"host":"two.example.com","port":8081}],"notes":"Line one\nLine two\n","folded":"one two\n","quoted":"it's","empty":null}"#)
        XCTAssertThrowsError(try YAMLText.parse("a: [1, 2\nb: 3"))
        XCTAssertThrowsError(try YAMLText.parse("base: &x 1\nother: *x"), "anchors are refused, not misread")
    }

    // MARK: XML, property lists, CSV

    func testXMLToTreeAndBack() throws {
        let xml = """
        <?xml version="1.0"?><library name="Home"><book id="1"><title>Emma</title></book><book id="2"><title>Persuasion</title></book><note>Hi <b>there</b></note></library>
        """
        let node = try DataConvert.read(Data(xml.utf8), as: .xml)
        let json = JSONText.format(node, indent: nil)
        XCTAssertEqual(json, ##"{"library":{"@name":"Home","book":[{"@id":"1","title":"Emma"},{"@id":"2","title":"Persuasion"}],"note":{"b":"there","#text":"Hi"}}}"##)
        var notes: [String] = []
        let back = try DataConvert.write(node, as: .xml, notes: &notes)
        XCTAssertEqual(try DataConvert.read(back, as: .xml), node)
        XCTAssertThrowsError(try DataConvert.read(Data("<a><b></a>".utf8), as: .xml))
    }

    func testPlistRoundTripKeepsOrderAndTypes() throws {
        let node = try JSONText.parse(#"{"zeta": 1, "alpha": [true, 2.5, "x"], "inner": {"b": "c"}}"#)
        for binary in [false, true] {
            var notes: [String] = []
            var o = DataConvert.Options()
            o.binaryPlist = binary
            let data = try DataConvert.write(node, as: .plist, options: o, notes: &notes)
            let back = try DataConvert.read(data, as: .plist)
            if binary {
                // Binary plists don't keep key order.
                XCTAssertEqual(JSONText.format(back, indent: nil, sortKeys: true), JSONText.format(node, indent: nil, sortKeys: true))
            } else {
                XCTAssertEqual(back, node)
            }
        }
        var notes: [String] = []
        let withNull = try DataConvert.write(try JSONText.parse(#"{"a": null}"#), as: .plist, notes: &notes)
        XCTAssertFalse(withNull.isEmpty)
        XCTAssertFalse(notes.isEmpty, "a null can't be stored and says so")
    }

    func testCSVTreeConversions() throws {
        let node = try JSONText.parse(#"[{"name": "Ann", "age": 31, "address": {"city": "Leeds"}}, {"name": "Bo", "tags": [1, 2]}]"#)
        let rows = CSVData.rows(from: node)
        XCTAssertTrue(rows.flattened)
        XCTAssertEqual(rows.table, [["name", "age", "address.city", "tags.0", "tags.1"], ["Ann", "31", "Leeds", "", ""], ["Bo", "", "", "1", "2"]])
        let wrapped = try JSONText.parse(#"{"users": [{"a": 1}, {"a": 2}]}"#)
        XCTAssertEqual(CSVData.rows(from: wrapped).table, [["a"], ["1"], ["2"]])
        let typed = CSVData.node(from: [["n", "flag", "code"], ["12", "TRUE", "007"]], header: true, detectTypes: true)
        XCTAssertEqual(JSONText.format(typed, indent: nil), #"[{"n":12,"flag":true,"code":"007"}]"#)
    }

    // MARK: Split CSV

    func testSplitByRowsPartsSizeAndColumn() throws {
        let rows = (1...10).map { "\($0),\($0 % 3 == 0 ? "North" : "South"),\"note \($0)\nline\"" }
        let input = try file("big.csv", "id,region,note\r\n" + rows.joined(separator: "\r\n") + "\r\n")

        func outFolder(_ name: String) throws -> URL {
            let d = dir.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            return d
        }
        let byRows = try CSVSplit.split(input, into: try outFolder("rows"), base: "big", ext: "csv", mode: .rows(4), header: true)
        XCTAssertEqual(byRows.files.map(\.lastPathComponent), ["big-1.csv", "big-2.csv", "big-3.csv"])
        XCTAssertEqual(byRows.dataRows, 10)
        let first = CSV.records(String(decoding: try Data(contentsOf: byRows.files[0]), as: UTF8.self), delimiter: ",")
        XCTAssertEqual(first.count, 5)
        XCTAssertEqual(first[0], ["id", "region", "note"])
        XCTAssertEqual(first[1], ["1", "South", "note 1\nline"])

        let parts = try CSVSplit.split(input, into: try outFolder("parts"), base: "big", ext: "csv", mode: .parts(3), header: true)
        let counts = try parts.files.map { CSV.records(String(decoding: try Data(contentsOf: $0), as: UTF8.self), delimiter: ",").count - 1 }
        XCTAssertEqual(counts, [4, 3, 3])

        let byColumn = try CSVSplit.split(input, into: try outFolder("col"), base: "big", ext: "csv", mode: .column("Region"), header: true)
        XCTAssertEqual(Set(byColumn.files.map(\.lastPathComponent)), ["big-North.csv", "big-South.csv"])

        let bySize = try CSVSplit.split(input, into: try outFolder("size"), base: "big", ext: "csv", mode: .size(80), header: true)
        XCTAssertGreaterThan(bySize.files.count, 2)
        XCTAssertEqual(bySize.files.first?.lastPathComponent.hasSuffix("-01.csv") ?? false, bySize.files.count >= 10)
        let total = try bySize.files.reduce(0) { n, url in
            n + CSV.records(String(decoding: try Data(contentsOf: url), as: UTF8.self), delimiter: ",").count - 1
        }
        XCTAssertEqual(total, 10)

        XCTAssertThrowsError(try CSVSplit.split(input, into: try outFolder("bad"), base: "big", ext: "csv", mode: .column("Nope"), header: true))
    }

    // MARK: Clean Up CSV

    func testCleanUpRows() {
        var rows = [["Name ", " City", ""],
                    ["  CafÃ© Rouge ", "Paris", ""],
                    ["", " ", ""],
                    ["Café Rouge", "Paris"],
                    ["Bo", "Leeds", "x"]]
        var o = CSVCleanup.Options()
        o.removeEmptyColumns = false
        let report = CSVCleanup.clean(&rows, header: true, options: o)
        XCTAssertEqual(rows, [["Name", "City", "Column 3"], ["Café Rouge", "Paris", ""], ["Bo", "Leeds", "x"]])
        XCTAssertEqual(report.emptyRows, 1)
        XCTAssertEqual(report.duplicates, 1)
        XCTAssertEqual(report.repairedText, 1)
        XCTAssertEqual(CSVCleanup.repairMojibake("donâ€™t"), "don’t")
        XCTAssertNil(CSVCleanup.repairMojibake("Café"))
    }

    func testCleanUpDates() {
        var o = CSVCleanup.Options()
        o.isoDates = true
        var rows = [["When", "Other"], ["31/03/2024", "a"], ["01/04/2024", "b"]]
        let report = CSVCleanup.clean(&rows, header: true, options: o)
        XCTAssertEqual(rows.map { $0[0] }, ["When", "2024-03-31", "2024-04-01"])
        XCTAssertEqual(report.dateColumns, ["When"])

        var unclear = [["When"], ["01/02/2024"], ["03/04/2024"]]
        XCTAssertEqual(CSVCleanup.clean(&unclear, header: true, options: o).unclearDateColumns, ["When"])
        XCTAssertEqual(unclear[1][0], "01/02/2024")
        o.dateOrder = .monthFirst
        _ = CSVCleanup.clean(&unclear, header: true, options: o)
        XCTAssertEqual(unclear[1][0], "2024-01-02")
    }

    func testEncodingNames() {
        XCTAssertEqual(CSVCleanup.encodingName(Data([0xEF, 0xBB, 0xBF, 0x41])), "UTF-8 with BOM")
        XCTAssertEqual(CSVCleanup.encodingName(Data("é".utf8)), "UTF-8")
        XCTAssertEqual(CSVCleanup.encodingName(Data([0x43, 0x61, 0x66, 0xE9])), "Windows Latin 1")
    }

    // MARK: Large CSV

    func testLargeCSVIndexRowsAndSearch() throws {
        var text = "id,name,note\n"
        for i in 1...1000 { text += "\(i),Person \(i),\(i == 500 ? "\"Needle, with\nline break\"" : "plain")\n" }
        let url = try file("large.csv", text)
        let csv = try LargeCSVFile(url: url)
        var calls = 0
        try csv.buildIndex { _ in calls += 1; return true }
        XCTAssertGreaterThan(calls, 0)
        XCTAssertEqual(csv.rowCount, 1001)
        XCTAssertEqual(csv.row(0), ["id", "name", "note"])
        XCTAssertEqual(csv.row(1), ["1", "Person 1", "plain"])
        XCTAssertEqual(csv.row(500), ["500", "Person 500", "Needle, with\nline break"])
        XCTAssertEqual(csv.row(1000), ["1000", "Person 1000", "plain"])
        XCTAssertEqual(csv.row(1001), [])
        XCTAssertEqual(csv.columnCount(), 3)

        XCTAssertEqual(csv.find("needle", after: nil), 500)
        XCTAssertEqual(csv.find("NEEDLE", after: 500), 500, "wraps round to the only match")
        XCTAssertEqual(csv.find("person 99", after: nil), 99)
        XCTAssertEqual(csv.find("person 99", after: 99), 990)
        XCTAssertEqual(csv.find("person 99", after: 990, backwards: true), 99)
        XCTAssertNil(csv.find("nothing here", after: nil))
        XCTAssertEqual(csv.matches("Person 10"), [10] + Array(100...109) + [1000])
    }

    func testLargeCSVLatin1AndUTF16() throws {
        let latin = dir.appendingPathComponent("latin.csv")
        try Data([0x61, 0x3B, 0x62, 0x0A, 0x43, 0x61, 0x66, 0xE9, 0x3B, 0x32, 0x0A]).write(to: latin)
        let csv = try LargeCSVFile(url: latin)
        try csv.buildIndex()
        XCTAssertTrue(csv.layout.latin1)
        XCTAssertEqual(csv.layout.delimiter, UInt8(ascii: ";"))
        XCTAssertEqual(csv.row(1), ["Café", "2"])
        XCTAssertEqual(csv.find("café", after: nil), 1)

        let utf16 = dir.appendingPathComponent("utf16.csv")
        try "a,b\n1,2\n".data(using: .utf16)!.write(to: utf16)
        XCTAssertThrowsError(try LargeCSVFile(url: utf16))
    }

    // MARK: vCard

    func testVCardParsesVersionsAndFolding() {
        let text = """
        BEGIN:VCARD\r
        VERSION:2.1\r
        N:Smith;Ann;;Dr;\r
        FN:Dr Ann Smith\r
        TEL;CELL:+44 7700 900123\r
        EMAIL;INTERNET;HOME:ann@example.com\r
        NOTE;ENCODING=QUOTED-PRINTABLE;CHARSET=UTF-8:Caf=C3=A9 au =\r
        lait\r
        END:VCARD\r
        BEGIN:VCARD\r
        VERSION:3.0\r
        FN:Bo Jones\r
        ORG:Acme Ltd;Sales\r
        item1.ADR;TYPE=WORK:;;1 High St;Leeds;;LS1 1AA;UK\r
        NOTE:A long note that goes on and on and on and on and on and on and on and \r
          is folded\r
        TEL;TYPE=WORK,VOICE:0113 496 0000\r
        END:VCARD\r

        """
        let cards = VCard.parse(text)
        XCTAssertEqual(cards.count, 2)
        XCTAssertEqual(cards[0].firstName, "Ann")
        XCTAssertEqual(cards[0].lastName, "Smith")
        XCTAssertEqual(cards[0].prefix, "Dr")
        XCTAssertEqual(cards[0].phones.first?.value, "+44 7700 900123")
        XCTAssertEqual(cards[0].emails.first?.value, "ann@example.com")
        XCTAssertEqual(cards[0].note, "Café au lait")
        XCTAssertTrue(cards[0].original.hasPrefix("BEGIN:VCARD\r\nVERSION:2.1"))
        XCTAssertEqual(cards[1].organization, "Acme Ltd")
        XCTAssertEqual(cards[1].department, "Sales")
        XCTAssertEqual(cards[1].addresses.first?.city, "Leeds")
        XCTAssertEqual(cards[1].addresses.first?.label, "work")
        XCTAssertEqual(cards[1].note, "A long note that goes on and on and on and on and on and on and on and  is folded")
    }

    func testVCardWriteAndCSVLayouts() {
        var c = VCard.Contact()
        c.firstName = "Zoë"
        c.lastName = "Brown"
        c.organization = "Brown; Sons"
        c.phones = [VCard.Labeled("mobile", "07700 900456")]
        c.emails = [VCard.Labeled("work", "zoe@example.com"), VCard.Labeled("home", "z@example.org")]
        c.note = (1...12).map { "note \($0)" }.joined(separator: ", ")
        let card = VCard.format(c)
        XCTAssertTrue(card.contains("N:Brown;Zoë;;;\r\n"), card)
        XCTAssertTrue(card.contains("ORG:Brown\\; Sons"), card)
        XCTAssertTrue(card.contains("TEL;TYPE=CELL:07700 900456"), card)
        for line in card.components(separatedBy: "\r\n") { XCTAssertLessThanOrEqual(line.utf8.count, 75, line) }
        let again = VCard.parse(card)
        XCTAssertEqual(again.first?.note, c.note)
        XCTAssertEqual(again.first?.emails.map(\.value), ["zoe@example.com", "z@example.org"])

        for layout in ContactsCSV.Layout.allCases {
            let rows = ContactsCSV.rows([c], layout: layout)
            XCTAssertEqual(rows.count, 2)
            let back = ContactsCSV.contacts(from: rows)
            XCTAssertEqual(back.count, 1, "\(layout)")
            XCTAssertEqual(back.first?.firstName, "Zoë", "\(layout)")
            XCTAssertEqual(back.first?.lastName, "Brown", "\(layout)")
            XCTAssertEqual(back.first?.organization, "Brown; Sons", "\(layout)")
            XCTAssertEqual(back.first?.phones.first?.value, "07700 900456", "\(layout)")
            XCTAssertEqual(back.first?.emails.map(\.value), ["zoe@example.com", "z@example.org"], "\(layout)")
        }
        let plain = ContactsCSV.contacts(from: [["Name", "Email", "Phone"], ["Al Green", "al@x.com", "123"], ["", "", ""]])
        XCTAssertEqual(plain.count, 1)
        XCTAssertEqual(plain.first?.displayName, "Al Green")
        XCTAssertEqual(plain.first?.emails.first?.value, "al@x.com")
    }
}
