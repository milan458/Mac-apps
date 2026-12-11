import Foundation
import XCTest
@testable import FitCore

/// Translate Documents' planning (what goes to the translator, what's kept) and Open SQLite
/// Database's report.
final class DocumentTranslationTests: XCTestCase {
    /// A pretend translator: upper case, so it's easy to see what was sent.
    func shout(_ plan: DocumentTranslation.Plan) -> String {
        DocumentTranslation.apply(plan.texts.map { $0.uppercased() }, to: plan)
    }

    func testMarkdownKeepsItsStructure() {
        let md = """
        ---
        title: Notes
        ---
        # Trip plan #

        We leave on Monday
        and come back on Friday.

        - [ ] Pack the bags
        2. Book the train
        > Quote line
        > > nested

        | Day | Plan |
        |-----|:----:|
        | Mon | Walk |

        ```swift
        let keep = "code"
        ```

            indented code
            more code

        <div>raw html</div>
        ***
        Line one\\
        Line two
        """
        let plan = DocumentTranslation.markdown(md)
        let expected = """
        ---
        title: Notes
        ---
        # TRIP PLAN #

        WE LEAVE ON MONDAY AND COME BACK ON FRIDAY.

        - [ ] PACK THE BAGS
        2. BOOK THE TRAIN
        > QUOTE LINE
        > > NESTED

        | DAY | PLAN |
        |-----|:----:|
        | MON | WALK |

        ```swift
        let keep = "code"
        ```

            indented code
            more code

        <div>raw html</div>
        ***
        LINE ONE\\
        LINE TWO
        """
        XCTAssertEqual(shout(plan), expected)
        XCTAssertFalse(plan.texts.contains { $0.contains("code") })
    }

    func testPlainTextParagraphsAndLines() {
        let long = String(repeating: "word ", count: 12)
        let text = "Title\r\n\r\n\(long)\n\(long)\nend.\n\n- item one\n- item two\n12345\n"
        let plan = DocumentTranslation.plainText(text)
        let out = shout(plan)
        XCTAssertTrue(out.hasPrefix("TITLE\r\n\r\n"), out)
        XCTAssertTrue(out.contains("WORD WORD"), out)
        XCTAssertEqual(out.components(separatedBy: "END.").count, 2)
        XCTAssertTrue(out.contains("\n- ITEM ONE\n- ITEM TWO\n12345\n"), out)
        XCTAssertFalse(plan.texts.contains("12345"), "numbers aren't sent")
    }

    func testRepeatedTextIsSentOnceAndEmptyAnswersKeepTheOriginal() {
        let plan = DocumentTranslation.plainText("Hello\n\nHello\n\nBye\n")
        XCTAssertEqual(plan.texts, ["Hello", "Bye"])
        XCTAssertEqual(DocumentTranslation.apply(["Bonjour", ""], to: plan), "Bonjour\n\nBonjour\n\nBye\n")
    }

    func testBlocksFromPDFText() {
        let blocks: [MarkdownBlock] = [
            .heading(1, [MarkdownRun("Report", bold: true)]),
            .paragraph([MarkdownRun("Sales "), MarkdownRun("grew", bold: true), MarkdownRun(".")]),
            .listItem(ordered: false, depth: 0, number: nil, [MarkdownRun("First")]),
            .table([[[MarkdownRun("A")], [MarkdownRun("B")]]]),
            .rule,
        ]
        let texts = DocumentTranslation.texts(of: blocks)
        XCTAssertEqual(texts, ["Report", "Sales grew.", "First", "A", "B"])
        let out = DocumentTranslation.applying(texts.map { $0.uppercased() }, to: blocks)
        XCTAssertEqual(out[0], .heading(1, [MarkdownRun("REPORT", bold: true)]))
        XCTAssertEqual(out[1], .paragraph([MarkdownRun("SALES GREW.")]))
        XCTAssertEqual(out[3], .table([[[MarkdownRun("A")], [MarkdownRun("B")]]]))
        XCTAssertEqual(out[4], .rule)
    }

    func testBatches() {
        let texts = Array(repeating: "x", count: 95) + [String(repeating: "y", count: 5000), "z"]
        let batches = DocumentTranslation.batches(texts, maxCount: 40, maxCharacters: 4000)
        XCTAssertEqual(batches, [0..<40, 40..<80, 80..<95, 95..<96, 96..<97])
        XCTAssertEqual(DocumentTranslation.batches([]), [])
    }
}

final class DatabaseReportTests: XCTestCase {
    func testRecognisesSQLite() {
        XCTAssertTrue(DatabaseReport.isSQLite(Data("SQLite format 3\0rest of the header".utf8)))
        XCTAssertFalse(DatabaseReport.isSQLite(Data("SQLite format 2\0".utf8)))
        XCTAssertFalse(DatabaseReport.isSQLite(Data("short".utf8)))
    }

    func testReport() {
        let tables = [
            DatabaseReport.Table(name: "customers", columns: [
                .init(name: "id", type: "integer", notNull: true, primaryKey: true),
                .init(name: "name", type: "text", notNull: true),
                .init(name: "country", type: "text", defaultValue: "'UK'"),
            ], rows: 12_345, indexes: ["customers_name"]),
            DatabaseReport.Table(name: "orders", columns: [.init(name: "customer_id", type: "integer")], rows: 1,
                                 foreignKeys: [.init(from: "customer_id", table: "customers", to: "id")]),
            DatabaseReport.Table(name: "big_orders", isView: true, columns: [.init(name: "customer_id", type: "")], rows: nil),
        ]
        let text = DatabaseReport.text(fileName: "shop.db", tables: tables)
        XCTAssertTrue(text.hasPrefix("shop.db: 2 tables, 1 view\n"), text)
        XCTAssertTrue(text.contains("Table customers (12,345 rows)"))
        XCTAssertTrue(text.contains("  id       INTEGER, primary key\n"), text)
        XCTAssertTrue(text.contains("  country  TEXT, default 'UK'\n"), text)
        XCTAssertTrue(text.contains("Indexes: customers_name"))
        XCTAssertTrue(text.contains("Table orders (1 row)"))
        XCTAssertTrue(text.contains("→ customer_id refers to customers.id"))
        XCTAssertTrue(text.contains("View big_orders\n"))
    }

    func testValuesAndNames() {
        XCTAssertEqual(DatabaseReport.blobText([0x00, 0xAB, 0x10]), "X'00AB10'")
        XCTAssertEqual(DatabaseReport.blobText(Array(repeating: 1, count: 20_000)).hasPrefix("[binary data"), true)
        XCTAssertEqual(DatabaseReport.quoted("my \"t\""), "\"my \"\"t\"\"\"")
        XCTAssertEqual(DatabaseReport.chosenTables(" orders, customers ;\nitems,"), ["orders", "customers", "items"])
        XCTAssertEqual(DatabaseReport.fileName(forTable: "a/b"), "a-b")
    }
}
