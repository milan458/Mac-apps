import FitCore
import FitTools
import Foundation
import XCTest
@testable import FitApp

/// Scripted licence server.
final class FakeLicenseService: LicenseService, @unchecked Sendable {
    var activateResult: Result<String, ToolFailure> = .success("inst_1")
    var validateResult: Result<Bool, ToolFailure> = .success(true)
    var deactivated = false

    func activate(key: String, deviceName: String) async throws -> String { try activateResult.get() }
    func validate(key: String, instanceID: String?) async throws -> Bool { try validateResult.get() }
    func deactivate(key: String, instanceID: String) async throws { deactivated = true }
}

final class Clock: @unchecked Sendable {
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    func advance(days: Double) { now = now.addingTimeInterval(days * 86_400) }
}

@MainActor
final class LicensingTests: XCTestCase {
    let paid = ToolDescriptor(id: "p", name: "Paid", summary: "", categories: [.video], accepts: [.video])

    func make(_ service: FakeLicenseService = FakeLicenseService(), store: MemoryStore = MemoryStore(), clock: Clock) -> LicenseManager {
        LicenseManager(service: service, store: store, now: { clock.now })
    }

    func testFreeTrialStartsOnFirstLaunchAndEndsAfterSevenDays() {
        let clock = Clock()
        let store = MemoryStore()
        let m = make(store: store, clock: clock)
        XCTAssertEqual(m.state, .trial(daysLeft: 7))
        XCTAssertTrue(m.canUse(paid))
        XCTAssertFalse(m.isLicensed)
        XCTAssertEqual(m.trialDaysLeft, 7)

        clock.advance(days: 6.5)
        XCTAssertEqual(make(store: store, clock: clock).state, .trial(daysLeft: 1), "later launches don't restart it")
        clock.advance(days: 0.5)
        let ended = make(store: store, clock: clock)
        XCTAssertEqual(ended.state, .unlicensed)
        XCTAssertFalse(ended.canUse(paid))
        XCTAssertNil(ended.trialDaysLeft)
    }

    func testNoTrialForAMacThatWasActivatedBefore() {
        let clock = Clock()
        let store = MemoryStore([.licenseKey: "KEY-0001", .lastValidated: "0"])
        clock.advance(days: 1)
        let m = make(store: store, clock: clock)
        XCTAssertNil(store.get(.trialStarted))
        XCTAssertEqual(m.state, .unlicensed, "a lapsed licence doesn't turn into a trial")
    }

    func testActivateUnlocksAndMasksKey() async {
        let clock = Clock()
        let store = MemoryStore()
        let m = make(store: store, clock: clock)
        XCTAssertEqual(m.state, .trial(daysLeft: 7))
        await m.activate(key: "  ABCD-EFGH-1234  ")
        XCTAssertEqual(m.state, .licensed(maskedKey: "••••1234"))
        XCTAssertEqual(store.get(.instanceID), "inst_1")
        XCTAssertTrue(m.canUse(paid))
    }

    func testActivationErrorsAreShown() async {
        let clock = Clock()
        let service = FakeLicenseService()
        service.activateResult = .failure(ToolFailure("This key is already active on its maximum number of Macs."))
        let m = make(service, clock: clock)
        await m.activate(key: "KEY")
        XCTAssertEqual(m.lastError, "This key is already active on its maximum number of Macs.")
        if case .licensed = m.state { XCTFail("must not unlock") }
        await m.activate(key: "   ")
        XCTAssertNotNil(m.lastError)
    }

    func testOfflineGraceThenRevalidation() async {
        let clock = Clock()
        let store = MemoryStore()
        let service = FakeLicenseService()
        let m = make(service, store: store, clock: clock)
        await m.activate(key: "KEY-0001")

        // Offline for 50 days: still licensed (30 days between checks + 30 days grace).
        clock.advance(days: 50)
        service.validateResult = .failure(ToolFailure("offline"))
        await m.refreshIfNeeded()
        XCTAssertTrue(m.isLicensed)

        // Offline past the grace period: locked until a check succeeds.
        clock.advance(days: 15)
        await m.refreshIfNeeded()
        XCTAssertEqual(m.state, .unlicensed)

        // Back online and still valid: licensed again.
        service.validateResult = .success(true)
        await m.refreshIfNeeded()
        XCTAssertTrue(m.isLicensed)
    }

    func testRevokedKeyIsRemoved() async {
        let clock = Clock()
        let service = FakeLicenseService()
        let m = make(service, clock: clock)
        await m.activate(key: "KEY-0001")
        clock.advance(days: 31)
        service.validateResult = .success(false)
        await m.refreshIfNeeded()
        XCTAssertFalse(m.isLicensed)
        XCTAssertNotNil(m.lastError)
    }

    func testDeactivateFreesTheMac() async {
        let clock = Clock()
        let service = FakeLicenseService()
        let store = MemoryStore()
        let m = make(service, store: store, clock: clock)
        await m.activate(key: "KEY-0001")
        await m.deactivate()
        XCTAssertTrue(service.deactivated)
        XCTAssertNil(store.get(.licenseKey))
        XCTAssertFalse(m.isLicensed)
    }
}

@MainActor
final class AppModelTests: XCTestCase {
    var dir: URL!
    var defaults: UserDefaults!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("appmodel-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: "FitAppTests-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func file(_ name: String) throws -> URL {
        let u = dir.appendingPathComponent(name)
        try Data("x".utf8).write(to: u)
        return u
    }

    func model() -> AppModel {
        AppModel(preferences: Preferences(defaults: defaults),
                 license: LicenseManager(service: FakeLicenseService(), store: Self.licensedStore(), now: Date.init),
                 history: FileHistory(defaults: defaults, directory: dir))
    }

    /// A Mac with an active licence, so tools run.
    static func licensedStore() -> MemoryStore {
        MemoryStore([.licenseKey: "TEST-0001", .instanceID: "inst_1", .lastValidated: String(Date().timeIntervalSince1970)])
    }

    func testActivationLinkAsksFirstThenActivates() async {
        let m = AppModel(preferences: Preferences(defaults: defaults),
                         license: LicenseManager(service: FakeLicenseService(), store: MemoryStore(), now: Date.init),
                         history: FileHistory(defaults: defaults, directory: dir))
        XCTAssertFalse(m.handleLink(URL(string: "https://filecaddy.app/activate?key=x")!))
        XCTAssertFalse(m.handleLink(URL(string: "filecaddy://activate")!))
        XCTAssertNil(m.pendingLicenseKey)
        XCTAssertTrue(m.handleLink(URL(string: "filecaddy://activate?key=ABCD-1234%2CEFGH-5678")!))
        XCTAssertEqual(m.pendingLicenseKey, "ABCD-1234")
        XCTAssertFalse(m.license.isLicensed, "nothing is activated until the person confirms")
        await m.activatePendingKey()
        XCTAssertNil(m.pendingLicenseKey)
        XCTAssertTrue(m.license.isLicensed)
        XCTAssertNotNil(m.licenseNotice)
    }

    func testDropOnHomeGoesToPickerWithSuggestions() throws {
        let m = model()
        m.receive([try file("a.mov"), try file("b.mp4")])
        XCTAssertEqual(m.route, .dropped)
        XCTAssertEqual(m.dropped.count, 2)
        XCTAssertEqual(m.suggestions.first?.id, "compress-video")
    }

    func testDropOnToolScreenAddsAcceptedFilesOnly() throws {
        let m = model()
        m.open("compress-pdf")
        m.receive([try file("a.pdf"), try file("b.mov")])
        let w = try XCTUnwrap(m.currentWorkspace)
        XCTAssertEqual(w.files.map(\.lastPathComponent), ["a.pdf"])
        XCTAssertNotNil(w.rejectedNotice)
    }

    func testFoldersExpandAndDuplicatesDrop() throws {
        let sub = dir.appendingPathComponent("sub")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let a = try file("a.png")
        try Data("y".utf8).write(to: sub.appendingPathComponent("b.png"))
        try Data("z".utf8).write(to: sub.appendingPathComponent(".hidden.png"))
        let files = FileIntake.expand([dir, a])
        XCTAssertEqual(Set(files.map(\.lastPathComponent)), ["a.png", "b.png"])
    }

    func testShortcutOpensToolWithPreset() {
        let m = model()
        m.open("heic-to-jpg")
        XCTAssertEqual(m.route, .tool("convert-images"))
        XCTAssertEqual(m.currentWorkspace?.options.presetName, "JPG")
    }

    func testFitUnderCardRoutesByKind() throws {
        let m = model()
        m.fitUnder(SizeTargets.discord, files: [try file("clip.mov"), try file("doc.pdf")])
        XCTAssertEqual(m.route, .tool("compress-video"))
        XCTAssertEqual(m.workspace(for: "compress-video")?.options.string("fitUnder"), "discord")
        XCTAssertEqual(m.workspace(for: "compress-pdf")?.files.count, 1)
    }

    func testLockedToolAsksToBuyInsteadOfRunning() throws {
        let clock = Clock()
        // The free trial started 8 days ago, so it has ended.
        let store = MemoryStore([.trialStarted: String(clock.now.timeIntervalSince1970 - 8 * 86_400)])
        let m = AppModel(preferences: Preferences(defaults: defaults),
                         license: LicenseManager(service: FakeLicenseService(), store: store, now: { clock.now }))
        m.open("compress-video", files: [try file("clip.mov")])
        XCTAssertNil(m.run(try XCTUnwrap(m.currentWorkspace)))
        XCTAssertTrue(m.showingPurchase)
        XCTAssertTrue(m.jobs.sessions.isEmpty)
    }

    func testTypedWebAddressesSaveToDownloads() throws {
        let link = try WebLinks.makeLinkFile(for: "example.com/page")
        defer { try? FileManager.default.removeItem(at: link.deletingLastPathComponent()) }
        guard case .folder(let folder) = JobCenter.location(for: [link], preferred: .nextToOriginal) else {
            return XCTFail("typed links must not be saved next to their temporary link file")
        }
        XCTAssertEqual(folder.lastPathComponent, "Downloads")
        let chosen = URL(fileURLWithPath: "/tmp/out", isDirectory: true)
        XCTAssertEqual(JobCenter.location(for: [link], preferred: .folder(chosen)), .folder(chosen))
        XCTAssertEqual(JobCenter.location(for: [try file("page.webloc")], preferred: .nextToOriginal), .nextToOriginal)
    }

    func testOptionsAreRememberedWithoutSecrets() throws {
        let prefs = Preferences(defaults: defaults)
        prefs.saveOptions(Data(#"{"password":"hunter2","level":"strong"}"#.utf8), for: "compress-pdf")
        let saved = try XCTUnwrap(prefs.savedOptions(for: "compress-pdf"))
        let obj = try XCTUnwrap(try JSONSerialization.jsonObject(with: saved) as? [String: Any])
        XCTAssertNil(obj["password"])
        XCTAssertEqual(obj["level"] as? String, "strong")
    }

    func testRecentsAreCappedAndOrdered() {
        let prefs = Preferences(defaults: defaults)
        for id in ["a", "b", "c", "d", "e", "f", "b"] { prefs.noteUsed(id) }
        XCTAssertEqual(prefs.recents, ["b", "f", "e", "d", "c"])
    }

    func testOptionsDocumentKeepsIntsAndRemovesOptionals() throws {
        let doc = OptionsDocument(data: Data(#"{"longEdge":1600,"quality":0.8,"fitUnder":"discord"}"#.utf8))
        doc.stringBinding("fitUnder", optional: true).wrappedValue = ""
        doc.intBinding("longEdge", default: 0).wrappedValue = 800
        let json = String(decoding: try doc.data(), as: UTF8.self)
        XCTAssertEqual(json, #"{"longEdge":800,"quality":0.8}"#)
        XCTAssertNil(doc.presetName)
    }
}
