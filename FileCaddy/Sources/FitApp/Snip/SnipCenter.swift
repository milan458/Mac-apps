import AppKit
import CoreGraphics
import FitCore
import Foundation
import ImageIO
import Observation
import SwiftUI

/// Snip Screen: captures part of the screen with macOS's own `screencapture` (it draws the
/// crosshair, handles several displays and Space-to-pick-a-window), then opens the snip in a small
/// editor window. Not a file tool: it has no input files, so it isn't in `ToolRegistry`, but it
/// has a card on the Tools screen, a place in search, the Tools menu, the Dock menu, and an
/// optional system-wide shortcut.
@MainActor
@Observable
public final class SnipCenter {
    public nonisolated static let id = "snip-screen"
    public nonisolated static let descriptor = ToolDescriptor(
        id: id,
        name: "Snip Screen",
        summary: "Capture part of the screen, a window or the whole screen, then mark it up, copy, save or pin it.",
        categories: [.images],
        accepts: [],
        keywords: ["screenshot", "snipping tool", "snip", "screen capture", "capture screen", "screen grab", "grab",
                   "print screen", "annotate", "mark up", "pin", "copy text from screen"],
        pickerRank: 99
    )
    /// The delays offered in menus, in seconds.
    public nonisolated static let delays = [3, 5, 10]

    private let preferences: Preferences
    public private(set) var isCapturing = false
    /// Open snips; each has its own window.
    @ObservationIgnored private var editors: [SnipEditorController] = []
    @ObservationIgnored private var hotKey: HotKey?

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    // MARK: Shortcut

    /// Registers the system-wide shortcut chosen in Settings, or none.
    public func syncHotKey() {
        hotKey?.unregister()
        hotKey = nil
        guard let shortcut = preferences.snipShortcut, shortcut.problem == nil else {
            preferences.snipShortcutTaken = false
            return
        }
        hotKey = HotKey(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers) { [weak self] in self?.capture(.region) }
        preferences.snipShortcutTaken = hotKey == nil
    }

    /// While Settings records a new shortcut, the old one mustn't fire.
    public func pauseHotKey() {
        hotKey?.unregister()
        hotKey = nil
    }

    // MARK: Capturing

    /// Starts a snip. `delay` seconds first gives time to open a menu or hover a tooltip.
    public func capture(_ mode: SnipMode = .region, delay: Int = 0) {
        guard !isCapturing else { return }
        isCapturing = true
        preferences.noteUsed(Self.id)
        Task { @MainActor in
            await run(mode, delay: delay)
            isCapturing = false
        }
    }

    private func run(_ mode: SnipMode, delay: Int) async {
        guard ensurePermission() else { return }
        // Started from FileCaddy's own window: get out of the way, as the Snipping Tool does.
        let wasActive = NSApp.isActive
        if wasActive {
            NSApp.hide(nil)
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000) }

        let file = FileManager.default.temporaryDirectory.appendingPathComponent("FileCaddy Snip \(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        let date = Date()
        await Self.screencapture(Self.arguments(for: mode, screen: Self.screenIndexUnderPointer()) + [file.path])

        if wasActive { NSApp.unhide(nil) }
        // Esc while choosing leaves no file: nothing to do.
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              // Decoded now: the temporary file is deleted when this returns.
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { return }
        let scale = Self.pixelsPerPoint(source)
        open(image, scale: scale, date: date)
    }

    /// The arguments for /usr/sbin/screencapture, before the output file.
    static func arguments(for mode: SnipMode, screen: Int?) -> [String] {
        switch mode {
        case .region: return ["-i"]
        case .window: return ["-i", "-w"]
        case .screen: return screen.map { ["-D", String($0)] } ?? []
        }
    }

    /// The display the pointer is on, counted from 1 as `screencapture -D` does; nil with one display.
    static func screenIndexUnderPointer() -> Int? {
        let screens = NSScreen.screens
        guard screens.count > 1 else { return nil }
        let mouse = NSEvent.mouseLocation
        guard let index = screens.firstIndex(where: { NSMouseInRect(mouse, $0.frame, false) }) else { return nil }
        return index + 1
    }

    /// Retina captures are saved at 144 dpi: two pixels per point.
    static func pixelsPerPoint(_ source: CGImageSource) -> CGFloat {
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let dpi = (props?[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? 72
        return CGFloat(max(1, min(4, (dpi / 72).rounded())))
    }

    private static func screencapture(_ arguments: [String]) async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = arguments
            process.terminationHandler = { _ in cont.resume() }
            do {
                try process.run()
            } catch {
                cont.resume()
            }
        }
    }

    /// macOS only lets an app capture other apps' windows with Screen Recording permission. Without
    /// it a snip shows just the desktop, so say so first (and let macOS ask, the first time).
    private func ensurePermission() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        if CGRequestScreenCaptureAccess() { return true }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Allow FileCaddy to capture the screen"
        alert.informativeText = "To snip other apps' windows, turn on FileCaddy in System Settings › Privacy & Security › Screen Recording (on macOS 15, “Screen & System Audio Recording”), then quit and reopen FileCaddy. Snips never leave your Mac."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Snip Anyway")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
            return false
        case .alertSecondButtonReturn:
            return true
        default:
            return false
        }
    }

    // MARK: Editors

    /// Opens a picture in a snip editor window.
    public func open(_ image: CGImage, scale: CGFloat = 2, date: Date = Date()) {
        let editor = SnipEditor(image: image, scale: scale, date: date, preferences: preferences)
        editor.onNewSnip = { [weak self] mode, delay in self?.capture(mode, delay: delay) }
        let controller = SnipEditorController(editor: editor) { [weak self] closed in
            self?.editors.removeAll { $0 === closed }
        }
        editors.append(controller)
        controller.show()
    }
}
