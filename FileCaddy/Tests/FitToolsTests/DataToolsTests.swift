import Foundation
import FitCore
import FitTools
import XCTest

/// Batch: data. Convert Spreadsheets, Split CSV, Clean Up CSV, Convert Data Formats, Convert
/// Contacts and JSON Formatter, run through the real job pipeline on generated files.
final class DataToolsTests: XCTestCase {
    var inDir: URL!
    var outDir: URL!
    let fm = FileManager.default

    override func setUpWithError() throws {
        inDir = try Fixtures.folder()
        outDir = try Fixtures.folder()
    }

    override func tearDownWithError() throws {
        try? fm.removeItem(at: inDir)
        try? fm.removeItem(at: outDir)
    }

    @discardableResult
    func write(_ name: String, _ text: String) throws -> URL {
        let url = inDir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    func read(_ url: URL) throws -> String {
        String(decoding: try Data(contentsOf: url), as: UTF8.self)
    }

    // MARK: Convert Spreadsheets

    func testCSVToExcelAndBack() async throws {
        let csv = try write("prices.csv", "Name;Price;Code\r\nCafé;12,5;007\r\nTea;3;010\r\n")
        let out = try await runTool("convert-spreadsheets", [csv], into: outDir)
        let r = try XCTUnwrap(out[0].report, "\(out[0])")
        XCTAssertEqual(r.saved.map(\.lastPathComponent), ["prices.xlsx"])
        let sheets = try XLSXWorkbook.read(try Data(contentsOf: r.saved[0]))
        XCTAssertEqual(sheets.first?.rows, [["Name", "Price", "Code"], ["Café", "12,5", "007"], ["Tea", "3", "010"]])

        let back = try await runTool("convert-spreadsheets", [r.saved[0]], into: outDir, preset: "CSV for Excel")
        let b = try XCTUnwrap(back[0].report, "\(back[0])")
        let data = try Data(contentsOf: b.saved[0])
        XCTAssertEqual(Array(data.prefix(3)), [0xEF, 0xBB, 0xBF], "Excel needs the byte order mark")
        XCTAssertEqual(CSV.parse(String(decoding: data.dropFirst(3), as: UTF8.self)).rows.first, ["Café", "12,5", "007"])

        let json = try await runTool("convert-spreadsheets", [csv], into: outDir, preset: "JSON")
        let j = try XCTUnwrap(json[0].report, "\(json[0])")
        XCTAssertEqual(JSONText.format(try JSONText.parse(try Data(contentsOf: j.saved[0])), indent: nil),
                       #"[{"Name":"Café","Price":"12,5","Code":"007"},{"Name":"Tea","Price":3,"Code":"010"}]"#)
    }

    func testWorkbookWithTwoSheetsMakesTwoCSVs() async throws {
        let book = inDir.appendingPathComponent("book.xlsx")
        try XLSXWorkbook.write([.init(name: "Jan", rows: [["a"], ["1"]]), .init(name: "Feb", rows: [["a"], ["2"]])]).write(to: book)
        let out = try await runTool("convert-spreadsheets", [book], into: outDir, set: ["format=csv"])
        let r = try XCTUnwrap(out[0].report, "\(out[0])")
        XCTAssertEqual(r.saved.map(\.lastPathComponent).sorted(), ["book - Feb.csv", "book - Jan.csv"])
        let first = try await runTool("convert-spreadsheets", [book], into: outDir, set: ["format=csv", "sheets=first"])
        XCTAssertEqual(try XCTUnwrap(first[0].report).saved.count, 1)

        let same = try await runTool("convert-spreadsheets", [book], into: outDir)
        XCTAssertTrue(same[0].isSkipped, "\(same[0])")
        let xls = try write("old.xls", "x")
        let old = try await runTool("convert-spreadsheets", [xls], into: outDir)
        XCTAssertTrue(old[0].isFailed, "\(old[0])")
    }

    // MARK: Split CSV

    func testSplitCSVByRowsAndColumn() async throws {
        let body = (1...25).map { "\($0),\($0 % 2 == 0 ? "Even" : "Odd")" }.joined(separator: "\n")
        let csv = try write("list.csv", "n,kind\n" + body + "\n")
        let out = try await runTool("split-csv", [csv], into: outDir, set: ["rowsPerFile=10"])
        let r = try XCTUnwrap(out[0].report, "\(out[0])")
        XCTAssertEqual(r.saved.map(\.lastPathComponent), ["list-1.csv", "list-2.csv", "list-3.csv"])
        XCTAssertEqual(try read(r.saved[2]), "n,kind\n21,Odd\n22,Even\n23,Odd\n24,Even\n25,Odd\n")

        let byKind = try await runTool("split-csv", [csv], into: outDir, set: ["splitBy=column", "column=kind"])
        let k = try XCTUnwrap(byKind[0].report, "\(byKind[0])")
        XCTAssertEqual(Set(k.saved.map(\.lastPathComponent)), ["list-Even.csv", "list-Odd.csv"])

        let small = try await runTool("split-csv", [csv], into: outDir, set: ["rowsPerFile=100"])
        XCTAssertTrue(small[0].isSkipped, "\(small[0])")
        let noColumn = try await runTool("split-csv", [csv], into: outDir, set: ["splitBy=column", "column=colour"])
        XCTAssertTrue(noColumn[0].failure?.message.contains("colour") ?? false, "\(noColumn[0])")
    }

    // MARK: Clean Up CSV

    func testCleanUpCSV() async throws {
        let url = inDir.appendingPathComponent("export.csv")
        // Windows Latin 1, with spaces, a blank row and a repeated row.
        let bytes = Array("Name , City\r\n  Caf".utf8) + [0xE9] + Array(" , Paris \r\n,\r\nBo,Leeds\r\nBo,Leeds\r\n".utf8)
        try Data(bytes).write(to: url)
        let out = try await runTool("clean-up-csv", [url], into: outDir, set: ["encoding=utf8", "lineEndings=lf"])
        let r = try XCTUnwrap(out[0].report, "\(out[0])")
        XCTAssertEqual(r.saved.map(\.lastPathComponent), ["export-clean.csv"])
        XCTAssertEqual(try read(r.saved[0]), "Name,City\nCafé,Paris\nBo,Leeds\n")
        XCTAssertTrue(r.notes.contains { $0.contains("repeated row") }, "\(r.notes)")
        XCTAssertTrue(r.notes.contains { $0.contains("Windows Latin 1") }, "\(r.notes)")

        let again = try await runTool("clean-up-csv", [r.saved[0]], into: outDir, set: ["encoding=utf8", "lineEndings=lf"])
        XCTAssertTrue(again[0].isSkipped, "already clean: \(again[0])")
    }

    // MARK: Convert Data Formats

    func testConvertDataFormats() async throws {
        let json = try write("config.json", #"{"name": "App", "port": 8080, "debug": false, "hosts": ["a", "b"]}"#)
        let yaml = try await runTool("convert-data-formats", [json], into: outDir)
        let y = try XCTUnwrap(yaml[0].report, "\(yaml[0])")
        XCTAssertEqual(y.saved.map(\.lastPathComponent), ["config.yaml"])
        XCTAssertEqual(try read(y.saved[0]), "name: App\nport: 8080\ndebug: false\nhosts:\n  - a\n  - b\n")

        let plist = try await runTool("convert-data-formats", [y.saved[0]], into: outDir, preset: "Property list")
        let p = try XCTUnwrap(plist[0].report, "\(plist[0])")
        let dict = try XCTUnwrap(try PropertyListSerialization.propertyList(from: Data(contentsOf: p.saved[0]), format: nil) as? [String: Any])
        XCTAssertEqual(dict["port"] as? Int, 8080)
        XCTAssertEqual(dict["hosts"] as? [String], ["a", "b"])

        let xml = try await runTool("convert-data-formats", [json], into: outDir, preset: "XML")
        let x = try XCTUnwrap(xml[0].report, "\(xml[0])")
        XCTAssertTrue(try read(x.saved[0]).contains("<port>8080</port>"))

        let broken = try write("broken.json", "{\n  \"a\": 1,\n}")
        let bad = try await runTool("convert-data-formats", [broken], into: outDir)
        XCTAssertTrue(bad[0].failure?.message.contains("Line 3, column 1") ?? false, "\(bad[0])")
    }

    // MARK: Convert Contacts

    func testContactsVCardToCSVSplitAndBack() async throws {
        let cards = """
        BEGIN:VCARD\r\nVERSION:3.0\r\nN:Smith;Ann;;;\r\nFN:Ann Smith\r\nTEL;TYPE=CELL:07700 900123\r\nEMAIL:ann@example.com\r\nEND:VCARD\r
        BEGIN:VCARD\r\nVERSION:3.0\r\nN:Jones;Bo;;;\r\nFN:Bo Jones\r\nEMAIL:bo@example.com\r\nEND:VCARD\r
        BEGIN:VCARD\r\nVERSION:3.0\r\nN:Smith;Ann;;;\r\nFN:Ann Smith\r\nTEL;TYPE=CELL:07700 900123\r\nEMAIL:ann@example.com\r\nEND:VCARD\r

        """
        let vcf = try write("people.vcf", cards)
        let out = try await runTool("convert-contacts", [vcf], into: outDir)
        let r = try XCTUnwrap(out[0].report, "\(out[0])")
        XCTAssertEqual(r.saved.map(\.lastPathComponent), ["people.csv"])
        let rows = CSV.records(try read(r.saved[0]), delimiter: ",")
        XCTAssertEqual(rows.count, 3, "the repeated card is left out")
        XCTAssertEqual(rows[0].first, "First Name")
        XCTAssertTrue(r.notes.contains { $0.contains("repeated") }, "\(r.notes)")

        let split = try await runTool("convert-contacts", [vcf], into: outDir, preset: "One card per file")
        let s = try XCTUnwrap(split[0].report, "\(split[0])")
        XCTAssertEqual(Set(s.saved.map(\.lastPathComponent)), ["Ann Smith.vcf", "Bo Jones.vcf"])
        XCTAssertTrue(try read(s.saved[0]).hasPrefix("BEGIN:VCARD\r\nVERSION:3.0"))

        let back = try await runTool("convert-contacts", [r.saved[0]], into: outDir)
        let b = try XCTUnwrap(back[0].report, "\(back[0])")
        XCTAssertEqual(b.saved.first?.pathExtension, "vcf")
        let parsed = VCard.parse(try read(b.saved[0]))
        XCTAssertEqual(parsed.map(\.displayName), ["Ann Smith", "Bo Jones"])
        XCTAssertEqual(parsed.first?.phones.first?.value, "07700 900123")
    }

    // MARK: JSON Formatter

    func testJSONFormatter() async throws {
        let url = try write("data.json", #"{"b":[1,2],"a":{"x":"é"}}"#)
        let pretty = try await runTool("json-formatter", [url], into: outDir, preset: "Sorted keys")
        let p = try XCTUnwrap(pretty[0].report, "\(pretty[0])")
        XCTAssertEqual(p.saved.map(\.lastPathComponent), ["data-formatted.json"])
        XCTAssertEqual(try read(p.saved[0]), "{\n  \"a\": {\n    \"x\": \"é\"\n  },\n  \"b\": [\n    1,\n    2\n  ]\n}\n")

        let min = try await runTool("json-formatter", [p.saved[0]], into: outDir, preset: "Minify")
        let m = try XCTUnwrap(min[0].report, "\(min[0])")
        XCTAssertEqual(try read(m.saved[0]), #"{"a":{"x":"é"},"b":[1,2]}"#)

        let check = try await runTool("json-formatter", [url], into: outDir, preset: "Check only")
        let c = try XCTUnwrap(check[0].report, "\(check[0])")
        XCTAssertTrue(c.saved.isEmpty)
        XCTAssertEqual(c.text, "Valid JSON: an object with 2 keys.")

        let broken = try write("broken.json", "[1, 2\n")
        let bad = try await runTool("json-formatter", [broken], into: outDir, preset: "Check only")
        XCTAssertTrue(bad[0].failure?.message.contains("isn't valid JSON") ?? false, "\(bad[0])")
    }
}
