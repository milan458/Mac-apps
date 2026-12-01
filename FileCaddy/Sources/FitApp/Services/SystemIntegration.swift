import AppKit
import Foundation
import UserNotifications

/// The macOS side effects of running jobs: keeping the Mac awake, Dock tile progress,
/// notifications and Finder reveals. Notifications need a real app bundle, so they are
/// skipped when running unbundled (`swift run FileCaddyApp`).
@MainActor
public final class SystemIntegration: NSObject {
    private var activity: NSObjectProtocol?
    private var runningJobs = 0
    private var askedForNotifications = false
    private let dockView = DockProgressView()

    var hasBundle: Bool { Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app" }

    // MARK: Keep awake

    func jobStarted() {
        runningJobs += 1
        if activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled],
                                                             reason: "Processing files")
        }
        requestNotificationPermissionIfNeeded()
    }

    func jobEnded() {
        runningJobs = max(0, runningJobs - 1)
        if runningJobs == 0, let a = activity {
            ProcessInfo.processInfo.endActivity(a)
            activity = nil
        }
    }

    // MARK: Dock

    /// nil hides the progress bar.
    func setDockProgress(_ fraction: Double?) {
        let tile = NSApp.dockTile
        if let fraction {
            dockView.fraction = fraction
            if tile.contentView !== dockView { tile.contentView = dockView }
            tile.badgeLabel = nil
        } else {
            tile.contentView = nil
        }
        tile.display()
    }

    // MARK: Finder

    func reveal(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    // MARK: Notifications

    /// Asked on the first job, not at launch.
    private func requestNotificationPermissionIfNeeded() {
        guard hasBundle, !askedForNotifications else { return }
        askedForNotifications = true
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func notify(title: String, body: String, reveal files: [URL]) {
        guard hasBundle else { return }
        // Only when the user isn't already looking at the app.
        guard !NSApp.isActive else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.userInfo = ["reveal": files.map(\.path)]
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { _ in }
    }
}

extension SystemIntegration: UNUserNotificationCenterDelegate {
    nonisolated public func userNotificationCenter(_ center: UNUserNotificationCenter,
                                                   didReceive response: UNNotificationResponse,
                                                   withCompletionHandler completionHandler: @escaping () -> Void) {
        let paths = response.notification.request.content.userInfo["reveal"] as? [String] ?? []
        Task { @MainActor in
            NSApp.activate(ignoringOtherApps: true)
            if !paths.isEmpty {
                NSWorkspace.shared.activateFileViewerSelecting(paths.map { URL(fileURLWithPath: $0) })
            }
        }
        completionHandler()
    }
}

/// App icon with a progress bar along the bottom, like Finder copies.
final class DockProgressView: NSView {
    var fraction: Double = 0 { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        NSApp.applicationIconImage?.draw(in: bounds)
        let bar = NSRect(x: bounds.width * 0.1, y: bounds.height * 0.08, width: bounds.width * 0.8, height: bounds.height * 0.1)
        let track = NSBezierPath(roundedRect: bar, xRadius: bar.height / 2, yRadius: bar.height / 2)
        NSColor.black.withAlphaComponent(0.55).setFill()
        track.fill()
        var filled = bar.insetBy(dx: 2, dy: 2)
        filled.size.width = max(filled.height, filled.width * CGFloat(min(max(fraction, 0), 1)))
        let fill = NSBezierPath(roundedRect: filled, xRadius: filled.height / 2, yRadius: filled.height / 2)
        NSColor.controlAccentColor.setFill()
        fill.fill()
    }
}
