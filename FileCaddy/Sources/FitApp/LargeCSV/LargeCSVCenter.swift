import AppKit
import FitCore
import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Open Large CSV: shows a CSV or TSV of any size in its own window. The file is mapped into
/// memory, not read into it, and indexed once (`LargeCSVFile`, FitCore), so the table only reads
/// the rows on screen. Not a file tool (it makes no files), so it isn't in `ToolRegistry`; like
/// Snip Screen it has a card on the Tools screen, a place in search and the Tools menu.
@MainActor
public final class LargeCSVCenter {
    public nonisolated static let id = "open-large-csv"
    public nonisolated static let descriptor = ToolDescriptor(
        id: id,
        name: "Open Large CSV",
        summary: "Look through a CSV with millions of rows and search it, without waiting for it to load.",
        categories: [.files],
        accepts: [],
        keywords: ["csv", "tsv", "large csv", "big csv", "huge csv", "csv viewer", "open csv", "too big for excel",
                   "million rows", "browse", "search", "data", "log"],
        pickerRank: 60
    )
    public nonisolated static let extensions: Set<String> = ["csv", "tsv", "txt"]

    private let preferences: Preferences
    private var windows: [LargeCSVWindowController] = []

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    /// Opens each file in a window (or brings its window forward). No files: asks for one.
    public func open(_ urls: [URL] = []) {
        let chosen = urls.isEmpty ? Self.choose() : urls
        guard !chosen.isEmpty else { return }
        let files = chosen.filter { Self.extensions.contains($0.pathExtension.lowercased()) }
        guard !files.isEmpty else {
            let alert = NSAlert()
            alert.messageText = "Open Large CSV opens .csv, .tsv and .txt files."
            alert.informativeText = "For an Excel file, use Convert Spreadsheets to make a CSV first."
            alert.runModal()
            return
        }
        preferences.noteUsed(Self.id)
        for url in files {
            let key = url.standardizedFileURL
            if let existing = windows.first(where: { $0.viewer.url == key }) {
                existing.window.makeKeyAndOrderFront(nil)
                continue
            }
            let controller = LargeCSVWindowController(viewer: LargeCSVViewer(url: key)) { [weak self] closed in
                self?.windows.removeAll { $0 === closed }
            }
            windows.append(controller)
            controller.show()
            controller.viewer.load()
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    static func choose() -> [URL] {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.commaSeparatedText, .tabSeparatedText, .plainText]
        panel.message = "Choose a CSV file to look through"
        panel.prompt = "Open"
        return panel.runModal() == .OK ? panel.urls : []
    }
}

/// One viewer window.
@MainActor
final class LargeCSVWindowController: NSObject, NSWindowDelegate {
    let viewer: LargeCSVViewer
    let window: NSWindow
    private let onClose: (LargeCSVWindowController) -> Void

    init(viewer: LargeCSVViewer, onClose: @escaping (LargeCSVWindowController) -> Void) {
        self.viewer = viewer
        self.onClose = onClose
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 640),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: true)
        super.init()
        window.title = viewer.url.lastPathComponent
        window.representedURL = viewer.url
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 560, height: 320)
        window.tabbingMode = .preferred
        window.delegate = self
        window.contentView = NSHostingView(rootView: LargeCSVView(viewer: viewer))
    }

    func show() {
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        viewer.close()
        onClose(self)
    }
}
