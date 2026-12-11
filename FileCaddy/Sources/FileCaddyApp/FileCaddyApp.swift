import AppKit
import Combine
import Observation
import FitApp
import FitTools
import SwiftUI
#if canImport(Sparkle)
import Sparkle
#endif

/// The app entry point. Built two ways:
/// - Xcode project (project.yml): a signed .app bundle with Sparkle updates, Dock, notifications.
/// - `swift run FileCaddyApp`: unbundled, for quick UI checks (no notifications or updates).
@main
struct FileCaddyMain: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    #if canImport(Sparkle)
    private let updaterController = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    #endif

    var body: some Scene {
        Window("FileCaddy", id: AppDelegate.mainWindowID) {
            RootView(model: delegate.model)
                .onOpenURL { delegate.model.handleLink($0) }
                .background(WindowReopener { delegate.reopenMainWindow = $0 })
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1320, height: 840)
        .commands {
            AppCommands(model: delegate.model)
            #if canImport(Sparkle)
            CommandGroup(after: .appInfo) {
                CheckForUpdatesView(updater: updaterController.updater)
            }
            #endif
        }

        Settings {
            SettingsView(model: delegate.model)
                .environment(delegate.model)
        }
    }
}

/// Hands the app delegate a way to reopen the main window (clicking the Dock icon after
/// closing it), since only views can use `openWindow`.
private struct WindowReopener: View {
    @Environment(\.openWindow) private var openWindow
    let install: (@escaping () -> Void) -> Void

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onAppear { install { openWindow(id: AppDelegate.mainWindowID) } }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static let mainWindowID = "main"

    let model = AppModel()
    var reopenMainWindow: (() -> Void)?
    private var launcher: LauncherController?
    private var services: FinderServices?

    /// Tools offered in the Dock menu (the Dock menu is always available, per Apple's guidelines).
    private let dockTools = ["compress-video", "compress-pdf", "compress-images", "convert-images", "merge-pdfs", "trim"]

    /// filecaddy:// links arrive as "get URL" Apple events. SwiftUI installs its own handler for them
    /// and never forwards them to `application(_:open:)`, so take them directly, before and after
    /// SwiftUI sets up (a link can be what launched the app).
    func applicationWillFinishLaunching(_ notification: Notification) {
        installURLHandler()
    }

    private func installURLHandler() {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleGetURL(_:withReply:)),
                                                     forEventClass: AEEventClass(kInternetEventClass),
                                                     andEventID: AEEventID(kAEGetURL))
    }

    @objc private func handleGetURL(_ event: NSAppleEventDescriptor, withReply reply: NSAppleEventDescriptor) {
        guard let text = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let url = URL(string: text) else { return }
        if model.handleLink(url) { showMainWindow() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installURLHandler()
        Task { await model.license.refreshIfNeeded() }

        // Finder right-click › Services.
        let services = FinderServices(model: model) { [weak self] in self?.showMainWindow() }
        NSApp.servicesProvider = services
        NSUpdateDynamicServices()
        self.services = services

        // ⌃⌥Space quick launcher, following the Settings switch.
        launcher = LauncherController(model: model) { [weak self] in self?.showMainWindow() }
        followLauncherSetting()
        // Snip Screen's own shortcut, off until it's set in Settings › Snip.
        followSnipShortcut()
        // Watched Folders and Optimise Copied Images, following Settings › Automatic.
        followAutomatic()
    }

    private func followAutomatic() {
        withObservationTracking {
            model.watches.sync()
            model.clipboard.sync()
            _ = model.preferences.watchedFolders
            _ = model.preferences.optimiseCopiedImages
        } onChange: { [weak self] in
            Task { @MainActor in self?.followAutomatic() }
        }
    }

    private func followSnipShortcut() {
        withObservationTracking {
            model.snips.syncHotKey()
            _ = model.preferences.snipShortcut
        } onChange: { [weak self] in
            Task { @MainActor in self?.followSnipShortcut() }
        }
    }

    private func followLauncherSetting() {
        withObservationTracking {
            launcher?.syncHotKey()
            _ = model.preferences.launcherEnabled
        } onChange: { [weak self] in
            Task { @MainActor in self?.followLauncherSetting() }
        }
    }

    /// Files dropped on the Dock icon or opened with "Open With › FileCaddy".
    /// filecaddy://activate?key=… links (the website's thank-you page) go to the model, which asks first.
    func application(_ application: NSApplication, open urls: [URL]) {
        let links = urls.filter { $0.scheme?.lowercased() == "filecaddy" }
        links.forEach { model.handleLink($0) }
        let files = urls.filter { $0.isFileURL }
        if !files.isEmpty { model.receive(files) }
        showMainWindow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showMainWindow() }
        return true
    }

    /// Jobs keep running with the window closed, so closing the last window doesn't quit.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.jobs.isBusy else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Files are still being processed."
        alert.informativeText = "If you quit now, unfinished files are stopped and nothing half-done is saved. Your originals are untouched either way."
        alert.addButton(withTitle: "Keep Working")
        alert.addButton(withTitle: "Quit Anyway")
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        let snip = NSMenuItem(title: SnipCenter.descriptor.name, action: #selector(snipFromMenu(_:)), keyEquivalent: "")
        snip.target = self
        menu.addItem(snip)
        let record = NSMenuItem(title: model.recorder.isRecording ? "Stop Recording" : RecordCenter.descriptor.name,
                                action: #selector(recordFromMenu(_:)), keyEquivalent: "")
        record.target = self
        menu.addItem(record)
        menu.addItem(.separator())
        for id in dockTools {
            guard let tool = ToolRegistry.tool(id: id) else { continue }
            let item = NSMenuItem(title: tool.descriptor.name, action: #selector(openToolFromMenu(_:)), keyEquivalent: "")
            item.representedObject = id
            item.target = self
            menu.addItem(item)
        }
        return menu
    }

    @objc private func snipFromMenu(_ sender: NSMenuItem) {
        model.snips.capture(.region)
    }

    @objc private func recordFromMenu(_ sender: NSMenuItem) {
        model.recorder.start()
    }

    @objc private func openToolFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        model.open(id)
        showMainWindow()
    }

    private func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix(Self.mainWindowID) == true && $0.canBecomeMain }) {
            window.makeKeyAndOrderFront(nil)
        } else {
            reopenMainWindow?()
        }
    }
}

#if canImport(Sparkle)
/// "Check for Updates…" menu item, following Sparkle's SwiftUI guide.
final class CheckForUpdatesViewModel: ObservableObject {
    @Published var canCheckForUpdates = false

    init(updater: SPUUpdater) {
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheckForUpdates)
    }
}

struct CheckForUpdatesView: View {
    @ObservedObject private var viewModel: CheckForUpdatesViewModel
    private let updater: SPUUpdater

    init(updater: SPUUpdater) {
        self.updater = updater
        self.viewModel = CheckForUpdatesViewModel(updater: updater)
    }

    var body: some View {
        Button("Check for Updates…", action: updater.checkForUpdates)
            .disabled(!viewModel.canCheckForUpdates)
    }
}
#endif
