import AppKit
import FitCore
import SwiftUI
import UniformTypeIdentifiers

/// Renders a list of option fields for the settings pane: each label above its control, switches
/// on one line.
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
        VStack(alignment: .leading, spacing: 16) {
            ForEach(list) { field in
                VStack(alignment: .leading, spacing: 6) {
                    if case .toggle = field.kind {} else {
                        Text(field.label).foregroundStyle(.quiet)
                    }
                    OptionFieldControl(field: field, options: options)
                    if let help = field.help {
                        Text(help)
                            .font(.system(size: 12))
                            .foregroundStyle(.quiet)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// Label on the left, switch on the right.
struct SwitchRow: View {
    let label: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(label)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .tint(Theme.accent)
    }
}

/// The control for one option field.
struct OptionFieldControl: View {
    let field: OptionField
    let options: OptionsDocument

    var body: some View {
        switch field.kind {
        case .toggle:
            SwitchRow(label: field.label, isOn: options.boolBinding(field.key))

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
                    Text(unit).foregroundStyle(.quiet)
                }
            }

        case .slider(let range, let step, let low, let high):
            let binding = options.doubleBinding(field.key, default: range.upperBound)
            VStack(spacing: 2) {
                HStack(spacing: 8) {
                Slider(value: binding, in: range, step: step)
                    .accessibilityLabel(field.label)
                Text(binding.wrappedValue.formatted(.number.precision(.fractionLength(2))))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.quiet)
                    .frame(width: 34, alignment: .trailing)
                }
                HStack {
                    Text(low)
                    Spacer()
                    Text(high)
                }
                .font(.caption).foregroundStyle(.quiet)
            }

        case .text(let placeholder, let optional):
            TextField(placeholder, text: options.stringBinding(field.key, optional: optional))
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(field.label)

        case .secret(let placeholder):
            SecureField(placeholder, text: options.stringBinding(field.key))
                .textFieldStyle(.roundedBorder)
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

/// Pill segments when up to 4 choices fit the pane, a pop-up menu otherwise.
struct ChoicePicker: View {
    let label: String
    let choices: [OptionField.Choice]
    let selection: Binding<String>

    var body: some View {
        if choices.count <= 4 {
            ViewThatFits(in: .horizontal) {
                PillPicker(label: label, items: choices.map { ($0.value, $0.label) }, selection: selection)
                menu
            }
        } else {
            menu
        }
    }

    private var menu: some View {
        Menu {
            Picker(label, selection: selection) {
                ForEach(choices, id: \.value) { choice in
                    Text(choice.label).tag(choice.value)
                }
            }
            .labelsHidden()
            .pickerStyle(.inline)
        } label: {
            MenuLabel(text: choices.first { $0.value == selection.wrappedValue }?.label ?? label)
        }
        .menuIndicator(.hidden)
        .accessibilityLabel(label)
    }
}

/// The face of a pop-up menu on the glass.
struct MenuLabel: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Text(text)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold)).accessibilityHidden(true)
        }
    }
}

// MARK: - Size target chips

/// "Fit under" tiles: None, each target, and Custom (any size like "8 MB").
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

    /// A plain "25 MB" next to "Email 25 MB" says the same thing twice, so it's left out unless chosen.
    private var shown: [SizeTarget] {
        targets.filter { t in
            !Self.isPlainSize(t) || t.id == value || !targets.contains { $0.bytes == t.bytes && !Self.isPlainSize($0) }
        }
    }

    private static func isPlainSize(_ t: SizeTarget) -> Bool { t.name == ByteSize.format(t.bytes) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                if allowNone {
                    tile("No limit", "Off", selected: value.isEmpty && !editingCustom) {
                        value = ""
                        editingCustom = false
                    }
                }
                ForEach(shown) { target in
                    tile(Self.isPlainSize(target) ? "Under" : target.name, ByteSize.format(target.bytes), selected: value == target.id && !editingCustom) {
                        value = target.id
                        editingCustom = false
                        customError = nil
                    }
                    .help(target.detail.isEmpty ? "\(target.name), \(ByteSize.format(target.bytes))" : "\(target.name), \(ByteSize.format(target.bytes)). \(target.detail).")
                }
                tile("Custom", isCustomValue ? customLabel : "Set size", selected: isCustomValue || editingCustom) {
                    customText = isCustomValue ? value : ""
                    editingCustom = true
                }
            }

            if editingCustom {
                HStack(spacing: 8) {
                    TextField("e.g. 8 MB", text: $customText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(applyCustom)
                        .accessibilityLabel("Custom size")
                    Button("Set", action: applyCustom)
                }
                if let customError {
                    Text(customError).font(.caption).foregroundStyle(.red)
                }
            }
        }
    }

    private func tile(_ title: String, _ size: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                Text(size).font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1)
            }
        }
        .buttonStyle(OptionChipStyle(selected: selected))
        .accessibilityLabel("\(title), \(size)")
        .accessibilityAddTraits(selected ? .isSelected : [])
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

/// Tile-shaped button: accent-filled when selected.
struct OptionChipStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous)
        configuration.label
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(selected ? Theme.onAccent : Color.primary)
            .background(selected ? Theme.accent : Theme.field, in: shape)
            .glassRim(shape)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(shape)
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
                Text("None chosen").foregroundStyle(.quiet)
            } else {
                Image(systemName: "doc")
                    .foregroundStyle(.quiet)
                    .accessibilityHidden(true)
                Text(URL(fileURLWithPath: path).lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(path)
            }
            Button(path.isEmpty ? "Choose…" : "Change…", action: choose)
            if !path.isEmpty {
                Button("Clear") { path = "" }
                    .buttonStyle(LinkButtonStyle())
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
