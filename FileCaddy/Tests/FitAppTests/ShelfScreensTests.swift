import FitCore
import FitTools
import Foundation
import SwiftUI
import XCTest
@testable import FitApp

/// The Home, Tools and Files screens' data: every tool described and drawn, and the Files numbers.
@MainActor
final class ShelfScreensTests: XCTestCase {
    func testEveryToolHasAJobFormatsAndTheWebsitesIcon() {
        for item in ToolCardItem.all {
            let entry = ToolCatalog.entry(item.id)
            XCTAssertNotEqual(entry.job, item.name, "\(item.id) needs a plain-words job line")
            XCTAssertFalse(entry.formats.isEmpty, "\(item.id) needs a formats line")
            XCTAssertNotNil(ToolArtData.actions[item.id], "\(item.id) needs the website's action glyph")
        }
    }

    func testIconPathsParse() {
        for (name, d) in ToolArtData.actionPaths {
            let box = SVGPath.parse(d).boundingRect
            XCTAssertFalse(box.isEmpty && box.width == 0 && box.height == 0, "\(name) parsed to nothing")
            XCTAssertTrue(CGRect(x: -1, y: -1, width: 26, height: 26).contains(box), "\(name) runs outside its 24-point box: \(box)")
        }
        for category in ToolCategory.allCases {
            let shapes = ToolArtData.object(category)
            XCTAssertTrue(CGRect(x: 0, y: 0, width: 100, height: 100).contains(shapes.object.boundingRect), "\(category) object")
            XCTAssertFalse(shapes.detail.isEmpty, "\(category) detail")
        }
    }

    func testArcsBecomeCircles() {
        // A full circle written as two arcs, as the website's "record" glyph does.
        let box = SVGPath.parse("M12 12m-8 0a8 8 0 1 0 16 0a8 8 0 1 0-16 0").boundingRect
        XCTAssertEqual(box.minX, 4, accuracy: 0.05)
        XCTAssertEqual(box.maxX, 20, accuracy: 0.05)
        XCTAssertEqual(box.minY, 4, accuracy: 0.05)
        XCTAssertEqual(box.maxY, 20, accuracy: 0.05)
    }

    func testFilesStatsForAPeriod() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("stats-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "stats-\(UUID().uuidString)"))
        let history = FileHistory(defaults: defaults, directory: dir)
        func entry(daysAgo: Double, tool: String, category: ToolCategory, before: Int64, after: Int64) -> HistoryEntry {
            HistoryEntry(id: UUID(), date: Date().addingTimeInterval(-daysAgo * 86_400), toolID: tool, toolName: tool, category: category,
                         inputs: [URL(fileURLWithPath: "/tmp/in")], outputs: [URL(fileURLWithPath: "/tmp/out")],
                         inputBytes: before, outputBytes: after, skipped: false, settingsLabel: nil)
        }
        history.insert([
            entry(daysAgo: 0, tool: "compress-video", category: .video, before: 400, after: 100),
            entry(daysAgo: 2, tool: "compress-video", category: .video, before: 100, after: 50),
            entry(daysAgo: 3, tool: "compress-pdf", category: .pdf, before: 100, after: 90),
            entry(daysAgo: 20, tool: "compress-pdf", category: .pdf, before: 1000, after: 100),
        ])
        let week = FilesStats(history: history, range: .week)
        XCTAssertEqual(week.entries.count, 3)
        XCTAssertEqual(week.saved, 360)
        XCTAssertEqual(week.topTools.first?.id, "compress-video")
        XCTAssertEqual(week.byKind.first?.category, .video)
        XCTAssertEqual(week.buckets().count, 7)
        XCTAssertEqual(week.buckets().last?.saved, 300, "today's bar is last")
        XCTAssertEqual(week.mixDetail, "2 videos, 1 PDF")
        XCTAssertEqual(FilesStats(history: history, range: .today).buckets().count, 24)
        XCTAssertEqual(FilesStats(history: history, range: .month).saved, 1260)
        XCTAssertEqual(FilesStats(history: history, range: .all).buckets().count, 21, "all time starts at the first file")
    }
}
