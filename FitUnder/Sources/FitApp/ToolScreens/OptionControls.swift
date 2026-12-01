import AppKit
import FitCore
import SwiftUI
import UniformTypeIdentifiers

/// Renders a list of option fields as a two-column grid (labels right-aligned on the left,
/// controls on the right), the layout macOS uses for settings that sit inside a scroll view.
/// Fields marked `advanced` go into a collapsed "Advanced" disclosure.
struct GenericOptionsForm: View {
    let options: OptionsDocument
    let fields: [OptionField]

    var body: some View {
        OptionsGrid(options: options, fields: fields)
    }
}

struct OptionsGrid: View {
    let options: OptionsDocument
    let fields: [OptionField]
    @State private var showAdvanced = false

    private var visible: [OptionField] { fields.filter { OptionsGrid.isVisible($0, in: options) } }

    static func isVisible(_ field: OptionField, in options: OptionsDocument) -> Bool {
        guard let condition = field.visibleWhen else { return true }
        return condition.values.contains(options[condition.key]?.stringValue ?? "")
    }

    var body: some View {
        let basic = visible.filter { !$0.advanced }
        let advanced = visible.filter(\.advanced)
        VStack(alignment: .leading, spacing: 14) {
            if !basic.isEmpty {
                fieldGrid(basic)
            }
            if !advanced.isEmpty {
                DisclosureGroup("Advanced", isExpanded: $showAdvanced) {
                    fieldGrid(advanced)
                        .padding(.top, 8)
                }
            }
        }
    }

    private func fieldGrid(_ list: [OptionField]) -> some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 12) {
            ForEach(list) { field in
                GridRow {
                    if case .toggle = field.kind {
                        Color.clear.frame(width: 1, height: 1).gridColumnAlignment(.trailing)
                    } else {
                        Text(field.label)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                            .frame(minWidth: 110, alignment: .trailing)
                            .gridColumnAlignment(.trailing)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        OptionFieldControl(field: field, options: options)
                        if let help = field.help {
                            Text(help)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }
}

/// The control for one option field.
struct OptionFieldControl: View {
    let field: OptionField
    let options: OptionsDocument

    var body: some View {
        switch field.kind {
        case .toggle:
            Toggle(field.label, isOn: options.boolBinding(field.key))
                .toggleStyle(.checkbox)

        case .choice(let choices):
            ChoicePicker(label: field.label, choices: choices, selection: options.stringBinding(field.key))

        case .integer(let range, let unit, let optional):
            HStack(spacing: 6) {
                if optional {
                    TextField("No limit", value: options.optionalIntBinding(field.key), format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 90)
                        .accessibilityLabel(field.label)
                } else {
                    let binding = clamped(options.intBinding(field.key, default: range.lowerBound), to: range)
                    TextField(field.label, value: binding, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .frame(width: 90)
                    Stepper(field.label, value: binding, in: range)
                        .labelsHidden()
                }
                if let unit {
                    Text(unit).foregroundStyle(.secondary)
                }
            }

        case .slider(let range, let step, let low, let high):
            let binding = options.doubleBinding(field.key, default: range.upperBound)
            HStack(spacing: 8) {
                Text(low).font(.caption).foregroundStyle(.secondary)
                Slider(value: binding, in: range, step: step)
                    .frame(maxWidth: 260)
                    .accessibilityLabel(field.label)
                Text(high).font(.caption).foregroundStyle(.secondary)
                Text(binding.wrappedValue.formatted(.number.precision(.fractionLength(2))))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 34, alignment: .trailing)
            }

        case .text(let placeholder, let optional):
            TextField(placeholder, text: options.stringBinding(field.key, optional: optional))
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 300)
                .accessibilityLabel(field.label)

        case .secret(let placeholder):
            SecureField(placeholder, text: options.stringBinding(field.key))
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 240)
                .accessibilityLabel(field.label)

        case .sizeTarget(let targets):
            SizeTargetPicker(value: options.stringBinding(field.key), targets: targets, allowNone: true)

        case .file(let extensions):
            FilePathPicker(path: options.stringBinding(field.key), allowedExtensions: extensions, label: field.label)

        case .color:
            ColorPicker(field.label, selection: Binding<Color>(
                get: { Color(optionHex: options.string(field.key)) ?? .white },
                set: { options.set(field.key, .string($0.optionHexString)) }
            ), supportsOpacity: false)
            .labelsHidden()
        }
    }

    private func clamped(_ binding: Binding<Int>, to range: ClosedRange<Int>) -> Binding<Int> {
        Binding(get: { binding.wrappedValue }, set: { binding.wrappedValue = min(max($0, range.lowerBound), range.upperBound) })
    }
}

/// Segmented control for up to 4 choices, pop-up menu for more.
struct ChoicePicker: View {
    let label: String
    let choices: [OptionField.Choice]
    let selection: Binding<String>

    var body: some View {
        if choices.count <= 4 {
            picker.pickerStyle(.segmented).fixedSize()
        } else {
            picker.pickerStyle(.menu).fixedSize()
        }
    }

    private var picker: some View {
        Picker(label, selection: selection) {
            ForEach(choices, id: \.value) { choice in
                Text(choice.label).tag(choice.value)
            }
        }
        .labelsHidden()
    }
}

// MARK: - Size target chips

/// "Fit under" chips: None, each target, and Custom (any size like "8 MB").
/// Stores a target id ("discord") or a size string ("8 MB"); empty means none.
struct SizeTargetPicker: View {
    @Binding var value: String
    let targets: [SizeTarget]
    var allowNone: Bool = true

    @State private var customText = ""
    @State private var editingCustom = false
    @State private var customError: String?

    private var isCustomValue: Bool {
        !value.isEmpty && !targets.contains { $0.id == value }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ChipFlowLayout(spacing: 8) {
                if allowNone {
                    Button("None") {
                        value = ""
                        editingCustom = false
                    }
                    .buttonStyle(OptionChipStyle(selected: value.isEmpty && !editingCustom))
                }
                ForEach(targets) { target in
                    Button {
                        value = target.id
                        editingCustom = false
                        customError = nil
                    } label: {
                        HStack(spacing: 5) {
                            Text(target.name).fontWeight(.semibold)
                            Text(ByteSize.format(target.bytes)).opacity(0.8)
                        }
                    }
                    .buttonStyle(OptionChipStyle(selected: value == target.id))
                    .help(target.detail.isEmpty ? target.label : "\(target.label) · \(target.detail)")
                }
                Button(isCustomValue ? "Custom · \(customLabel)" : "Custom…") {
                    customText = isCustomValue ? value : ""
                    editingCustom = true
                }
                .buttonStyle(OptionChipStyle(selected: isCustomValue || editingCustom))
            }

            if editingCustom {
                HStack(spacing: 8) {
                    TextField("e.g. 8 MB", text: $customText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 110)
                        .onSubmit(applyCustom)
                        .accessibilityLabel("Custom size")
                    Button("Set", action: applyCustom)
                    if let customError {
                        Text(customError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
        }
    }

    private var customLabel: String {
        SizeTargets.resolve(value).map { ByteSize.format($0.bytes) } ?? value
    }

    private func applyCustom() {
        let text = customText.trimmingCharacters(in: .whitespaces)
        guard let target = SizeTargets.resolve(text) else {
            customError = "Type a size like 8 MB or 500 KB."
            return
        }
        customError = nil
        // Store a named preset by id, anything else as a readable size.
        value = target.id == "custom" ? ByteSize.format(target.bytes) : target.id
        editingCustom = false
    }
}

/// Chip-shaped button: accent-filled when selected, outlined otherwise.
struct OptionChipStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout)
            .padding(.horizontal, 11)
            .frame(minHeight: 28)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(selected ? Color.accentColor : Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(selected ? Color.clear : Color.primary.opacity(0.16), lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Lays out children left to right, wrapping onto new rows.
struct ChipFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > bounds.width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), anchor: .topLeading, proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - File picker

/// Shows a chosen file's name with a Choose… button (NSOpenPanel).
struct FilePathPicker: View {
    @Binding var path: String
    let allowedExtensions: [String]
    let label: String

    var body: some View {
        HStack(spacing: 8) {
            if path.isEmpty {
                Text("None chosen").foregroundStyle(.secondary)
            } else {
                Image(systemName: "doc")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(URL(fileURLWithPath: path).lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(path)
            }
            Button(path.isEmpty ? "Choose…" : "Change…", action: choose)
            if !path.isEmpty {
                Button("Clear") { path = "" }
                    .buttonStyle(.link)
            }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.title = label
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = allowedExtensions.compactMap { UTType(filenameExtension: $0) }
        if panel.runModal() == .OK, let url = panel.url {
            path = url.path
        }
    }
}

// MARK: - Colour helpers

extension Color {
    /// "#RRGGBB", "#RGB", "white" or "black".
    init?(optionHex text: String) {
        let s = text.trimmingCharacters(in: .whitespaces).lowercased()
        switch s {
        case "white": self = .white; return
        case "black": self = .black; return
        default: break
        }
        var hex = s.hasPrefix("#") ? String(s.dropFirst()) : s
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        self = Color(.sRGB,
                     red: Double((value >> 16) & 0xFF) / 255,
                     green: Double((value >> 8) & 0xFF) / 255,
                     blue: Double(value & 0xFF) / 255,
                     opacity: 1)
    }

    /// "#RRGGBB" in sRGB.
    var optionHexString: String {
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? NSColor.white
        func byte(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(ns.redComponent), byte(ns.greenComponent), byte(ns.blueComponent))
    }
}
