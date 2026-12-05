import AppKit
import FitCore
import FitTools
import XCTest
@testable import FitApp

/// Record Screen's pure parts and where it shows up, plus the week 3 tools' cards. Nothing here
/// records the screen (that needs a person to grant Screen Recording).
@MainActor
final class RecordScreenTests: XCTestCase {
    private var dir: URL!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        let name = "record-\(UUID().uuidString)"
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: name)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func model() -> AppModel {
        AppModel(preferences: Preferences(defaults: defaults),
                 license: LicenseManager(service: FakeLicenseService(), store: MemoryStore()),
                 history: FileHistory(defaults: defaults, directory: dir))
    }

    func testRecordScreenIsOnTheToolsScreenAndInSearch() throws {
        let cards = ToolCardItem.all
        let index = try XCTUnwrap(cards.firstIndex { $0.id == RecordCenter.id })
        XCTAssertEqual(cards.filter { $0.id == RecordCenter.id }.count, 1)
        let converter = try XCTUnwrap(cards.firstIndex { $0.id == "screen-recording-to-mp4" })
        XCTAssertEqual(index, converter + 1, "beside Screen Recording to MP4")
        XCTAssertEqual(cards[index].category, .video)
        XCTAssertFalse(cards[index].takes([dir.appendingPathComponent("a.mov")]), "dropping files on it does nothing")
        XCTAssertNil(ToolRegistry.tool(id: RecordCenter.id), "not a file tool, so not in the CLI or MCP")
        XCTAssertTrue(AppFeatures.contains(RecordCenter.id))
        XCTAssertEqual(ToolNames.name(for: RecordCenter.id), "Record Screen")
        XCTAssertEqual(ToolCatalog.badge(RecordCenter.id), .new)
        XCTAssertNotEqual(ToolIcon.symbol(for: RecordCenter.id), ToolIcon.symbol(for: "no-such-tool"))

        let app = model()
        for query in ["record screen", "screen recorder", "how to screen record on mac"] {
            XCTAssertEqual(app.search(query).first?.id, RecordCenter.id, query)
        }
        XCTAssertFalse(app.recorder.isRecording)
    }

    func testFinishChoicesUseScreenRecordingToMP4() throws {
        let tool = try XCTUnwrap(ToolRegistry.tool(id: RecordCenter.finishingToolID))
        for finish in RecordFinish.allCases {
            let data = try finish.options()
            XCTAssertNoThrow(try tool.validateOptions(data), finish.title)
            let json = try JSONDecoder().decode(JSONValue.self, from: data)
            switch finish {
            case .email: XCTAssertEqual(json.value(at: ["fitUnder"]), .string("email"))
            case .discord: XCTAssertEqual(json.value(at: ["fitUnder"]), .string("discord"))
            case .sharp: XCTAssertEqual(json.value(at: ["quality"]), .string("sharp"))
            }
        }
        XCTAssertNotNil(SizeTargets.resolve("email"))
        XCTAssertNotNil(SizeTargets.resolve("discord"))
        XCTAssertEqual(RecordFinish.allCases.map(\.title), ["Email 25 MB", "Discord 20 MB", "Sharp"])
    }

    func testNamesSizesAndAreas() {
        var parts = DateComponents()
        parts.year = 2026; parts.month = 12; parts.day = 5; parts.hour = 14; parts.minute = 3; parts.second = 22
        let date = Calendar.current.date(from: parts)!
        XCTAssertEqual(RecordCenter.fileName(for: date), "Screen Recording 2026-12-05 at 14.03.22.mov")

        let retina = ScreenRecorder.recordingSize(points: CGSize(width: 1512, height: 982), scale: 2)
        XCTAssertEqual(retina.width, 3024)
        XCTAssertEqual(retina.height, 1964)
        let big = ScreenRecorder.recordingSize(points: CGSize(width: 2560, height: 1440), scale: 2)
        XCTAssertEqual(big.width, 3840, "kept within H.264's size")
        XCTAssertEqual(big.height, 2160)
        let odd = ScreenRecorder.recordingSize(points: CGSize(width: 101, height: 51), scale: 1)
        XCTAssertEqual(odd.width % 2, 0)
        XCTAssertEqual(odd.height % 2, 0)
        XCTAssertGreaterThan(ScreenRecorder.bitrate(width: 3024, height: 1964, fps: 30), 4_000_000)

        // A drag from the bottom-left (100, 100) to (500, 400) on a 900-point-high screen.
        let rect = AreaPicker.sourceRect(rect: CGRect(x: 500, y: 400, width: -400, height: -300), viewHeight: 900)
        XCTAssertEqual(rect, CGRect(x: 100, y: 500, width: 400, height: 300), "points from the top-left")
        XCTAssertEqual(AreaPicker.sourceRect(rect: CGRect(x: 10, y: 10, width: 2, height: 2), viewHeight: 100).width, 16)
    }

    func testWeekThreeToolsHaveCardsIconsAndAreAmongNewest() {
        let ids = ["remove-video-background", "record-screen", "image-to-svg", "edit-gif", "icon-maker", "compare-documents", "clean-up-text"]
        // All seven weeks of new tools lead `newest` together, so check order and place, not the very front.
        XCTAssertEqual(ToolCatalog.newest.filter(ids.contains), ids)
        for id in ids { XCTAssertLessThan(ToolCatalog.newest.firstIndex(of: id) ?? .max, 60, id) }
        let cards = Set(ToolCardItem.all.map(\.id))
        for id in ids {
            XCTAssertTrue(cards.contains(id), id)
            XCTAssertEqual(ToolCatalog.badge(id), .new, id)
            XCTAssertNotEqual(ToolIcon.symbol(for: id), ToolIcon.symbol(for: "no-such-tool"), id)
            XCTAssertNotNil(NSImage(systemSymbolName: ToolIcon.symbol(for: id), accessibilityDescription: nil), "\(id): SF Symbol exists")
        }
    }
}
