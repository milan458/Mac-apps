import AppKit
import FitCore
import FitTools
import Foundation
import XCTest
@testable import FitApp

/// Batch "files": Watched Folders and Optimise Copied Images, the two app features set up in
/// Settings › Automatic, and Zip & Unzip and Find Duplicate Files on the Tools screen.
@MainActor
final class AutomaticTests: XCTestCase {
    var dir: URL!
    var defaults: UserDefaults!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("FitAppAutomatic-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: "FitAppAutomatic-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func model() -> AppModel {
        AppModel(preferences: Preferences(defaults: defaults),
                 license: LicenseManager(service: FakeLicenseService(), store: AppModelTests.licensedStore(), now: Date.init),
                 history: FileHistory(defaults: defaults, directory: dir))
    }

    func folder(_ name: String) throws -> URL {
        let url = dir.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // MARK: Where they show up

    func testNewToolsAndFeaturesAreOnTheToolsScreen() throws {
        let cards = ToolCardItem.all
        for id in ["zip-unzip", "find-duplicate-files", WatchCenter.id, ClipboardOptimiser.id] {
            XCTAssertEqual(cards.filter { $0.id == id }.count, 1, id)
            XCTAssertEqual(ToolCatalog.badge(id), .new, id)
            XCTAssertTrue(ToolCatalog.newest.contains(id), id)
            XCTAssertNotEqual(ToolIcon.symbol(for: id), ToolIcon.symbol(for: "no-such-tool"), "\(id) needs its own icon")
        }
        let zip = try XCTUnwrap(cards.firstIndex { $0.id == "zip-unzip" })
        XCTAssertEqual(cards[zip + 1].id, WatchCenter.id, "Watched Folders sits beside Zip & Unzip")
        let snip = try XCTUnwrap(cards.firstIndex { $0.id == SnipCenter.id })
        XCTAssertEqual(cards[snip + 1].id, ClipboardOptimiser.id, "Optimise Copied Images sits beside Snip Screen")
        XCTAssertEqual(cards[snip + 1].category, .images)

        XCTAssertNil(ToolRegistry.tool(id: WatchCenter.id), "not file tools, so not in the CLI or MCP")
        XCTAssertNil(ToolRegistry.tool(id: ClipboardOptimiser.id))
        XCTAssertEqual(ToolNames.name(for: WatchCenter.id), "Watched Folders")
        XCTAssertEqual(ToolNames.name(for: ClipboardOptimiser.id), "Optimise Copied Images")
        XCTAssertFalse(cards[zip + 1].takes([dir.appendingPathComponent("a.png")]), "dropping files on it does nothing")
    }

    func testSearchFindsThem() {
        let m = model()
        for (query, id) in [("watched folders", WatchCenter.id), ("hot folder", WatchCenter.id),
                            ("optimise copied images", ClipboardOptimiser.id), ("zip", "zip-unzip"), ("unrar", "zip-unzip"),
                            ("duplicates", "find-duplicate-files")] {
            XCTAssertTrue(m.search(query).prefix(3).contains { $0.id == id }, "\(query): \(m.search(query).prefix(3).map(\.id))")
        }
    }

    func testOpeningAFeatureShowsItsSettings() {
        let m = model()
        let before = m.settingsRequests
        m.open(WatchCenter.id)
        XCTAssertEqual(m.settingsTab, .automatic)
        XCTAssertEqual(m.settingsRequests, before + 1)
        m.settingsTab = .general
        m.open(ClipboardOptimiser.id)
        XCTAssertEqual(m.settingsTab, .automatic)
        XCTAssertEqual(m.settingsRequests, before + 2)
    }

    // MARK: Watched Folders

    func testAddingRemovingAndSavingFolders() throws {
        let m = model()
        let inbox = try folder("Inbox")
        XCTAssertTrue(m.preferences.watchedFolders.isEmpty)
        XCTAssertNil(m.watches.add(folder: inbox, toolID: "compress-images", presetName: "Strong"))
        XCTAssertNotNil(m.watches.add(folder: inbox, toolID: "resize-images", presetName: nil), "one tool per folder")
        XCTAssertEqual(m.watches.add(folder: try folder("Other"), toolID: "nope", presetName: nil), "Choose a tool first.")
        XCTAssertNotNil(m.watches.add(folder: FileManager.default.homeDirectoryForCurrentUser, toolID: "compress-images", presetName: nil))

        let saved = try XCTUnwrap(m.preferences.watchedFolders.first)
        XCTAssertEqual(m.preferences.watchedFolders.count, 1)
        XCTAssertEqual(saved.toolID, "compress-images")
        XCTAssertEqual(saved.resultsURL.lastPathComponent, "FileCaddy")
        XCTAssertEqual(m.watches.label(for: saved), "Compress Images · Strong")
        let tool = try XCTUnwrap(ToolRegistry.tool(id: "compress-images"))
        XCTAssertNoThrow(try tool.validateOptions(saved.options))

        // Kept across launches.
        let reloaded = Preferences(defaults: defaults)
        XCTAssertEqual(reloaded.watchedFolders, m.preferences.watchedFolders)

        let since = saved.since
        m.watches.setEnabled(saved.id, false)
        XCTAssertFalse(m.preferences.watchedFolders[0].enabled)
        m.watches.setEnabled(saved.id, true)
        XCTAssertGreaterThanOrEqual(m.preferences.watchedFolders[0].since, since)
        m.watches.remove(saved.id)
        XCTAssertTrue(Preferences(defaults: defaults).watchedFolders.isEmpty)
    }

    func testPasswordsAreNeverSavedWithAFolder() throws {
        let m = model()
        m.preferences.saveOptions(Data("{\"mode\":\"zip\",\"password\":\"hunter2\"}".utf8), for: "zip-unzip")
        XCTAssertNil(m.watches.add(folder: try folder("Zips"), toolID: "zip-unzip", presetName: nil))
        let options = try XCTUnwrap(m.preferences.watchedFolders.first?.options)
        XCTAssertFalse(String(decoding: options, as: UTF8.self).contains("hunter2"))
        XCTAssertFalse(String(decoding: Preferences.withoutSecrets(Data("{\"password\":\"x\",\"a\":1}".utf8)), as: UTF8.self).contains("password"))
        XCTAssertFalse(WatchCenter.tools.contains { $0.descriptor.acceptsLinks }, "web links can't be dropped in a folder")
    }

    func testFilesDroppedInAWatchedFolderAreRun() async throws {
        // Jobs update the Dock tile, which needs the shared application (a test process has none yet).
        _ = NSApplication.shared
        let m = model()
        let inbox = try folder("Drop")
        try Data("already here".utf8).write(to: inbox.appendingPathComponent("old.txt"))
        XCTAssertNil(m.watches.add(folder: inbox, toolID: "file-checksums", presetName: nil))
        // Added a moment ago, so old.txt counts as already there.
        m.preferences.watchedFolders[0].since = Date().addingTimeInterval(1)
        m.watches.sync()
        defer { m.watches.stopAll() }

        try await Task.sleep(nanoseconds: 1_500_000_000)
        try Data("abc".utf8).write(to: inbox.appendingPathComponent("new.txt"))
        let results = inbox.appendingPathComponent("FileCaddy")
        let expected = results.appendingPathComponent("new.txt.sha256")
        let deadline = Date().addingTimeInterval(25)
        while !FileManager.default.fileExists(atPath: expected.path) && Date() < deadline {
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: expected.path), "status: \(m.watches.status)")
        XCTAssertFalse(FileManager.default.fileExists(atPath: results.appendingPathComponent("old.txt.sha256").path),
                       "files already there are left alone")
        let text = try String(contentsOf: expected, encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"), text)
    }

    // MARK: Optimise Copied Images

    func testClipboardPolicyOnlyTouchesOnePlainPicture() {
        XCTAssertEqual(ClipboardImagePolicy.imageType(in: ["public.tiff", "public.png"]), "public.png", "PNG preferred")
        XCTAssertEqual(ClipboardImagePolicy.imageType(in: ["public.tiff", "public.html"]), "public.tiff")
        XCTAssertEqual(ClipboardImagePolicy.imageType(in: ["public.jpeg", "public.url"]), "public.jpeg")
        XCTAssertNil(ClipboardImagePolicy.imageType(in: ["public.utf8-plain-text"]))
        XCTAssertNil(ClipboardImagePolicy.imageType(in: ["public.file-url", "public.png"]), "a copied file in Finder")
        XCTAssertNil(ClipboardImagePolicy.imageType(in: ["com.compuserve.gif", "public.png"]), "GIFs keep their animation")
        XCTAssertNil(ClipboardImagePolicy.imageType(in: ["org.nspasteboard.ConcealedType", "public.png"]), "password managers")
        XCTAssertNil(ClipboardImagePolicy.imageType(in: [ClipboardImagePolicy.marker, "public.png"]), "its own result")
    }

    func testClipboardOptimiserIsOffByDefault() {
        let prefs = Preferences(defaults: defaults)
        XCTAssertFalse(prefs.optimiseCopiedImages)
        XCTAssertEqual(prefs.copiedImageStrength, "balanced")
        XCTAssertEqual(prefs.copiedImageMaxSide, 0)
        prefs.optimiseCopiedImages = true
        prefs.copiedImageMaxSide = 1920
        let reloaded = Preferences(defaults: defaults)
        XCTAssertTrue(reloaded.optimiseCopiedImages)
        XCTAssertEqual(reloaded.copiedImageMaxSide, 1920)
    }
}
