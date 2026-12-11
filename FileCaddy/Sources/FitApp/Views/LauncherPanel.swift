import AppKit
import FitCore
import SwiftUI

/// The ⌃⌥Space quick launcher: a floating panel with fuzzy tool search.
/// Return opens the tool in the main window; Esc or clicking elsewhere closes it.
@MainActor
public final class LauncherController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private let showMainWindow: () -> Void
    private var panel: LauncherPanel?
    private var hotKey: HotKey?

    public init(model: AppModel, showMainWindow: @escaping () -> Void) {
        self.model = model
        self.showMainWindow = showMainWindow
    }

    /// Registers or removes the global shortcut to match Settings.
    public func syncHotKey() {
        if model.preferences.launcherEnabled {
            if hotKey == nil {
                hotKey = HotKey(keyCode: HotKey.launcherKeyCode, modifiers: HotKey.launcherModifiers) { [weak self] in self?.toggle() }
                model.preferences.launcherShortcutTaken = hotKey == nil
            }
        } else {
            hotKey?.unregister()
            hotKey = nil
            model.preferences.launcherShortcutTaken = false
        }
    }

    public func toggle() {
        if panel?.isVisible == true { close() } else { show() }
    }

    public func show() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        // A fresh view each time, so the search starts empty and focused.
        panel.contentView = NSHostingView(rootView: LauncherView(
            model: model,
            onOpen: { [weak self] hit in self?.open(hit) },
            onClose: { [weak self] in self?.close() }
        ))
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: f.midX - panel.frame.width / 2, y: f.maxY - f.height * 0.22 - panel.frame.height))
        }
        panel.makeKeyAndOrderFront(nil)
    }

    public func close() {
        panel?.orderOut(nil)
    }

    private func open(_ hit: ToolHit) {
        close()
        model.open(hit)
        // Snip Screen captures the app you're in, and Open Large CSV has its own window: the main
        // window would only get in the way. Watched Folders and Optimise Copied Images open Settings,
        // which the window shows.
        if hit.toolID != SnipCenter.id && hit.toolID != LargeCSVCenter.id && hit.toolID != RecordCenter.id { showMainWindow() }
    }

    private func makePanel() -> LauncherPanel {
        let p = LauncherPanel(contentRect: NSRect(x: 0, y: 0, width: 640, height: 430),
                              styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
                              backing: .buffered, defer: true)
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        p.standardWindowButton(.closeButton)?.isHidden = true
        p.standardWindowButton(.miniaturizeButton)?.isHidden = true
        p.standardWindowButton(.zoomButton)?.isHidden = true
        p.isMovableByWindowBackground = true
        p.level = .floating
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.delegate = self
        return p
    }

    public func windowDidResignKey(_ notification: Notification) {
        close()
    }
}

final class LauncherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

struct LauncherView: View {
    let model: AppModel
    let onOpen: (ToolHit) -> Void
    let onClose: () -> Void

    @State private var query = ""
    @State private var selection = 0

    private var hits: [ToolHit] {
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            // Recent first, then favourites, then the heroes.
            let ids = model.preferences.recents + model.preferences.favourites + ["compress-video", "compress-pdf", "compress-images"]
            var seen = Set<String>()
            return ids.compactMap { id in model.allHits.first { $0.id == id } }
                .filter { seen.insert($0.id).inserted }
                .prefix(7).map { $0 }
        }
        return Array(model.search(query).prefix(7))
    }

    var body: some View {
        let list = hits
        let sel = min(selection, max(0, list.count - 1))
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.title2).foregroundStyle(.quiet)
                LauncherSearchField(text: $query, placeholder: "Search tools") { command in
                    switch command {
                    case .up: selection = max(0, sel - 1)
                    case .down: selection = min(list.count - 1, sel + 1)
                    case .submit: if list.indices.contains(sel) { onOpen(list[sel]) }
                    case .cancel: onClose()
                    }
                }
                Text("⌃⌥Space").font(.caption).foregroundStyle(.quiet)
            }
            .padding(.horizontal, 18)
            .frame(height: 58)
            Divider()
            VStack(spacing: 2) {
                if list.isEmpty {
                    Text("No tool matches “\(query)”.")
                        .foregroundStyle(.quiet)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                }
                ForEach(Array(list.enumerated()), id: \.element.id) { index, hit in
                    LauncherRow(hit: hit, selected: index == sel)
                        .contentShape(Rectangle())
                        .onTapGesture { onOpen(hit) }
                        .onHover { if $0 { selection = index } }
                }
                Spacer(minLength: 0)
            }
            .padding(6)
            Divider()
            HStack(spacing: 18) {
                Text("Return to open")
                Text("Arrow keys to move")
                Spacer()
                Text("Esc to close")
            }
            .font(.caption)
            .foregroundStyle(.quiet)
            .padding(.horizontal, 16)
            .frame(height: 34)
        }
        .frame(width: 640, height: 430)
        .background(GlassBackdrop(dense: true))
        .tint(Theme.accent)
        .onChange(of: query) { selection = 0 }
    }
}

private struct LauncherRow: View {
    let hit: ToolHit
    let selected: Bool

    var body: some View {
        HStack(spacing: 12) {
            KindIcon(symbol: ToolIcon.symbol(for: hit.toolID), category: hit.descriptor.categories.first ?? .files, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(hit.name).font(.system(size: 14, weight: .medium))
                Text(subtitle).font(.caption).lineLimit(1).foregroundStyle(selected ? AnyShapeStyle(Theme.onAccent.opacity(0.85)) : AnyShapeStyle(.quiet))
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .frame(height: 46)
        .foregroundStyle(selected ? Theme.onAccent : Color.primary)
        .background(selected ? Theme.accent : Color.clear, in: RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous))
    }

    private var subtitle: String {
        let category = hit.descriptor.categories.first?.title ?? ""
        return hit.presetName.map { "\(category), \($0)" } ?? hit.descriptor.summary
    }
}

/// An AppKit text field so arrow keys, Return and Esc reach the launcher (a focused SwiftUI
/// TextField swallows them).
struct LauncherSearchField: NSViewRepresentable {
    enum Command { case up, down, submit, cancel }

    @Binding var text: String
    let placeholder: String
    let onCommand: (Command) -> Void

    func makeNSView(context: Context) -> FocusingTextField {
        let field = FocusingTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 20)
        field.placeholderString = placeholder
        field.delegate = context.coordinator
        field.cell?.usesSingleLineMode = true
        return field
    }

    func updateNSView(_ field: FocusingTextField, context: Context) {
        if field.stringValue != text { field.stringValue = text }
        context.coordinator.parent = self
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: LauncherSearchField

        init(parent: LauncherSearchField) { self.parent = parent }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp(_:)): parent.onCommand(.up); return true
            case #selector(NSResponder.moveDown(_:)): parent.onCommand(.down); return true
            case #selector(NSResponder.insertNewline(_:)): parent.onCommand(.submit); return true
            case #selector(NSResponder.cancelOperation(_:)): parent.onCommand(.cancel); return true
            default: return false
            }
        }
    }
}

final class FocusingTextField: NSTextField {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            window.makeFirstResponder(self)
        }
    }
}
