import FitCore
import Foundation
import XCTest
@testable import FitApp

@MainActor
final class FileHistoryTests: XCTestCase {
    var dir: URL!
    var defaults: UserDefaults!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("history-\(UUID().uuidString)")
        defaults = UserDefaults(suiteName: "history-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func entry(daysAgo: Double, before: Int64, after: Int64, skipped: Bool = false, category: ToolCategory = .video) -> HistoryEntry {
        HistoryEntry(id: UUID(), date: Date().addingTimeInterval(-daysAgo * 86_400), toolID: "compress-video", toolName: "Compress Video",
                     category: category, inputs: [URL(fileURLWithPath: "/tmp/in.mov")], outputs: skipped ? [] : [URL(fileURLWithPath: "/tmp/out.mp4")],
                     inputBytes: before, outputBytes: after, skipped: skipped, settingsLabel: nil)
    }

    func testSavesAndReloads() {
        let h = FileHistory(defaults: defaults, directory: dir)
        h.insert([entry(daysAgo: 0, before: 412_000_000, after: 9_600_000)])
        let again = FileHistory(defaults: defaults, directory: dir)
        XCTAssertEqual(again.entries.count, 1)
        XCTAssertEqual(again.entries.first?.savedBytes, 402_400_000)
    }

    func testSkippedSavesNothingAndOldEntriesArePruned() {
        let h = FileHistory(defaults: defaults, directory: dir)
        h.insert([entry(daysAgo: 1, before: 84_000, after: 84_000, skipped: true), entry(daysAgo: 45, before: 10, after: 5)])
        XCTAssertEqual(h.entries.count, 2)
        XCTAssertEqual(h.entries.first?.savedBytes, 0)
        let reloaded = FileHistory(defaults: defaults, directory: dir)
        XCTAssertEqual(reloaded.entries.count, 1, "entries older than 30 days are dropped on load")
    }

    func testWeeksEndWithThisWeekAndMixCountsKinds() {
        let h = FileHistory(defaults: defaults, directory: dir)
        h.insert([entry(daysAgo: 0, before: 100, after: 40), entry(daysAgo: 0, before: 50, after: 10, category: .pdf)])
        let weeks = h.weeks(12)
        XCTAssertEqual(weeks.count, 12)
        XCTAssertEqual(weeks.last?.files, 2)
        XCTAssertEqual(weeks.last?.savedBytes, 100)
        XCTAssertEqual(h.mix(since: .distantPast).map(\.count).reduce(0, +), 2)
        XCTAssertEqual(h.averageSaving(since: .distantPast) ?? 0, 0.7, accuracy: 0.001)
    }

    func testDaysOfMonthCoverTheMonthAndLeaveOutOthers() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York")) // clocks change on 1 November
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 20)))
        func on(_ month: Int, _ day: Int, _ hour: Int, saved: Int64) throws -> HistoryEntry {
            let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)))
            return entry(daysAgo: Date().timeIntervalSince(date) / 86_400, before: 1000 + saved, after: 1000)
        }
        let h = FileHistory(defaults: defaults, directory: dir)
        h.insert([try on(11, 1, 23, saved: 5), try on(11, 2, 1, saved: 7), try on(11, 2, 9, saved: 3),
                  try on(10, 31, 23, saved: 100), try on(12, 1, 1, saved: 100)])
        let days = h.daysOfMonth(calendar: calendar, now: now)
        XCTAssertEqual(days.count, 30)
        XCTAssertEqual(days.prefix(3).map(\.savedBytes), [5, 10, 0])
        XCTAssertEqual(days.reduce(0) { $0 + $1.files }, 3)
    }

    func testTurningOffClearsTheList() {
        let h = FileHistory(defaults: defaults, directory: dir)
        h.insert([entry(daysAgo: 0, before: 100, after: 40)])
        h.isEnabled = false
        XCTAssertTrue(h.entries.isEmpty)
    }
}
