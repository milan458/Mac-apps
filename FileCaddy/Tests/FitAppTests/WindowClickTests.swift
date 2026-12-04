import AppKit
import FitCore
import FitTools
import SwiftUI
import XCTest
@testable import FitApp

/// Clicks real spots of the main window: decoration must never swallow clicks meant for the nav bar or a card.
@MainActor
final class WindowClickTests: XCTestCase {
    private func makeModel() async -> AppModel {
        let name = "click-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        let preferences = Preferences(defaults: defaults)
        preferences.hasSeenWelcome = true
        preferences.launcherEnabled = false
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        return AppModel(preferences: preferences,
                        license: LicenseManager(service: FakeLicenseService(), store: MemoryStore()),
                        history: FileHistory(defaults: defaults, directory: directory))
    }

    private func makeWindow(_ model: AppModel, _ size: NSSize) async -> NSWindow {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -9000, y: -9000), size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: RootView(model: model))
        window.setContentSize(size)
        window.orderFrontRegardless()
        try? await Task.sleep(for: .milliseconds(600))
        window.contentView?.layoutSubtreeIfNeeded()
        return window
    }

    /// `point` is measured from the window's top-left corner.
    private func click(_ window: NSWindow, _ point: CGPoint) async {
        let location = NSPoint(x: point.x, y: window.frame.height - point.y)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            window.sendEvent(event)
            try? await Task.sleep(for: .milliseconds(60))
        }
        try? await Task.sleep(for: .milliseconds(250))
    }

    private let size = NSSize(width: 1320, height: 840)

    func testNavBarTakesClicksOnEveryScreen() async {
        let model = await makeModel()
        let window = await makeWindow(model, size)
        defer { window.close() }
        // macOS shrinks a window that doesn't fit the screen, as on CI, so measure the real one.
        let railX = window.frame.width - NavRail.width / 2
        let starts: [AppModel.Route] = [.home, .files, .tools, .tool("compress-pdf"), .tool("trim")]
        let places: [AppModel.Route] = [.home, .tools, .files]
        for start in starts {
            for (index, place) in places.enumerated() {
                model.route = start
                try? await Task.sleep(for: .milliseconds(200))
                await click(window, CGPoint(x: railX, y: 48 + CGFloat(index) * 66))
                XCTAssertEqual(model.route, place, "from \(start)")
            }
        }
    }

    /// A row's star only changes Favourites; the rest of the row opens the tool.
    func testStarAddsAndRemovesFavourite() async throws {
        let model = await makeModel()
        model.route = .tools
        // A search shows the rows straight under the heading, with no filters or banners above them.
        model.searchText = "Compress Video"
        let first = try XCTUnwrap(model.search(model.searchText).first).id
        let window = await makeWindow(model, size)
        defer { window.close() }
        let before = model.preferences.isFavourite(first)
        // The first row in the centre column, as wide as the grid makes it.
        let room = window.frame.width - NavRail.width - WorkbenchLayout.sideWidth - WorkbenchLayout.leading - WorkbenchLayout.trailing
        let columns = max(1, ((room + 12) / (250 + 12)).rounded(.down))
        let width = (room - (columns - 1) * 12) / columns
        let top = WorkbenchLayout.top + ScreenHeading.height + 14 + 4
        let star = CGPoint(x: WorkbenchLayout.leading + width - 19, y: top + 19)
        await click(window, star)
        XCTAssertEqual(model.preferences.isFavourite(first), !before)
        XCTAssertEqual(model.route, .tools)
        await click(window, star)
        XCTAssertEqual(model.preferences.isFavourite(first), before)
        await click(window, CGPoint(x: WorkbenchLayout.leading + width / 2, y: top + 60))
        XCTAssertEqual(model.route, .tool(first))
    }

    func testDroppedFilesFilterTools() async {
        let model = await makeModel()
        let pdf = [URL(fileURLWithPath: "/a.pdf")], heic = [URL(fileURLWithPath: "/a.heic")], jpg = [URL(fileURLWithPath: "/a.jpg")]
        func names(_ files: [URL]) -> [String] { ToolCardItem.all.filter { $0.takes(files) }.map(\.id) }
        XCTAssertTrue(names(pdf).contains("compress-pdf"))
        XCTAssertFalse(names(pdf).contains("trim"))
        XCTAssertTrue(names(heic).contains("heic-to-jpg"))
        XCTAssertFalse(names(jpg).contains("heic-to-jpg"))
        model.toolFilterFiles = pdf
        model.open("merge-pdfs", files: pdf)
        XCTAssertTrue(model.toolFilterFiles.isEmpty)
        XCTAssertEqual(model.currentWorkspace?.files, pdf)
    }

    /// Clear adds no colour: every one of its window colours is a grey.
    func testClearThemeHasNoTint() throws {
        let theme = AppThemeID.clear
        for color in [theme.clearBase(dark: false), theme.clearBase(dark: true), theme.ground, theme.glowA, theme.glowB, theme.glowC, theme.stageGlowA, theme.accent] {
            for name in [NSAppearance.Name.aqua, .darkAqua] {
                try XCTUnwrap(NSAppearance(named: name)).performAsCurrentDrawingAppearance {
                    let c = NSColor(color).usingColorSpace(.sRGB)!
                    XCTAssertEqual(c.redComponent, c.greenComponent, accuracy: 0.005)
                    XCTAssertEqual(c.greenComponent, c.blueComponent, accuracy: 0.005)
                }
            }
        }
    }

    func testOneLetterSearchOnlyMatchesWordStarts() async {
        let model = await makeModel()
        let hits = model.search("p")
        XCTAssertFalse(hits.isEmpty)
        XCTAssertLessThan(hits.count, ToolCardItem.all.count * 3 / 4)
        XCTAssertNil(ToolSearch.score("p", name: "Compress Video"))
    }

    /// Close, minimise and zoom sit level with the logo and still take clicks.
    func testWindowButtonsSitBesideTheLogo() async throws {
        let model = await makeModel()
        let window = await makeWindow(model, NSSize(width: 1320, height: 840))
        defer { window.close() }
        for size in [NSSize(width: 1320, height: 840), NSSize(width: 1500, height: 900)] {
            window.setContentSize(size)
            try? await Task.sleep(for: .milliseconds(300))
            let frameView = try XCTUnwrap(window.contentView?.superview)
            for (index, type) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].enumerated() {
                let button = try XCTUnwrap(window.standardWindowButton(type))
                let frame = button.convert(button.bounds, to: nil)
                XCTAssertGreaterThanOrEqual(frame.minX, WorkbenchLayout.leading + CGFloat(index) * 18, "\(index)")
                XCTAssertLessThan(frame.maxX, WorkbenchLayout.leading + 68, "\(index)")
                XCTAssertEqual(window.frame.height - frame.midY, Theme.gap + WindowButtons.rowHeight / 2, accuracy: 1, "\(index)")
                let hit = frameView.hitTest(frameView.convert(NSPoint(x: frame.midX, y: frame.midY), from: nil))
                XCTAssertTrue(hit === button, "\(index): \(String(describing: hit))")
            }
            // Everything else along the top belongs to the app, not to the title bar.
            let content = try XCTUnwrap(window.contentView)
            for x in stride(from: CGFloat(130), to: size.width - 20, by: 40) {
                for y in [CGFloat(34), 50] {
                    let hit = frameView.hitTest(frameView.convert(NSPoint(x: x, y: window.frame.height - y), from: nil))
                    XCTAssertTrue(hit?.isDescendant(of: content) == true, "\(x), \(y): \(String(describing: hit))")
                }
            }
        }
    }
}
