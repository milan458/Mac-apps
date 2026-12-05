import AppKit
import CoreGraphics
import FitCore
import FitTools
import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// One open snip: the captured picture, the marks on it, and what can be done with it.
@MainActor
@Observable
public final class SnipEditor {
    public enum Tool: String, CaseIterable, Identifiable {
        case arrow, rectangle, highlight, text, pixelate, crop

        public var id: String { rawValue }
        var symbol: String {
            switch self {
            case .arrow: return "arrow.up.right"
            case .rectangle: return "rectangle"
            case .highlight: return "highlighter"
            case .text: return "textformat"
            case .pixelate: return "checkerboard.rectangle"
            case .crop: return "crop"
            }
        }
        var title: String {
            switch self {
            case .arrow: return "Arrow"
            case .rectangle: return "Rectangle"
            case .highlight: return "Highlight"
            case .text: return "Text"
            case .pixelate: return "Pixelate (hide names and numbers)"
            case .crop: return "Crop"
            }
        }
    }

    public struct Message: Equatable {
        public var text: String
        public var reveal: URL?
    }

    public let image: CGImage
    /// Pixels per point: 2 for a Retina capture, so the editor shows it at its real size.
    public let scale: CGFloat
    public let date: Date
    @ObservationIgnored let preferences: Preferences

    public private(set) var document = SnipDocument() { didSet { preview = SnipRenderer.render(image, document) ?? image } }
    @ObservationIgnored private var history: [SnipDocument] = []
    public private(set) var canUndo = false
    /// The picture as it will be copied or saved (marks drawn, crop applied).
    public private(set) var preview: CGImage

    public var tool: Tool = .arrow { didSet { if tool != .text { commitText() } } }
    public var color: SnipColor = .red
    public var pinned = false { didSet { onPinChange?(pinned) } }
    public var message: Message?
    public private(set) var isReadingText = false
    /// Where text being typed goes, in image pixels; nil when not typing.
    public var textDraft: CGPoint?
    public var textDraftValue = ""

    @ObservationIgnored var onPinChange: ((Bool) -> Void)?
    @ObservationIgnored var onNewSnip: ((SnipMode, Int) -> Void)?

    init(image: CGImage, scale: CGFloat, date: Date, preferences: Preferences) {
        self.image = image
        self.scale = max(1, scale)
        self.date = date
        self.preferences = preferences
        preview = image
    }

    public var imageSize: CGSize { CGSize(width: image.width, height: image.height) }

    /// The part of the capture that's kept, in image pixels (the same rectangle the renderer crops to).
    public var visibleRect: CGRect {
        let full = CGRect(origin: .zero, size: imageSize)
        guard let crop = document.crop?.integral.intersection(full), !crop.isNull, crop.width >= 1, crop.height >= 1 else { return full }
        return crop
    }

    // MARK: Editing

    private func change(_ edit: (inout SnipDocument) -> Void) {
        history.append(document)
        canUndo = true
        var next = document
        edit(&next)
        document = next
        message = nil
    }

    public func add(_ kind: SnipAnnotation.Kind) {
        change { $0.annotations.append(SnipAnnotation(kind, color: color)) }
    }

    public func crop(to rect: CGRect) {
        let r = rect.standardized.integral.intersection(visibleRect)
        guard !r.isNull, r.width >= 4, r.height >= 4 else { return }
        change { $0.crop = r }
    }

    public func undo() {
        if textDraft != nil { cancelText(); return }
        guard let last = history.popLast() else { return }
        canUndo = !history.isEmpty
        document = last
        message = nil
    }

    public func beginText(at point: CGPoint) {
        commitText()
        textDraft = point
        textDraftValue = ""
    }

    public func commitText() {
        guard let point = textDraft else { return }
        let value = textDraftValue.trimmingCharacters(in: .whitespacesAndNewlines)
        textDraft = nil
        textDraftValue = ""
        if !value.isEmpty { add(.text(value, at: point)) }
    }

    public func cancelText() {
        textDraft = nil
        textDraftValue = ""
    }

    /// The finished picture.
    public func rendered() -> CGImage {
        commitText()
        return preview
    }

    // MARK: Copy, save, drag

    public func copy() {
        let image = rendered()
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let rep = NSBitmapImageRep(cgImage: image)
        var types: [NSPasteboard.PasteboardType] = []
        if let png = rep.representation(using: .png, properties: [:]) { pasteboard.setData(png, forType: .png); types.append(.png) }
        if let tiff = rep.tiffRepresentation { pasteboard.setData(tiff, forType: .tiff); types.append(.tiff) }
        message = Message(text: types.isEmpty ? "Couldn't copy the snip." : "Copied. Paste it anywhere with ⌘V.")
    }

    /// Saves to the snips folder (Settings › Snip, the Desktop unless changed) in the chosen format.
    public func save() {
        let folder = preferences.snipSaveFolder
        let format = preferences.snipFormat
        let url = SnipNaming.url(in: folder, for: date, format: format)
        write(to: url, format: format)
    }

    public func saveAs() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType.png, UTType.jpeg]
        panel.nameFieldStringValue = SnipNaming.fileName(for: date, format: preferences.snipFormat)
        panel.directoryURL = preferences.snipSaveFolder
        panel.isExtensionHidden = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let format: SnipFormat = ["jpg", "jpeg"].contains(url.pathExtension.lowercased()) ? .jpg : .png
        write(to: url, format: format)
    }

    private func write(to url: URL, format: SnipFormat) {
        guard let data = format.data(for: rendered()) else {
            message = Message(text: "Couldn't make a \(format.title) of this snip.")
            return
        }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .withoutOverwriting)
            message = Message(text: "Saved “\(url.lastPathComponent)” to \(url.deletingLastPathComponent().lastPathComponent).", reveal: url)
        } catch {
            message = Message(text: "Couldn't save to \(url.deletingLastPathComponent().path): \(error.localizedDescription)")
        }
    }

    /// A PNG in a temporary folder, for dragging the snip into another app or a Finder window.
    public func dragItem() -> NSItemProvider {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("FileCaddy Snips/\(UUID().uuidString)", isDirectory: true)
        let url = dir.appendingPathComponent(SnipNaming.fileName(for: date, format: .png))
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            guard let data = SnipFormat.png.data(for: rendered()) else { return NSItemProvider() }
            try data.write(to: url)
        } catch {
            return NSItemProvider()
        }
        return NSItemProvider(contentsOf: url) ?? NSItemProvider()
    }

    /// Reads the text in the snip on this Mac (Vision) and copies it.
    public func copyText() {
        guard !isReadingText else { return }
        isReadingText = true
        message = Message(text: "Reading the text…")
        let image = rendered()
        Task {
            let result = await SnipText.recognize(image)
            isReadingText = false
            switch result {
            case .success(let text) where !text.isEmpty:
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                let words = text.split(whereSeparator: { $0.isWhitespace }).count
                message = Message(text: "Copied the text: \(words) word\(words == 1 ? "" : "s").")
            case .success:
                message = Message(text: "No text found in this snip.")
            case .failure(let error):
                message = Message(text: (error as? ToolFailure)?.message ?? "Couldn't read the text.")
            }
        }
    }

    public func newSnip(_ mode: SnipMode, delay: Int = 0) {
        onNewSnip?(mode, delay)
    }
}

/// On-device text recognition for snips, reusing Extract Text's Vision code.
public enum SnipText {
    public static func recognize(_ image: CGImage) async -> Result<String, Error> {
        await Task.detached(priority: .userInitiated) { () -> Result<String, Error> in
            do {
                let lines = try VisionText.recognize(image)
                return .success(VisionText.plainText(lines).trimmingCharacters(in: .whitespacesAndNewlines))
            } catch {
                return .failure(error)
            }
        }.value
    }
}

// MARK: - Window

final class SnipPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// The snip's window: a panel that comes up over the app you snipped without bringing
/// FileCaddy's main window along, and can be pinned above everything.
@MainActor
final class SnipEditorController: NSObject, NSWindowDelegate {
    let editor: SnipEditor
    let window: SnipPanel
    private let onClose: (SnipEditorController) -> Void

    init(editor: SnipEditor, onClose: @escaping (SnipEditorController) -> Void) {
        self.editor = editor
        self.onClose = onClose
        window = SnipPanel(contentRect: NSRect(x: 0, y: 0, width: 800, height: 560),
                           styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
                           backing: .buffered, defer: true)
        super.init()
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .medium
        window.title = "Snip \(f.string(from: editor.date))"
        window.hidesOnDeactivate = false
        window.isFloatingPanel = false
        window.becomesKeyOnlyIfNeeded = false
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.fullScreenAuxiliary]
        window.minSize = NSSize(width: 620, height: 360)
        window.delegate = self
        window.contentView = NSHostingView(rootView: SnipEditorView(editor: editor))
        editor.onPinChange = { [weak self] pinned in self?.setPinned(pinned) }
    }

    func show() {
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = SnipLayout.windowSize(imagePoints: CGSize(width: editor.imageSize.width / editor.scale,
                                                             height: editor.imageSize.height / editor.scale),
                                         screen: visible.size)
        window.setContentSize(size)
        let frame = window.frame
        window.setFrameOrigin(NSPoint(x: visible.midX - frame.width / 2, y: visible.midY - frame.height / 2))
        window.orderFrontRegardless()
        window.makeKey()
    }

    private func setPinned(_ pinned: Bool) {
        window.level = pinned ? .floating : .normal
        window.collectionBehavior = pinned ? [.canJoinAllSpaces, .fullScreenAuxiliary] : [.fullScreenAuxiliary]
    }

    func windowWillClose(_ notification: Notification) {
        onClose(self)
    }
}

/// Where the picture sits in the editor and how view points map to image pixels.
struct SnipLayout {
    /// The picture's rectangle in the view.
    let rect: CGRect
    /// The kept part of the capture, in image pixels.
    let visible: CGRect

    static let padding: CGFloat = 16
    static let chromeHeight: CGFloat = 48 + 30

    /// Fits the kept part into `view`, never larger than its real size on screen.
    init(visible: CGRect, scale: CGFloat, in view: CGSize) {
        self.visible = visible
        let natural = CGSize(width: visible.width / scale, height: visible.height / scale)
        let fit = min((view.width - 2 * Self.padding) / max(natural.width, 1),
                      (view.height - 2 * Self.padding) / max(natural.height, 1), 1)
        let size = CGSize(width: max(1, natural.width * fit), height: max(1, natural.height * fit))
        rect = CGRect(x: (view.width - size.width) / 2, y: (view.height - size.height) / 2, width: size.width, height: size.height)
    }

    /// Image pixels per view point.
    var pixelsPerPoint: CGFloat { visible.width / rect.width }

    func imagePoint(_ p: CGPoint) -> CGPoint {
        let x = visible.minX + (p.x - rect.minX) * pixelsPerPoint
        let y = visible.minY + (p.y - rect.minY) * pixelsPerPoint
        return CGPoint(x: min(max(x, visible.minX), visible.maxX), y: min(max(y, visible.minY), visible.maxY))
    }

    func viewPoint(_ p: CGPoint) -> CGPoint {
        CGPoint(x: rect.minX + (p.x - visible.minX) / pixelsPerPoint, y: rect.minY + (p.y - visible.minY) / pixelsPerPoint)
    }

    /// The window's content size for a capture of `imagePoints`: its real size plus the bars,
    /// at most three quarters of the screen.
    static func windowSize(imagePoints: CGSize, screen: CGSize) -> CGSize {
        let width = min(max(imagePoints.width + 2 * padding, 620), screen.width * 0.75)
        let height = min(max(imagePoints.height + 2 * padding + chromeHeight, 360), screen.height * 0.75)
        return CGSize(width: width.rounded(), height: height.rounded())
    }
}
