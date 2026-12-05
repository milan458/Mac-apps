import AppKit
import AVFoundation
import FitCore
import FitTools
import Foundation
import Observation
import ScreenCaptureKit
import SwiftUI

/// What Record Screen captures.
public enum RecordTarget: String, CaseIterable, Identifiable, Sendable {
    case screen, window, area
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .screen: return "Whole screen"
        case .window: return "One window"
        case .area: return "An area"
        }
    }
}

/// How the recording is saved: a size target from Compress Video, or full quality.
public enum RecordFinish: String, CaseIterable, Identifiable, Sendable {
    case email, discord, sharp
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .email: return "Email 25 MB"
        case .discord: return "Discord 20 MB"
        case .sharp: return "Sharp"
        }
    }
    public var detail: String {
        switch self {
        case .email: return "Fits Gmail and Outlook attachments"
        case .discord: return "Fits Discord's free upload limit"
        case .sharp: return "Full resolution, small MP4"
        }
    }

    /// Screen Recording to MP4's options for this choice (the Compress Video engine tuned for
    /// screen content, with Compress Video's size targets).
    public func options() throws -> Data {
        guard let tool = ToolRegistry.tool(id: RecordCenter.finishingToolID) else { throw ToolFailure("Screen Recording to MP4 is missing.") }
        switch self {
        case .email: return try OptionsCoding.overlay(try tool.defaultOptionsJSON(), assignments: ["fitUnder=\"email\""])
        case .discord: return try OptionsCoding.overlay(try tool.defaultOptionsJSON(), assignments: ["fitUnder=\"discord\""])
        case .sharp: return try tool.presetJSON(named: "Sharp") ?? tool.defaultOptionsJSON()
        }
    }
}

/// Record Screen: records the whole screen, one window or an area with ScreenCaptureKit, with the
/// Mac's sound and the microphone if wanted, then makes a small MP4 with Screen Recording to MP4
/// (Compress Video's engine and size targets: Email 25 MB, Discord 20 MB or Sharp). Like Snip
/// Screen it has no input files, so it isn't in `ToolRegistry`: it has a card on the Tools
/// screen, a place in search, the Tools menu and the Dock menu. A menu bar button stops it.
@MainActor
@Observable
public final class RecordCenter {
    public nonisolated static let id = "record-screen"
    public nonisolated static let finishingToolID = "screen-recording-to-mp4"
    public nonisolated static let descriptor = ToolDescriptor(
        id: id,
        name: "Record Screen",
        summary: "Record the whole screen, a window or an area, with sound if you like, and save a small MP4.",
        categories: [.video],
        accepts: [],
        keywords: ["screen recorder", "record screen", "screen recording", "how to screen record on mac", "screen record",
                   "screencast", "record my screen", "record a window", "capture video", "video capture", "record with audio",
                   "loom", "tutorial", "demo"],
        pickerRank: 99
    )

    public enum State: Equatable {
        case idle, choosing, recording(since: Date), saving
    }

    private let preferences: Preferences
    private let jobs: JobCenter
    public private(set) var state: State = .idle
    /// Choices in the setup window, kept for next time while the app runs.
    public var target: RecordTarget = .screen
    public var systemAudio = false
    public var microphone = false
    public var finish: RecordFinish = .email
    /// Windows that can be recorded, for the setup window's menu.
    public private(set) var windows: [RecordableWindow] = []
    public var selectedWindow: CGWindowID?
    /// Called with the processing session, so the app can show its progress.
    @ObservationIgnored public var onProcessing: ((JobSession) -> Void)?

    @ObservationIgnored private var setupWindow: NSPanel?
    @ObservationIgnored private var areaPicker: AreaPicker?
    @ObservationIgnored private var recorder: ScreenRecorder?
    @ObservationIgnored private var statusItem: NSStatusItem?
    @ObservationIgnored private var statusTarget: RecordCenterTarget?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var content: SCShareableContent?

    init(preferences: Preferences, jobs: JobCenter) {
        self.preferences = preferences
        self.jobs = jobs
    }

    public var isRecording: Bool { if case .recording = state { return true } else { return false } }

    // MARK: Starting

    /// Opens the setup window, or stops a recording that's running.
    public func start() {
        switch state {
        case .recording: stop()
        case .idle: showSetup()
        case .choosing: setupWindow?.makeKeyAndOrderFront(nil)
        case .saving: break
        }
    }

    private func showSetup() {
        preferences.noteUsed(Self.id)
        state = .choosing
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 380, height: 320),
                            styleMask: [.titled, .closable], backing: .buffered, defer: true)
        panel.title = Self.descriptor.name
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.contentView = NSHostingView(rootView: RecordSetupView(center: self))
        panel.center()
        _ = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: panel, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.state == .choosing else { return }
                self.state = .idle
                self.setupWindow = nil
            }
        }
        setupWindow = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        Task { await loadWindows() }
    }

    public func cancelSetup() {
        state = .idle
        setupWindow?.close()
        setupWindow = nil
    }

    /// Lists the windows that can be recorded (needs Screen Recording permission; without it
    /// the list stays empty and Record explains).
    func loadWindows() async {
        guard CGPreflightScreenCaptureAccess() else { return }
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else { return }
        self.content = content
        let me = Bundle.main.bundleIdentifier
        windows = content.windows
            .filter { $0.isOnScreen && $0.windowLayer == 0 && $0.frame.width > 80 && $0.frame.height > 60 }
            .filter { $0.owningApplication?.bundleIdentifier != me }
            .map { RecordableWindow(id: $0.windowID, app: $0.owningApplication?.applicationName ?? "Window", title: $0.title ?? "") }
        if selectedWindow == nil || !windows.contains(where: { $0.id == selectedWindow }) { selectedWindow = windows.first?.id }
    }

    /// The Record button in the setup window.
    public func record() {
        Task { await beginRecording() }
    }

    private func beginRecording() async {
        guard await ensureScreenPermission() else { return }
        if microphone, !(await ensureMicrophonePermission()) { return }
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        } catch {
            showPermissionAlert()
            return
        }
        self.content = content
        setupWindow?.orderOut(nil)

        let setup: ScreenRecorder.Setup
        switch target {
        case .screen:
            guard let display = Self.displayUnderPointer(content) else { return fail("No display was found to record.") }
            setup = makeSetup(filter: excludingSelf(display, content), points: CGSize(width: display.width, height: display.height),
                              scale: Self.scale(of: display), rect: nil)
        case .window:
            guard let id = selectedWindow, let window = content.windows.first(where: { $0.windowID == id }) else {
                setupWindow?.orderFront(nil)
                return fail("That window has closed. Pick another one.")
            }
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let info = SCShareableContent.info(for: filter)
            setup = makeSetup(filter: filter, points: info.contentRect.size, scale: CGFloat(info.pointPixelScale), rect: nil)
        case .area:
            guard let picked = await pickArea() else {
                setupWindow?.orderFront(nil)
                return
            }
            guard let display = content.displays.first(where: { $0.displayID == picked.displayID }) else {
                return fail("No display was found to record.")
            }
            setup = makeSetup(filter: excludingSelf(display, content), points: picked.rect.size, scale: Self.scale(of: display), rect: picked.rect)
        }
        await startRecording(setup)
    }

    private func makeSetup(filter: SCContentFilter, points: CGSize, scale: CGFloat, rect: CGRect?) -> ScreenRecorder.Setup {
        let size = ScreenRecorder.recordingSize(points: points, scale: scale)
        return ScreenRecorder.Setup(filter: filter, width: size.width, height: size.height, sourceRect: rect,
                                    systemAudio: systemAudio, microphone: microphone)
    }

    /// The display, without FileCaddy's own windows.
    private func excludingSelf(_ display: SCDisplay, _ content: SCShareableContent) -> SCContentFilter {
        let me = content.applications.filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier }
        return SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
    }

    private func startRecording(_ setup: ScreenRecorder.Setup) async {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("FileCaddy-Record-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent(Self.fileName(for: Date()))
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let recorder = ScreenRecorder(setup: setup, output: file)
            recorder.onUnexpectedStop = { [weak self] _ in Task { @MainActor in self?.stop() } }
            try await recorder.start()
            self.recorder = recorder
        } catch {
            setupWindow?.orderFront(nil)
            if let declined = error as? SCStreamError, declined.code == .userDeclined {
                showPermissionAlert()
            } else {
                fail("The recording couldn't start: \(ToolFailure.from(error).message)")
            }
            return
        }
        setupWindow?.close()
        setupWindow = nil
        state = .recording(since: Date())
        showStatusItem()
    }

    // MARK: Stopping

    /// Stops the recording and makes the MP4.
    public func stop() {
        guard isRecording, let recorder else { return }
        state = .saving
        hideStatusItem()
        Task {
            do {
                let seconds = try await recorder.stop()
                self.recorder = nil
                process(recorder.output, seconds: seconds)
            } catch {
                self.recorder = nil
                state = .idle
                fail(ToolFailure.from(error).description)
            }
        }
    }

    /// Hands the raw recording to Screen Recording to MP4. If that saves nothing (skipped or
    /// failed), the raw recording is moved to the Desktop instead, so it's never lost.
    private func process(_ raw: URL, seconds: Double) {
        state = .idle
        let folder = Self.saveFolder
        guard let tool = ToolRegistry.tool(id: Self.finishingToolID), let options = try? finish.options() else {
            keep(raw, in: folder)
            return
        }
        let session = jobs.start(tool: tool, inputs: [raw], options: options, settingsLabel: "Record Screen · \(finish.title)",
                                 location: .folder(folder))
        onProcessing?(session)
        Task { @MainActor in
            while session.isRunning { try? await Task.sleep(nanoseconds: 300_000_000) }
            if session.savedFiles.isEmpty {
                keep(raw, in: folder)
            } else {
                try? FileManager.default.removeItem(at: raw.deletingLastPathComponent())
            }
        }
    }

    /// Moves the raw recording next to where results go, with a name that's free.
    private func keep(_ raw: URL, in folder: URL) {
        let fm = FileManager.default
        var target = folder.appendingPathComponent(raw.lastPathComponent)
        var n = 2
        while fm.fileExists(atPath: target.path) {
            target = folder.appendingPathComponent("\(raw.deletingPathExtension().lastPathComponent) \(n).\(raw.pathExtension)")
            n += 1
        }
        if (try? fm.moveItem(at: raw, to: target)) != nil {
            NSWorkspace.shared.activateFileViewerSelecting([target])
        }
    }

    /// Recordings go where macOS's own screen recordings go: the Desktop.
    static var saveFolder: URL {
        FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first ?? FileManager.default.homeDirectoryForCurrentUser
    }

    /// "Screen Recording 2026-12-05 at 14.03.22.mov", as macOS names them.
    nonisolated static func fileName(for date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Screen Recording \(f.string(from: date)).mov"
    }

    // MARK: Menu bar

    private func showStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "stop.circle.fill", accessibilityDescription: "Stop recording")
        item.button?.imagePosition = .imageLeading
        item.button?.title = " 0:00"
        item.button?.toolTip = "FileCaddy is recording. Click to stop."
        // The button needs an Objective-C target.
        let target = RecordCenterTarget { [weak self] in self?.stop() }
        item.button?.target = target
        item.button?.action = #selector(RecordCenterTarget.stopClicked(_:))
        statusTarget = target
        statusItem = item
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updateStatusTitle() }
        }
    }

    private func updateStatusTitle() {
        guard case .recording(let since) = state else { return }
        statusItem?.button?.title = " " + TimeCode.format(Date().timeIntervalSince(since).rounded(.down))
    }

    private func hideStatusItem() {
        timer?.invalidate()
        timer = nil
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
        statusTarget = nil
    }

    // MARK: Areas, displays and permission

    private func pickArea() async -> (rect: CGRect, displayID: CGDirectDisplayID)? {
        await withCheckedContinuation { continuation in
            let picker = AreaPicker { [weak self] result in
                self?.areaPicker = nil
                continuation.resume(returning: result)
            }
            areaPicker = picker
            picker.show()
        }
    }

    static func displayUnderPointer(_ content: SCShareableContent) -> SCDisplay? {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let id = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        return content.displays.first { $0.displayID == id } ?? content.displays.first
    }

    static func scale(of display: SCDisplay) -> CGFloat {
        let screen = NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == display.displayID
        }
        return screen?.backingScaleFactor ?? 2
    }

    private func ensureScreenPermission() async -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        if CGRequestScreenCaptureAccess() { return true }
        showPermissionAlert()
        return false
    }

    private func showPermissionAlert() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Allow FileCaddy to record the screen"
        alert.informativeText = "Turn on FileCaddy in System Settings › Privacy & Security › Screen & System Audio Recording (on macOS 14, “Screen Recording”), then quit and reopen FileCaddy. Recordings never leave your Mac."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
        cancelSetup()
    }

    private func ensureMicrophonePermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined:
            if await AVCaptureDevice.requestAccess(for: .audio) { return true }
        default: break
        }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "FileCaddy can't use the microphone"
        alert.informativeText = "To record your voice, turn on FileCaddy in System Settings › Privacy & Security › Microphone. You can also record without the microphone."
        alert.addButton(withTitle: "Record Without Microphone")
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            microphone = false
            return true
        case .alertSecondButtonReturn:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                NSWorkspace.shared.open(url)
            }
            return false
        default:
            return false
        }
    }

    private func fail(_ message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Record Screen"
        alert.informativeText = message
        alert.runModal()
        if setupWindow == nil { state = .idle }
    }
}

/// A window that can be recorded, for the setup window's menu.
public struct RecordableWindow: Identifiable, Hashable, Sendable {
    public let id: CGWindowID
    public let app: String
    public let title: String
    public var label: String { title.isEmpty ? app : "\(app) — \(title)" }
}

/// The menu bar button's target (NSStatusItem calls Objective-C selectors).
final class RecordCenterTarget: NSObject {
    private let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func stopClicked(_ sender: Any?) { action() }
}
