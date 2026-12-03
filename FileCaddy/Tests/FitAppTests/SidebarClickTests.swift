import AppKit
import FitCore
import FitTools
import SwiftUI
import XCTest
@testable import FitApp

/// Clicks real spots of the main window: decoration must never swallow clicks meant for the sidebar.
@MainActor
final class SidebarClickTests: XCTestCase {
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

    func testSidebarRowsTakeClicksOnEveryScreen() async {
        let model = await makeModel()
        let window = await makeWindow(model, NSSize(width: 1320, height: 840))
        defer { window.close() }
        let starts: [AppModel.Route] = [.home, .files, .tool("compress-pdf"), .tool("trim")]
        // The kinds of tools start at the same height on every screen: 34 points apart.
        for start in starts {
            for (index, category) in ToolCategory.allCases.enumerated() {
                model.route = start
                model.toolFilter = nil
                try? await Task.sleep(for: .milliseconds(200))
                await click(window, CGPoint(x: 90, y: SidebarClickTests.firstRowY + CGFloat(index) * 34))
                XCTAssertEqual(model.route, .tools, "\(category) from \(start)")
                XCTAssertEqual(model.toolFilter, category, "\(category) from \(start)")
            }
        }
    }

    /// Close, minimise and zoom sit inside the sidebar, level with its own buttons, and still take clicks.
    func testWindowButtonsSitInTheSidebar() async throws {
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
                XCTAssertGreaterThanOrEqual(frame.minX, Theme.gap + 12 + CGFloat(index) * 18, "\(index)")
                XCTAssertLessThan(frame.maxX, Theme.gap + 90, "\(index)")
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

    static let firstRowY: CGFloat = 168
}
