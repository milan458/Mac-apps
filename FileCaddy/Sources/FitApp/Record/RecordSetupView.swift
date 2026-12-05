import AppKit
import FitCore
import SwiftUI

/// Record Screen's small setup window: what to record, which sound, how to save it.
struct RecordSetupView: View {
    @Bindable var center: RecordCenter

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Record", selection: $center.target) {
                ForEach(RecordTarget.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)

            if center.target == .window {
                if center.windows.isEmpty {
                    Text("Windows show here once FileCaddy may record the screen. Click Record to allow it.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Picker("Window", selection: $center.selectedWindow) {
                        ForEach(center.windows) { Text($0.label).lineLimit(1).tag(Optional($0.id)) }
                    }
                }
            } else if center.target == .area {
                Text("After you click Record, drag across the part of the screen to record. Esc cancels.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Text("Records the screen the pointer is on. FileCaddy's own windows are left out.")
                    .font(.callout).foregroundStyle(.secondary)
            }

            Toggle("Sound from the Mac", isOn: $center.systemAudio)
            Toggle("Microphone", isOn: $center.microphone)

            Picker("Then save as", selection: $center.finish) {
                ForEach(RecordFinish.allCases) { Text($0.title).tag($0) }
            }
            Text(center.finish.detail + ". The MP4 goes on your Desktop.")
                .font(.callout).foregroundStyle(.secondary)

            Text("Stop with the ■ button in the menu bar, or choose Record Screen again.")
                .font(.callout).foregroundStyle(.secondary)

            HStack {
                Spacer()
                Button("Cancel") { center.cancelSetup() }
                    .keyboardShortcut(.cancelAction)
                Button("Record") { center.record() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(center.target == .window && !center.windows.isEmpty && center.selectedWindow == nil)
            }
        }
        .padding(20)
        .frame(width: 380)
        .task(id: center.target) { await center.loadWindows() }
    }
}

/// Lets the person drag out the area to record on the screen the pointer is on. Esc cancels.
@MainActor
final class AreaPicker: NSObject {
    private var window: NSWindow?
    private let done: (_ result: (rect: CGRect, displayID: CGDirectDisplayID)?) -> Void
    private var finished = false

    init(done: @escaping (_ result: (rect: CGRect, displayID: CGDirectDisplayID)?) -> Void) {
        self.done = done
    }

    func show() {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main,
              let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else {
            finish(nil)
            return
        }
        let window = AreaPickerWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = .screenSaver
        window.isOpaque = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let view = AreaPickerView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.onDone = { [weak self] rect in
            guard let self else { return }
            self.finish(rect.map { (rect: AreaPicker.sourceRect(rect: $0, viewHeight: screen.frame.height), displayID: id) })
        }
        window.contentView = view
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        NSCursor.crosshair.push()
    }

    private func finish(_ result: (rect: CGRect, displayID: CGDirectDisplayID)?) {
        guard !finished else { return }
        finished = true
        if window != nil { NSCursor.pop() }
        window?.orderOut(nil)
        window = nil
        done(result)
    }

    /// A rectangle in the view (points, origin bottom-left) as ScreenCaptureKit wants it: points
    /// from the display's top-left, whole numbers, at least 16 points each way.
    nonisolated static func sourceRect(rect: CGRect, viewHeight: CGFloat) -> CGRect {
        let r = rect.standardized
        let w = max(16, r.width.rounded()), h = max(16, r.height.rounded())
        let x = max(0, r.minX.rounded())
        let y = max(0, (viewHeight - r.maxY).rounded())
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

private final class AreaPickerWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

private final class AreaPickerView: NSView {
    var onDone: ((CGRect?) -> Void)?
    private var start: CGPoint?
    private var current: CGPoint?

    override var acceptsFirstResponder: Bool { true }

    private var selection: CGRect? {
        guard let start, let current else { return nil }
        return CGRect(x: min(start.x, current.x), y: min(start.y, current.y), width: abs(current.x - start.x), height: abs(current.y - start.y))
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.35).setFill()
        bounds.fill()
        if let selection {
            NSColor.clear.setFill()
            selection.fill(using: .copy)
            NSColor.systemRed.setStroke()
            let path = NSBezierPath(rect: selection)
            path.lineWidth = 2
            path.stroke()
            let label = "\(Int(selection.width)) × \(Int(selection.height))" as NSString
            label.draw(at: CGPoint(x: selection.minX + 6, y: selection.maxY + 6),
                       withAttributes: [.foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 12, weight: .semibold)])
        } else {
            let hint = "Drag across the area to record · Esc cancels" as NSString
            let attrs: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 16, weight: .medium)]
            let size = hint.size(withAttributes: attrs)
            hint.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attrs)
        }
    }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        current = start
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        current = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        current = convert(event.locationInWindow, from: nil)
        guard let selection, selection.width >= 16, selection.height >= 16 else {
            start = nil
            current = nil
            needsDisplay = true
            return
        }
        onDone?(selection)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onDone?(nil) } else { super.keyDown(with: event) }
    }
}
