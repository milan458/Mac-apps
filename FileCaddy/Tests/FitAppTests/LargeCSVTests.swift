import FitCore
import FitTools
import XCTest
@testable import FitApp

/// Open Large CSV's viewer: loading, row numbers with and without a header, search, filtering,
/// go to row and copying. No windows are opened.
@MainActor
final class LargeCSVTests: XCTestCase {
    private var dir: URL!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("largecsv-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<400 where !condition() {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(condition(), "timed out")
    }

    private func loaded(_ text: String) async throws -> LargeCSVViewer {
        let url = dir.appendingPathComponent("people.csv")
        try Data(text.utf8).write(to: url)
        let viewer = LargeCSVViewer(url: url)
        viewer.load()
        try await waitUntil { viewer.state == .ready }
        return viewer
    }

    func testRowsSearchFilterAndCopy() async throws {
        var text = "Name,City\n"
        for i in 1...300 { text += "Person \(i),\(i % 50 == 0 ? "Leeds" : "York")\n" }
        let viewer = try await loaded(text)
        XCTAssertEqual(viewer.rowCount, 301)
        XCTAssertEqual(viewer.columnCount, 2)
        XCTAssertEqual(viewer.displayCount, 300)
        XCTAssertEqual(viewer.columnTitle(1), "City")
        XCTAssertEqual(viewer.cells(0), ["Person 1", "York"])
        XCTAssertEqual(viewer.rowNumber(0), 1)
        XCTAssertTrue(viewer.statusText.hasPrefix("300 rows · 2 columns"), viewer.statusText)

        viewer.headerRow = false
        XCTAssertEqual(viewer.displayCount, 301)
        XCTAssertEqual(viewer.columnTitle(1), "B")
        XCTAssertEqual(viewer.cells(0), ["Name", "City"])
        viewer.headerRow = true

        viewer.query = "leeds"
        viewer.find()
        try await waitUntil { viewer.scrollRequest != nil }
        XCTAssertEqual(viewer.selectedDisplayRow, 49, "Person 50 is the first in Leeds")
        viewer.find()
        try await waitUntil { viewer.selectedDisplayRow == 99 }
        viewer.find(backwards: true)
        try await waitUntil { viewer.selectedDisplayRow == 49 }

        viewer.query = "city"
        viewer.find()
        try await waitUntil { viewer.message != nil }
        XCTAssertEqual(viewer.message, "No rows contain “city”.", "the header row isn't a match")

        viewer.query = "Leeds"
        viewer.onlyMatches = true
        try await waitUntil { viewer.filtered != nil }
        XCTAssertEqual(viewer.displayCount, 6)
        XCTAssertEqual(viewer.rowNumber(1), 100)
        XCTAssertEqual(viewer.text(forDisplayRows: [0, 1]), "Person 50\tLeeds\nPerson 100\tLeeds\n")
        viewer.go(toRow: 150)
        XCTAssertEqual(viewer.selectedDisplayRow, 2)
        viewer.go(toRow: 151)
        XCTAssertNotNil(viewer.message)

        viewer.onlyMatches = false
        XCTAssertNil(viewer.filtered)
        viewer.go(toRow: 300)
        XCTAssertEqual(viewer.selectedDisplayRow, 299)
    }

    func testUTF16IsRefusedWithAPlainMessage() async throws {
        let url = dir.appendingPathComponent("wide.csv")
        try "a,b\n1,2\n".data(using: .utf16)!.write(to: url)
        let viewer = LargeCSVViewer(url: url)
        viewer.load()
        try await waitUntil { if case .failed = viewer.state { return true } else { return false } }
        if case .failed(let message) = viewer.state {
            XCTAssertTrue(message.contains("UTF-16"), message)
        }
    }

    func testCardSearchAndNames() {
        XCTAssertTrue(ToolCardItem.all.contains { $0.id == LargeCSVCenter.id })
        XCTAssertEqual(ToolNames.name(for: LargeCSVCenter.id), "Open Large CSV")
        let csv = URL(fileURLWithPath: "/tmp/a.csv")
        let pdf = URL(fileURLWithPath: "/tmp/a.pdf")
        let item = ToolCardItem(id: LargeCSVCenter.id, name: "Open Large CSV", summary: "", category: .files)
        XCTAssertTrue(item.takes([csv]))
        XCTAssertFalse(item.takes([pdf]))
        XCTAssertNotNil(ToolCatalog.newest.firstIndex(of: LargeCSVCenter.id))
    }
}
