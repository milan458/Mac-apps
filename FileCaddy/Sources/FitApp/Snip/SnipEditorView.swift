import AppKit
import SwiftUI

/// The snip editor: tools and colours on the left of the bar, what to do with the snip on the
/// right, the picture below, and a status line.
struct SnipEditorView: View {
    @Bindable var editor: SnipEditor

    var body: some View {
        VStack(spacing: 0) {
            toolbar
                .padding(.horizontal, 10)
                .frame(height: 48)
            Divider()
            SnipCanvas(editor: editor)
            Divider()
            statusBar
                .padding(.horizontal, 12)
                .frame(height: 30)
        }
        .frame(minWidth: 620, minHeight: 360)
    }

    // MARK: Bar

    private var toolbar: some View {
        HStack(spacing: 4) {
            ForEach(SnipEditor.Tool.allCases) { tool in
                SnipBarButton(symbol: tool.symbol, label: tool.title, selected: editor.tool == tool) { editor.tool = tool }
            }
            Divider().frame(height: 22).padding(.horizontal, 4)
            ForEach(SnipColor.allCases, id: \.self) { color in
                Button { editor.color = color } label: {
                    Circle()
                        .fill(color.color)
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 1))
                        .frame(width: 16, height: 16)
                        .padding(3)
                        .overlay(Circle().strokeBorder(editor.color == color ? Color.accentColor : .clear, lineWidth: 2))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(color.title)
                .accessibilityLabel("\(color.title) pen")
                .accessibilityAddTraits(editor.color == color ? .isSelected : [])
            }
            Divider().frame(height: 22).padding(.horizontal, 4)
            SnipBarButton(symbol: "arrow.uturn.backward", label: "Undo (⌘Z)") { editor.undo() }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!editor.canUndo && editor.textDraft == nil)
            Spacer(minLength: 8)

            Image(decorative: editor.preview, scale: 1)
                .resizable()
                .interpolation(.medium)
                .aspectRatio(contentMode: .fit)
                .frame(width: 38, height: 28)
                .background(Color.primary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.primary.opacity(0.2)))
                .onDrag { editor.dragItem() }
                .help("Drag the snip into another app or a Finder folder")
                .accessibilityLabel("Drag the snip")
            SnipBarButton(symbol: "text.viewfinder", label: "Copy Text: read the text in the snip and copy it") { editor.copyText() }
                .disabled(editor.isReadingText)
            SnipBarButton(symbol: "doc.on.doc", label: "Copy (⌘C)") { editor.copy() }
                .keyboardShortcut("c", modifiers: .command)
                .disabled(editor.textDraft != nil)
            SnipBarButton(symbol: "square.and.arrow.down", label: "Save to \(editor.preferences.snipSaveFolder.lastPathComponent) (⌘S)") { editor.save() }
                .keyboardShortcut("s", modifiers: .command)
            SnipBarButton(symbol: editor.pinned ? "pin.fill" : "pin", label: editor.pinned ? "Unpin" : "Pin: keep above other windows",
                          selected: editor.pinned) { editor.pinned.toggle() }
            Menu {
                Button("Save As…") { editor.saveAs() }
                Button("Show Snips Folder") { NSWorkspace.shared.open(editor.preferences.snipSaveFolder) }
                Divider()
                ForEach(SnipMode.allCases, id: \.self) { mode in
                    Button("New \(mode.title)") { editor.newSnip(mode) }
                }
                Menu("New Snip After a Delay") {
                    ForEach(SnipCenter.delays, id: \.self) { seconds in
                        Button("\(seconds) Seconds") { editor.newSnip(.region, delay: seconds) }
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More")
            .accessibilityLabel("More")
        }
    }

    private var statusBar: some View {
        HStack(spacing: 10) {
            if let message = editor.message {
                Text(message.text).lineLimit(1).truncationMode(.middle)
                if let url = message.reveal {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                        .buttonStyle(.link)
                }
            } else {
                Text(hint).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text("\(editor.preview.width) × \(editor.preview.height)")
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .font(.callout)
    }

    private var hint: String {
        switch editor.tool {
        case .arrow: return "Drag to draw an arrow."
        case .rectangle: return "Drag to draw a box."
        case .highlight: return "Drag over what to highlight."
        case .text: return "Click where the text goes, type, then press Return."
        case .pixelate: return "Drag over names, numbers or faces to hide them."
        case .crop: return "Drag around the part to keep. Undo brings the rest back."
        }
    }
}

private struct SnipBarButton: View {
    let symbol: String
    let label: String
    var selected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 30, height: 28)
                .background(selected ? Color.accentColor.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Canvas

/// The picture, the shape being dragged out, and the text being typed.
private struct SnipCanvas: View {
    @Bindable var editor: SnipEditor
    @State private var dragStart: CGPoint?
    @State private var dragNow: CGPoint?
    @FocusState private var textFocused: Bool

    var body: some View {
        GeometryReader { geo in
            let layout = SnipLayout(visible: editor.visibleRect, scale: editor.scale, in: geo.size)
            ZStack(alignment: .topLeading) {
                Color(nsColor: .underPageBackgroundColor)
                Image(decorative: editor.preview, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: layout.rect.width, height: layout.rect.height)
                    .shadow(color: .black.opacity(0.2), radius: 4, y: 1)
                    .offset(x: layout.rect.minX, y: layout.rect.minY)
                draft(layout)
                textField(layout)
            }
            .contentShape(Rectangle())
            .gesture(drag(layout))
        }
        .clipped()
    }

    private func drag(_ layout: SnipLayout) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragStart == nil { dragStart = value.startLocation }
                dragNow = value.location
            }
            .onEnded { value in
                defer { dragStart = nil; dragNow = nil }
                let start = value.startLocation, end = value.location
                let a = layout.imagePoint(start), b = layout.imagePoint(end)
                let rect = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
                let moved = hypot(end.x - start.x, end.y - start.y) > 4
                switch editor.tool {
                case .text:
                    editor.beginText(at: b)
                    textFocused = true
                case .arrow:
                    if moved { editor.add(.arrow(from: a, to: b)) }
                case .rectangle:
                    if moved, rect.width > 2, rect.height > 2 { editor.add(.rectangle(rect)) }
                case .highlight:
                    if moved, rect.width > 2, rect.height > 2 { editor.add(.highlight(rect)) }
                case .pixelate:
                    if moved, rect.width > 2, rect.height > 2 { editor.add(.pixelate(rect)) }
                case .crop:
                    if moved { editor.crop(to: rect) }
                }
            }
    }

    /// The shape being dragged out, before it's added.
    @ViewBuilder
    private func draft(_ layout: SnipLayout) -> some View {
        if let s = dragStart, let e = dragNow, editor.tool != .text, hypot(e.x - s.x, e.y - s.y) > 4 {
            let a = layout.viewPoint(layout.imagePoint(s)), b = layout.viewPoint(layout.imagePoint(e))
            let rect = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
            let width = max(1.5, SnipStyle.lineWidth(for: editor.imageSize) / layout.pixelsPerPoint)
            let color = editor.color.color
            switch editor.tool {
            case .arrow:
                let head = SnipRenderer.arrowHead(from: a, to: b, width: width)
                ZStack {
                    Path { p in p.move(to: a); p.addLine(to: CGPoint(x: (head[1].x + head[2].x) / 2, y: (head[1].y + head[2].y) / 2)) }
                        .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                    Path { p in p.addLines(head); p.closeSubpath() }.fill(color)
                }
            case .rectangle:
                Path(rect.insetBy(dx: width / 2, dy: width / 2)).stroke(color, lineWidth: width)
            case .highlight:
                Path(rect).fill(color.opacity(0.4))
            case .pixelate:
                Path(rect).fill(Color.gray.opacity(0.35))
                Path(rect).stroke(Color.white, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            case .crop:
                Path(rect).stroke(Color.black.opacity(0.6), lineWidth: 3)
                Path(rect).stroke(Color.white, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            case .text:
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private func textField(_ layout: SnipLayout) -> some View {
        if let point = editor.textDraft {
            let p = layout.viewPoint(point)
            let size = SnipStyle.fontSize(for: editor.imageSize) / layout.pixelsPerPoint
            TextField("Type here", text: $editor.textDraftValue)
                .textFieldStyle(.plain)
                .font(.system(size: max(9, size), weight: .semibold))
                .foregroundStyle(editor.color.color)
                .padding(.horizontal, 2)
                .background(Color.white.opacity(0.35), in: RoundedRectangle(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                .frame(minWidth: 140)
                .fixedSize()
                .offset(x: p.x - 2, y: p.y)
                .focused($textFocused)
                .onSubmit { editor.commitText() }
                .onExitCommand { editor.cancelText() }
                .onAppear { textFocused = true }
        }
    }
}
